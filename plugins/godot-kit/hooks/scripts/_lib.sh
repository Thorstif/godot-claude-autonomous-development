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

# Windows paths come as C:\x, C:/x or (Git Bash) /c/x or /tmp/x. Bring them to C:/x so they compare.
norm_path() {
  local p="${1//\\//}"
  # Git Bash mounts (/tmp, /usr) only cygpath can resolve.
  [[ "$p" == /* ]] && command -v cygpath >/dev/null 2>&1 && p="$(cygpath -m "$p")"
  if [[ "$p" =~ ^/([a-zA-Z])(/.*)?$ ]]; then
    p="${BASH_REMATCH[1]^^}:${BASH_REMATCH[2]:-/}"
  elif [[ "$p" =~ ^([a-zA-Z]):(.*)$ ]]; then
    p="${BASH_REMATCH[1]^^}:${BASH_REMATCH[2]}"
  fi
  printf '%s' "$p"
}

# strip_root ROOT PATH -> PATH relative to ROOT if it lies inside it, else PATH normalized.
# Drive paths compare case-insensitively, as Windows does.
strip_root() {
  local root file
  root="$(norm_path "$1")"; root="${root%/}"
  file="$(norm_path "$2")"
  if [[ "$file" == "$root/"* ]] || [[ "$root" =~ ^[A-Z]: && "${file,,}" == "${root,,}/"* ]]; then
    file="${file:${#root}+1}"
  fi
  printf '%s' "$file"
}

GODOT_BIN="${GODOT:-$(cfg '.godot_bin' godot)}"
have_godot() { command -v "$GODOT_BIN" >/dev/null 2>&1; }
