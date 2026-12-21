#!/usr/bin/env bash
# Review the staged commit: cheap deterministic checks first, then a separate Claude
# reviewer (claude -p) against the project rubric (see below).
# Used by both the Claude Code PreToolUse hook and the git pre-commit hook.
#
# Exit: 0 pass (or nothing to review), 1 blocked, 3 reviewer unavailable.
# Findings go to stdout. A pass is remembered per staged-diff hash, so the same
# content is never reviewed twice (e.g. by the Claude hook and then the git hook).
#
# Model: git config gk.reviewModel, else "review.model" in .godot-kit.json, else sonnet.
# Rules: .godot-kit/rubric.md (managed by the kit) + .godot-kit/rubric.local.md (yours).
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"
git rev-parse --show-toplevel >/dev/null 2>&1 || { echo "review: not in a git repo"; exit 3; }

# Only review commits that touch the game. Docs-only commits pass.
mapfile -t staged < <(git diff --cached --name-only --diff-filter=ACMR)
relevant=0
for f in "${staged[@]}"; do
  case "$f" in
    *.gd|*.tscn|*.tres|*.gdshader|*.cfg|project.godot|tools/*|.claude/*|.githooks/*|tests/*|.godot-kit*) relevant=1 ;;
    *.cpp|*.cc|*.c|*.h|*.hpp|*.inl|SConstruct|SCsub|*.gdextension|CMakeLists.txt) relevant=1 ;;
  esac
done
if [[ $relevant -eq 0 ]]; then
  echo "review: no game, test or tooling files staged; skipped"
  exit 0
fi

hash="$(git diff --cached --binary | sha256sum | cut -d' ' -f1)"
# The stamp is "<hash> <model> <time>". Claude's commit hook reviews first; git's own
# pre-commit hook then runs inside that `git commit` and finds the pass here.
stamp="$(git rev-parse --git-path gk-review-pass)"
if [[ -f "$stamp" ]]; then
  read -r passed_hash passed_model passed_at < "$stamp" || true
  if [[ "${passed_hash:-}" == "$hash" ]]; then
    echo "review: not run again; this exact staged content was reviewed and passed${passed_model:+ by $passed_model}${passed_at:+ at $passed_at}"
    exit 0
  fi
fi

# --- 1. Deterministic checks (fast, free) ------------------------------------

problems=()
for f in "${staged[@]}"; do
  case "$f" in
    .godot/*|build/*|.test_traces/*|.dev_bridge/*) problems+=("$f: generated file staged; unstage it (git restore --staged \"$f\")") ;;
  esac
done

# A moved or renamed script must take its .uid file along (Godot 4.4+).
while IFS=$'\t' read -r status old new; do
  [[ "$status" == R* ]] || continue
  case "$old" in *.gd|*.gdshader) ;; *) continue ;; esac
  if git cat-file -e "HEAD:$old.uid" 2>/dev/null && ! git ls-files --cached --error-unmatch "$new.uid" >/dev/null 2>&1; then
    problems+=("$new: renamed from $old but $old.uid was not moved to $new.uid")
  fi
done < <(git diff --cached --name-status -M)

staged_gd=()
for f in "${staged[@]}"; do [[ "$f" == *.gd && -f "$f" ]] && staged_gd+=("$f"); done
if [[ ${#staged_gd[@]} -gt 0 ]]; then
  if have_godot; then
    # Checks the working-tree copies; with partial staging these can differ from the index.
    if ! out="$(tools/gk/check.sh "${staged_gd[@]}" 2>&1)"; then
      problems+=("parse/lint errors:"$'\n'"$(tail -30 <<<"$out")")
    fi
  else
    echo "review: Godot not on PATH, parse check skipped"
  fi
fi

if [[ ${#problems[@]} -gt 0 ]]; then
  echo "BLOCKED by deterministic checks:"
  printf -- '- %s\n' "${problems[@]}"
  exit 1
fi

# --- 2. Claude reviewer -------------------------------------------------------

if ! command -v claude >/dev/null 2>&1; then
  echo "review: claude CLI not found; cannot review"
  exit 3
fi

model="$(git config --get gk.reviewModel || cfg '.review.model' sonnet)"
rubric="$(mktemp)"
errors="$(mktemp)"
trap 'rm -f "$rubric" "$errors"' EXIT
cat .godot-kit/rubric.md > "$rubric" 2>/dev/null || { echo "review: .godot-kit/rubric.md missing (run /godot-kit:update)"; exit 3; }
if [[ -s .godot-kit/rubric.local.md ]]; then
  printf '\n\n## Project-specific rules\n\n' >> "$rubric"
  cat .godot-kit/rubric.local.md >> "$rubric"
fi
schema='{"type":"object","properties":{"verdict":{"type":"string","enum":["pass","block"]},"blocking":{"type":"array","items":{"type":"object","properties":{"file":{"type":"string"},"line":{"type":"integer"},"rule":{"type":"string"},"problem":{"type":"string"},"fix":{"type":"string"}},"required":["file","problem","fix"]}},"notes":{"type":"array","items":{"type":"string"}}},"required":["verdict","blocking","notes"]}'

# GK_REVIEWER=1 makes the godot-kit hooks stand down inside the nested session,
# so the reviewer's Stop hook doesn't re-run the test suite.
result="$(git diff --cached | GK_REVIEWER=1 claude -p \
  "Review the staged commit whose diff is on stdin. Follow the rubric in your instructions." \
  --model "$model" \
  --tools "Read,Grep,Glob,Bash" \
  --allowedTools "Bash(git diff *),Bash(git show *),Bash(git log *)" \
  --permission-mode dontAsk \
  --max-turns 30 \
  --append-system-prompt-file "$rubric" \
  --output-format json \
  --json-schema "$schema" 2>"$errors")"
# stderr stays out of $result: a CLI warning ahead of the JSON would make it unparseable.

if ! jq -e '.structured_output.verdict' >/dev/null 2>&1 <<<"$result" || [[ "$(jq -r '.is_error // false' <<<"$result")" == "true" ]]; then
  echo "review: reviewer failed or returned no verdict:"
  tail -5 "$errors"
  echo "$result" | tail -c 2000
  exit 3
fi

review="$(jq '.structured_output' <<<"$result")"
verdict="$(jq -r '.verdict' <<<"$review")"
count="$(jq '.blocking | length' <<<"$review")"

if [[ "$verdict" == "block" || "$count" -gt 0 ]]; then
  echo "BLOCKED by review ($model):"
  jq -r '.blocking[] | "- \(.file)\(if .line then ":\(.line)" else "" end)\(if .rule then " [\(.rule)]" else "" end): \(.problem)\n  fix: \(.fix)"' <<<"$review"
  jq -r 'if (.notes | length) > 0 then "Notes (not blocking):", (.notes[] | "- \(.)") else empty end' <<<"$review"
  exit 1
fi

echo "review: PASS ($model)"
jq -r '.notes[] | "- note: \(.)"' <<<"$review"
printf '%s %s %s\n' "$hash" "$model" "$(date '+%H:%M:%S')" > "$stamp"
exit 0
