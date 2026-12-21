# Shared setup for tools/gk/*.sh. Source it; don't run it.
# Sets ROOT and GODOT, cds to the project root, reads .godot-kit.json, warns on a
# Godot version mismatch. Needs: bash, jq.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 2
CONFIG="$ROOT/.godot-kit.json"

if ! command -v jq >/dev/null 2>&1; then
  echo "godot-kit: jq is required (apt install jq / brew install jq / winget install jqlang.jq)" >&2
  exit 2
fi

# jq on Windows ends lines with CRLF, and $(...) keeps the \r ("true\r" != "true").
jq() { command jq "$@" | tr -d '\r'; return "${PIPESTATUS[0]}"; }

# cfg '<jq filter>' [default]  ->  value from .godot-kit.json, or the default
cfg() {
  local value=""
  [[ -f "$CONFIG" ]] && value="$(jq -r "($1) // empty" "$CONFIG" 2>/dev/null)"
  printf '%s\n' "${value:-${2:-}}"
}

# Environment beats config: GODOT=/path/to/godot tools/gk/check.sh
GODOT="${GODOT:-$(cfg '.godot_bin' godot)}"

# Lines Godot prints for script/engine errors. Exit codes alone are not reliable.
ERR_PATTERN='SCRIPT ERROR|Parse Error|ERROR:|Failed to load script'

have_godot() { command -v "$GODOT" >/dev/null 2>&1; }

require_godot() {
  if ! have_godot; then
    echo "Godot not found. Put it on PATH as 'godot', set \"godot_bin\" in .godot-kit.json, or set GODOT=/path/to/godot." >&2
    exit 2
  fi
  local want have
  want="$(cfg '.godot_version')"
  have="$("$GODOT" --version 2>/dev/null | head -n1)"
  if [[ -n "$want" && "$have" != "$want"* ]]; then
    echo "WARNING: .godot-kit.json pins Godot $want but '$GODOT --version' is '$have'" >&2
  fi
}

# .godot/ (import cache, global class list) is not committed. Build it once.
ensure_import() {
  if [[ ! -d .godot ]]; then
    echo "First run: importing project (godot --headless --import)..." >&2
    "$GODOT" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
  fi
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

# Absolute (any Windows form), ./relative or res:// path -> path relative to ROOT.
rel_path() {
  local p
  p="$(strip_root "$ROOT" "$1")"
  p="${p#./}"
  p="${p#res://}"
  printf '%s' "$p"
}

# True if the path belongs to vendored code or the kit itself (never checked or linted).
is_excluded() {
  local p="$1" dir
  case "$p" in addons/godot_kit/*|.godot/*|.test_traces/*|.dev_bridge/*|build/*) return 0 ;; esac
  while IFS= read -r dir; do
    [[ -n "$dir" && "$p" == "${dir%/}/"* ]] && return 0
  done < <(cfg '.vendored_addons[]?' "addons/gut")
  return 1
}
