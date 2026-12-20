#!/usr/bin/env bash
# Run step scenarios and write traces to .test_traces/<name>/ (summary.md, trace.json, PNGs).
#   tools/gk/scenario.sh smoke_all_scenes
#   tools/gk/scenario.sh my_flow,smoke_all_scenes --grid
#   tools/gk/scenario.sh all
#   RES=390x844 tools/gk/scenario.sh my_flow          # phone-portrait window
# Options: --headless (no screenshots), --grid (labelled overlay in screenshots),
#          --fail-on-warnings, --timeout=SECONDS
# Screenshots need a renderer: on Linux without a display this wraps the run in xvfb-run.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

names="${1:?usage: tools/gk/scenario.sh NAME[,NAME|all] [--headless] [--grid] [--fail-on-warnings] [--timeout=S]}"
shift
headless=0
runner_args=(--scenario="$names")
for arg in "$@"; do
  case "$arg" in
    --headless) headless=1 ;;
    --grid|--fail-on-warnings|--timeout=*) runner_args+=("$arg") ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done
require_godot
ensure_import

runner=res://addons/godot_kit/runner/scenario_runner.tscn
res="${RES:-$(cfg '.scenarios.resolution' 1280x720)}"
if [[ $headless -eq 1 ]]; then
  cmd=("$GODOT" --headless --path "$ROOT" "$runner" -- "${runner_args[@]}")
else
  cmd=("$GODOT" --path "$ROOT" --resolution "$res" "$runner" -- "${runner_args[@]}")
  if [[ "$(uname -s)" == Linux && -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
    if ! command -v xvfb-run >/dev/null 2>&1; then
      echo "No display and no xvfb-run. Install xvfb, or pass --headless (no screenshots)." >&2
      exit 2
    fi
    cmd=(xvfb-run -a -s "-screen 0 ${res}x24" "${cmd[@]}")
  fi
fi

"${cmd[@]}"
code=$?
echo "Traces: $ROOT/.test_traces/ (read summary.md first, then the PNGs of failed steps)"
exit $code
