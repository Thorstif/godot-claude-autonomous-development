#!/usr/bin/env bash
# Headless release export using the preset and output path in .godot-kit.json:
#   "export": {"preset": "Web", "output": "build/web/index.html"}
#   tools/gk/export.sh                 default preset
#   tools/gk/export.sh "Linux" build/linux/game.x86_64
# Needs the preset in export_presets.cfg and the matching export templates installed.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

preset="${1:-$(cfg '.export.preset' Web)}"
output="${2:-$(cfg '.export.output' build/web/index.html)}"

if ! grep -qF "name=\"$preset\"" export_presets.cfg 2>/dev/null; then
  echo "No \"$preset\" preset in export_presets.cfg. Create it once in the editor (Project > Export)." >&2
  exit 2
fi
require_godot
ensure_import
mkdir -p "$(dirname "$output")"

out="$("$GODOT" --headless --path "$ROOT" --export-release "$preset" "$output" 2>&1)"
code=$?
echo "$out" | tail -20
if [[ $code -ne 0 ]] || grep -qE "$ERR_PATTERN" <<<"$out" || [[ ! -e "$output" ]]; then
  echo "export: FAILED ($preset)" >&2
  exit 1
fi
echo "export: OK ($preset) -> $output ($(du -sh "$(dirname "$output")" | cut -f1))"
[[ "$preset" == Web ]] && echo "Serve it with: python3 -m http.server -d $(dirname "$output") 8000"
exit 0
