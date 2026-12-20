#!/usr/bin/env bash
# Stop: before Claude finishes a turn that changed project files, require the gates set in
# .godot-kit.json ("gates.stop": "check+test" | "check" | "off"), plus a native build and
# native tests when native sources changed. Exit 2 sends Claude back to fix them.
# Scenarios aren't run here (too slow); CLAUDE.md's definition of done covers them.
set -uo pipefail
input="$(cat)"
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
# Already continuing because of this hook: let it stop rather than loop.
[[ "$(jq -r '.stop_hook_active // false' <<<"$input" 2>/dev/null)" == "true" ]] && exit 0

gate="$(cfg '.gates.stop' 'check+test')"
[[ "$gate" == off ]] && exit 0
cd "$PROJECT" || exit 0

if [[ "$(cfg '.native.enabled' false)" == "true" ]] && tools/gk/native.sh changed >/dev/null 2>&1; then
  if ! out="$(tools/gk/native.sh all 2>&1)"; then
    echo "Not done yet: native build or tests failed." >&2
    echo "$out" | tail -40 >&2
    exit 2
  fi
fi

have_godot || exit 0
changed="$({ git diff --name-only HEAD -- '*.gd' '*.tscn' '*.tres'; \
             git ls-files --others --exclude-standard -- '*.gd' '*.tscn' '*.tres'; } 2>/dev/null)"
[[ -z "$changed" ]] && exit 0

if ! out="$(tools/gk/check.sh --changed 2>&1)"; then
  echo "Not done yet: parse/lint errors in changed files." >&2
  echo "$out" | tail -40 >&2
  exit 2
fi

if [[ "$gate" == "check+test" && -f addons/gut/gut_cmdln.gd ]] && ! out="$(tools/gk/test.sh 2>&1)"; then
  echo "Not done yet: unit tests are failing." >&2
  echo "$out" | tail -60 >&2
  exit 2
fi
exit 0
