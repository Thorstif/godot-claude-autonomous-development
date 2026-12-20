#!/usr/bin/env bash
# Parse-check GDScript headlessly (plus gdlint when installed).
#   tools/gk/check.sh              every .gd except vendored addons and the kit
#   tools/gk/check.sh --changed    only .gd files modified or untracked in git
#   tools/gk/check.sh FILE...      specific files
# Warnings promoted to errors in project.godot (e.g. untyped_declaration) fail here too.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"
require_godot
ensure_import

files=()
if [[ "${1:-}" == "--changed" ]]; then
  mapfile -t files < <({ git diff --name-only HEAD -- '*.gd'; git ls-files --others --exclude-standard -- '*.gd'; } 2>/dev/null | sort -u)
elif [[ $# -gt 0 ]]; then
  for f in "$@"; do files+=("$(rel_path "$f")"); done
else
  mapfile -t files < <(find . -name '*.gd' -not -path './.*' | sed 's|^\./||' | sort)
fi

targets=()
for f in "${files[@]}"; do
  [[ -f "$f" ]] && ! is_excluded "$f" && targets+=("$f")
done

fail=0
for f in "${targets[@]}"; do
  out="$("$GODOT" --headless --path "$ROOT" --check-only --script "res://$f" 2>&1)"
  code=$?
  if [[ $code -ne 0 ]] || grep -qE "$ERR_PATTERN" <<<"$out"; then
    echo "FAIL $f"
    grep -E -A4 "$ERR_PATTERN" <<<"$out" | head -40
    fail=1
  fi
done

if command -v gdlint >/dev/null 2>&1 && [[ ${#targets[@]} -gt 0 ]]; then
  gdlint "${targets[@]}" || fail=1
fi

[[ $fail -eq 0 ]] && echo "check: OK (${#targets[@]} files)"
exit $fail
