#!/usr/bin/env bash
# PostToolUse (Edit|Write): check the Godot file Claude just touched.
#   .gd          -> headless parse check (+ gdlint) via tools/gk/check.sh
#   .tscn/.tres  -> load and instantiate it headlessly
# Native sources are not built here (too slow per edit); the Stop hook builds them.
# On failure: errors to stderr, exit 2, which hands them back to Claude.
set -uo pipefail
input="$(cat)"
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
have_godot || exit 0

file="$(jq -r '.tool_input.file_path // empty' <<<"$input" 2>/dev/null)"
[[ -z "$file" ]] && exit 0
rel="$(strip_root "$PROJECT" "$file")"
case "$rel" in
  /*|[A-Za-z]:*|addons/godot_kit/*|.godot/*|.test_traces/*|.dev_bridge/*|*.kit-new|*.kit-old) exit 0 ;;
esac

case "$rel" in
  *.gd)
    out="$("$PROJECT/tools/gk/check.sh" "$rel" 2>&1)" || {
      echo "Godot check failed for $rel:" >&2
      echo "$out" | tail -40 >&2
      exit 2
    }
    ;;
  *.tscn|*.tres)
    out="$("$GODOT_BIN" --headless --path "$PROJECT" -s res://addons/godot_kit/ci/load_resource.gd -- "$rel" 2>&1)"
    code=$?
    if [[ $code -ne 0 ]] || grep -qE 'SCRIPT ERROR|Parse Error|ERROR:' <<<"$out"; then
      echo "Godot could not load $rel after your edit:" >&2
      echo "$out" | grep -E -A3 'SCRIPT ERROR|Parse Error|ERROR:|FAILED' | head -40 >&2
      exit 2
    fi
    ;;
esac
exit 0
