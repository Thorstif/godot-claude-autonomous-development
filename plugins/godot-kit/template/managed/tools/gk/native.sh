#!/usr/bin/env bash
# Build and test native code (GDExtension or engine module) with the commands in
# .godot-kit.json:
#   "native": {"enabled": true, "paths": ["src/"], "build": "scons -j8 target=template_debug",
#              "test": "./bin/native_tests", "godot_bin_after_build": ""}
#   tools/gk/native.sh build | test | all | changed
# "changed" exits 0 if native files are modified or untracked in git, 1 if not.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

if [[ "$(cfg '.native.enabled' false)" != "true" ]]; then
  echo "native: not enabled in .godot-kit.json"
  exit 0
fi

changed() {
  local dir
  while IFS= read -r dir; do
    [[ -z "$dir" ]] && continue
    if [[ -n "$({ git diff --name-only HEAD -- "$dir"; git ls-files --others --exclude-standard -- "$dir"; } 2>/dev/null)" ]]; then
      return 0
    fi
  done < <(cfg '.native.paths[]?' "src/")
  return 1
}

run_step() {
  local name="$1" command
  command="$(cfg ".native.$name")"
  if [[ -z "$command" ]]; then
    echo "native: no \"$name\" command set in .godot-kit.json; skipped"
    return 0
  fi
  echo "native $name: $command"
  local out code
  out="$(bash -c "$command" 2>&1)"
  code=$?
  echo "$out" | tail -40
  [[ $code -eq 0 ]] && echo "native $name: OK" || echo "native $name: FAILED (exit $code)"
  return $code
}

case "${1:-all}" in
  build) run_step build ;;
  test) run_step test ;;
  all) run_step build && run_step test ;;
  changed) changed ;;
  *) echo "usage: tools/gk/native.sh build|test|all|changed" >&2; exit 2 ;;
esac
