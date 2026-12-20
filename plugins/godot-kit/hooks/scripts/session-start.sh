#!/usr/bin/env bash
# SessionStart: tell Claude about the kit's state in one or two lines, only when it matters:
# a Godot project without the kit, an outdated kit, unmerged .kit-new files, a Godot version
# mismatch, or GUT missing. Silent otherwise. Stdout becomes session context.
set -uo pipefail
PROJECT="${CLAUDE_PROJECT_DIR:-$(pwd)}"
[[ -n "${GK_REVIEWER:-}" ]] && exit 0

if [[ -f "$PROJECT/project.godot" && ! -f "$PROJECT/.godot-kit.json" ]]; then
  echo "godot-kit: this Godot project isn't set up with the kit. If the user wants the headless test loop, hooks and commit review, suggest /godot-kit:init (once; don't repeat it)."
  exit 0
fi
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

notes=()
plugin_version="$(jq -r '.version // empty' "${CLAUDE_PLUGIN_ROOT:-}/.claude-plugin/plugin.json" 2>/dev/null)"
kit_version="$(cfg '.kit_version')"
if [[ -n "$plugin_version" && "$kit_version" != "$plugin_version" ]]; then
  notes+=("project files are kit $kit_version, the plugin is $plugin_version: suggest /godot-kit:update")
fi
pending="$(cd "$PROJECT" && find . -name '*.kit-new' -not -path './.godot/*' 2>/dev/null | head -5 | tr '\n' ' ')"
[[ -n "$pending" ]] && notes+=("unmerged kit updates: $pending(compare with the file beside each, then delete the .kit-new)")
if have_godot; then
  want="$(cfg '.godot_version')"
  have="$("$GODOT_BIN" --version 2>/dev/null | head -n1)"
  [[ -n "$want" && "$have" != "$want"* ]] && notes+=("Godot on PATH is $have but the project pins $want: stop before running Godot and tell the user")
else
  notes+=("Godot isn't on PATH (or godot_bin in .godot-kit.json is wrong), so checks and tests can't run")
fi
[[ ! -f "$PROJECT/addons/gut/gut_cmdln.gd" && "$(cfg '.profile')" != "jam" ]] && notes+=("GUT isn't installed: tools/gk/install_gut.sh")

if [[ ${#notes[@]} -gt 0 ]]; then
  printf 'godot-kit: %s\n' "${notes[@]}"
fi
exit 0
