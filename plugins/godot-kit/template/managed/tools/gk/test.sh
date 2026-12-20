#!/usr/bin/env bash
# Run GUT unit tests headlessly.
#   tools/gk/test.sh                       all unit tests ("tests.unit_dir", default tests/unit)
#   tools/gk/test.sh tests/unit/combat     one directory
#   tools/gk/test.sh tests/unit/test_x.gd  one file
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

if [[ ! -f addons/gut/gut_cmdln.gd ]]; then
  echo "GUT is not installed (addons/gut). Install it with: tools/gk/install_gut.sh" >&2
  exit 2
fi
require_godot
ensure_import

target="res://$(rel_path "${1:-$(cfg '.tests.unit_dir' tests/unit)}")"
if [[ "$target" == *.gd ]]; then
  selector=(-gtest="$target")
else
  selector=(-gdir="$target")
fi

config_args=()
[[ -f .gutconfig.json ]] && config_args=(-gconfig=res://.gutconfig.json)

"$GODOT" --headless --path "$ROOT" -s addons/gut/gut_cmdln.gd "${config_args[@]}" "${selector[@]}" -gexit
