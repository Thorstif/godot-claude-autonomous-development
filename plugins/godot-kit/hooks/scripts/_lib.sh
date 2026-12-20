# Shared helpers for the godot-kit plugin hooks. Source it; don't run it.
# Every hook stands down unless the session's project has been set up with the kit
# (.godot-kit.json at the project root), so the plugin is safe to leave enabled everywhere.

PROJECT="${CLAUDE_PROJECT_DIR:-$(pwd)}"
CONFIG="$PROJECT/.godot-kit.json"

# Inside the commit reviewer's own claude -p session: do nothing.
[[ -n "${GK_REVIEWER:-}" ]] && exit 0
# Not a kit project, or the kit's tools aren't there: do nothing.
[[ -f "$CONFIG" && -d "$PROJECT/tools/gk" ]] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

# jq on Windows ends lines with CRLF, and $(...) keeps the \r ("true\r" != "true").
jq() { command jq "$@" | tr -d '\r'; return "${PIPESTATUS[0]}"; }

cfg() {
  local value
  value="$(jq -r "($1) // empty" "$CONFIG" 2>/dev/null)"
  printf '%s\n' "${value:-${2:-}}"
}

GODOT_BIN="${GODOT:-$(cfg '.godot_bin' godot)}"
have_godot() { command -v "$GODOT_BIN" >/dev/null 2>&1; }
