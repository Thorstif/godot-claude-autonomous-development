#!/usr/bin/env bash
# PreToolUse (Bash, if "git commit *"): review the staged commit before Claude's
# `git commit` runs ("review.claude_commits": "block" | "off" in .godot-kit.json).
# A block goes back to Claude as the reason, so it fixes and retries.
set -uo pipefail
input="$(cat)"
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
[[ "$(cfg '.review.claude_commits' block)" == off ]] && exit 0
[[ -x "$PROJECT/tools/gk/review_staged.sh" ]] || exit 0

cmd="$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null)"
cd "$PROJECT" || exit 0

deny() {
  jq -n --arg reason "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse",
    permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

# The review runs before the whole command, so staging in the same command would
# commit content the reviewer never saw.
if grep -qE '(^|[;&|[:space:]])git[[:space:]]+add([[:space:]]|$)|git[[:space:]]+commit([^;&|]*[[:space:]])(-a|--all|-[a-zA-Z]*a[a-zA-Z]*)([[:space:]]|$)' <<<"$cmd"; then
  deny "Stage with 'git add' in its own command first, then run 'git commit' alone, so the commit review sees exactly what will be committed."
fi
if grep -qE 'git[[:space:]]+commit([^;&|]*[[:space:]])(--no-verify|-n)([[:space:]]|$)' <<<"$cmd"; then
  deny "Commits must not skip hooks (--no-verify / -n). Commit normally; if a review finding is wrong, stop and ask the human."
fi

out="$(tools/gk/review_staged.sh 2>&1)"
case $? in
  0)
    # A passing hook's plain output never reaches Claude, so pass the result as context
    # (no permissionDecision: the commit still goes through the normal permission flow).
    jq -n --arg ctx "godot-kit commit review ran before this commit:"$'\n'"$out" \
      '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $ctx}}'
    exit 0
    ;;
  1) deny "$out"$'\n\n'"Fix the blocking findings, re-stage, and commit again. If you disagree with a finding after one retry, stop and ask the human instead of working around it." ;;
  *) deny "Commit review could not run, so the commit is on hold:"$'\n'"$out"$'\n'"Tell the human; don't retry." ;;
esac
