#!/usr/bin/env bash
# Install GUT into addons/gut, matched to the pinned Godot version.
#   tools/gk/install_gut.sh            pick the GUT release for .godot-kit.json's godot_version
#   tools/gk/install_gut.sh v9.7.1     a specific tag
# Needs git and network access to github.com.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

godot_version="$(cfg '.godot_version' 4.7)"
minor="$(grep -oE '^[0-9]+\.[0-9]+' <<<"$godot_version")"

# From the GUT README's compatibility table. Newer Godot versions fall through to the
# newest known tag, plus versions.json from GUT's main branch (see below).
case "$minor" in
  4.7) tag=v9.7.1 ;;
  4.6) tag=v9.6.1 ;;
  4.5) tag=v9.5.0 ;;
  4.3|4.4) tag=v9.4.0 ;;
  *) tag=v9.7.1; newer=1 ;;
esac
tag="${1:-$tag}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
echo "Installing GUT $tag for Godot $godot_version..."
git clone -q --depth 1 --branch "$tag" https://github.com/bitwes/Gut "$tmp/gut" || { echo "clone failed" >&2; exit 1; }

if [[ "${newer:-0}" == 1 && -z "${1:-}" ]]; then
  # GUT's release tags cap their version table; on a newer Godot every run ends with a
  # harmless "GUT 0.0.0 is now available" line. GUT's main branch usually has the fix first.
  if git clone -q --depth 1 https://github.com/bitwes/Gut "$tmp/gut-main" 2>/dev/null \
     && [[ -f "$tmp/gut-main/addons/gut/versions.json" ]]; then
    cp "$tmp/gut-main/addons/gut/versions.json" "$tmp/gut/addons/gut/versions.json"
    echo "NOTE: Godot $minor is newer than GUT's last mapped release; took versions.json from GUT main."
    echo "      Re-run this script when GUT tags a release for Godot $minor."
  fi
fi

rm -rf addons/gut
mkdir -p addons
cp -r "$tmp/gut/addons/gut" addons/gut
echo "GUT installed in addons/gut ($tag). Commit it, then run: tools/gk/test.sh"
