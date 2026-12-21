#!/usr/bin/env bash
# Export and upload builds to itch.io with butler. Optional: does nothing until "itch"
# is set in .godot-kit.json. Setup steps and page settings: /godot-kit:publish-itch.
#
#   tools/gk/publish_itch.sh --dry-run          export, then list what would be uploaded
#   tools/gk/publish_itch.sh                    export and upload every channel
#   tools/gk/publish_itch.sh html5              only this channel
#   --skip-export   upload the existing build folders as they are
#   --allow-dirty   publish with uncommitted changes (normally refused)
#
# .godot-kit.json:
#   "itch": {
#     "project": "yourname/your-game",          (the page's URL: yourname.itch.io/your-game)
#     "channels": [
#       {"channel": "html5",   "preset": "Web",             "output": "build/web/index.html"},
#       {"channel": "windows", "preset": "Windows Desktop", "output": "build/windows/game.exe"}
#     ]
#   }
# Without "channels", the default export ("export.preset"/"export.output") is pushed to one
# channel named after its platform. Each channel uploads the folder its output is in.
# Version shown on itch: config/version in project.godot, else `git describe`.
#
# Exit: 0 uploaded (or dry run done), 1 export or upload failed, 2 not set up.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

dry=0 skip_export=0 allow_dirty=0
only=()
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry=1 ;;
    --skip-export) skip_export=1 ;;
    --allow-dirty) allow_dirty=1 ;;
    -*) echo "publish: unknown option $arg" >&2; exit 2 ;;
    *) only+=("$arg") ;;
  esac
done

setup_help() {
  cat >&2 <<'EOF'
Setup, once (or run /godot-kit:publish-itch for a guided walk-through):
  1. Create the game page at https://itch.io/game/new. It can stay a draft.
     Web game: set "Kind of project" to HTML.
  2. Install butler: https://itchio.itch.io/butler, unzip it, put the folder on PATH,
     open a new terminal, check with: butler version
  3. Log in yourself: butler login   (opens the browser; for CI set BUTLER_API_KEY)
  4. In .godot-kit.json: "itch": {"project": "yourname/your-game"}
EOF
}

project="$(cfg '.itch.project')"
if [[ -z "$project" ]]; then
  echo "publish: itch.io publishing isn't set up (no \"itch.project\" in .godot-kit.json)." >&2
  setup_help
  exit 2
fi
if [[ ! "$project" =~ ^[a-z0-9_-]+/[a-z0-9_-]+$ ]]; then
  echo "publish: \"itch.project\" should be \"user/game\" in lowercase, as in the page URL (got \"$project\")." >&2
  exit 2
fi

BUTLER="${BUTLER:-butler}"
if ! command -v "$BUTLER" >/dev/null 2>&1; then
  echo "publish: butler not found on PATH." >&2
  setup_help
  exit 2
fi

case "$(uname -s)" in
  Darwin) creds="$HOME/Library/Application Support/itch/butler_creds" ;;
  MINGW*|MSYS*|CYGWIN*) creds="${USERPROFILE:-$HOME}/.config/itch/butler_creds" ;;
  *) creds="$HOME/.config/itch/butler_creds" ;;
esac
if [[ -z "${BUTLER_API_KEY:-}" && ! -s "$creds" ]]; then
  echo "publish: butler isn't logged in. Run 'butler login' yourself (it opens the browser), or set BUTLER_API_KEY." >&2
  exit 2
fi

if [[ $allow_dirty -eq 0 && $dry -eq 0 && -n "$(git status --porcelain --untracked-files=no 2>/dev/null)" ]]; then
  echo "publish: uncommitted changes. Commit first so the build matches a commit, or pass --allow-dirty." >&2
  exit 2
fi

version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot 2>/dev/null | head -n1)"
[[ -z "$version" ]] && version="$(git describe --tags --always --dirty 2>/dev/null)"

# Channel list: "channel<TAB>preset<TAB>output" lines.
channels="$(cfg '.itch.channels[]? | [.channel, .preset, .output] | @tsv')"
if [[ -z "$channels" ]]; then
  preset="$(cfg '.export.preset' Web)"
  output="$(cfg '.export.output' build/web/index.html)"
  case "$preset" in
    Web) channel=html5 ;;
    Windows*) channel=windows ;;
    Linux*) channel=linux ;;
    macOS*) channel=mac ;;
    Android*) channel=android ;;
    *) channel="$(tr 'A-Z ' 'a-z-' <<<"$preset")" ;;
  esac
  channels="$channel"$'\t'"$preset"$'\t'"$output"
fi

failed=0 pushed=()
while IFS=$'\t' read -r channel preset output; do
  [[ -z "$channel" ]] && continue
  if [[ ${#only[@]} -gt 0 && ! " ${only[*]} " == *" $channel "* ]]; then
    continue
  fi
  dir="$(dirname "$output")"
  echo "== $project:$channel ($preset -> $dir, version ${version:-none})"

  if [[ $skip_export -eq 0 ]]; then
    # Old files in the build folder would be uploaded too, so start clean. Only under build/.
    case "$dir" in
      build/?*) rm -rf "$dir" ;;
      *) echo "publish: $dir is outside build/; not cleaning it, old files may be uploaded" >&2 ;;
    esac
    if ! tools/gk/export.sh "$preset" "$output"; then
      echo "publish: export failed for $channel; not uploading it" >&2
      failed=1
      continue
    fi
  fi
  if [[ ! -e "$output" ]]; then
    echo "publish: $output doesn't exist; export first (without --skip-export)" >&2
    failed=1
    continue
  fi
  if [[ "$channel" == *html5* || "$channel" == *web* ]]; then
    [[ -f "$dir/index.html" ]] || { echo "publish: $dir has no index.html; itch.io needs it at the root of a web upload" >&2; failed=1; continue; }
    files="$(find "$dir" -type f | wc -l)"
    [[ $files -gt 1000 ]] && { echo "publish: $dir has $files files; itch.io web uploads allow 1000" >&2; failed=1; continue; }
  fi

  push=("$BUTLER" push "$dir" "$project:$channel" --if-changed)
  [[ -n "$version" ]] && push+=(--userversion "$version")
  [[ $dry -eq 1 ]] && push+=(--dry-run)
  echo "+ ${push[*]}"
  if "${push[@]}"; then
    pushed+=("$channel")
  else
    echo "publish: upload failed for $channel" >&2
    echo "  'invalid target (bad user)' or '(bad game)': check itch.project matches the page URL and the page exists." >&2
    failed=1
  fi
done <<<"$channels"

user="${project%%/*}" game="${project#*/}"
if [[ $dry -eq 1 ]]; then
  echo "publish: dry run, nothing uploaded (${pushed[*]:-no channels})"
else
  echo "publish: uploaded ${pushed[*]:-nothing} to https://$user.itch.io/$game (itch.io processes it for a minute or two)"
  echo "First upload of a channel? On the page's Edit game screen, mark a web upload \"This file will be played in the browser\" and set the embed size."
fi
exit $failed
