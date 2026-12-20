---
name: upgrade-godot
description: Try a newer Godot version on a branch for a godot-kit project — update the pins, re-import, run every gate, and report what breaks. Use when the user wants to move to a new Godot release or test whether the project is ready for one.
argument-hint: "<new version, e.g. 4.8.1>"
disable-model-invocation: true
---

Goal: tell the user whether the project is ready for Godot `$ARGUMENTS`, with evidence. Never merge the branch yourself.

1. **Preconditions.** Clean working tree (`git status`), and the new Godot binary available. Ask the user for its path if `godot --version` isn't the new one; set `GODOT=/path` for the commands below. Note the old version from `.godot-kit.json`.
2. **Baseline.** On the current branch, run `/godot-kit:verify` gates 1 to 4 and record the results. Failures that exist before the upgrade aren't the upgrade's fault.
3. **Branch:** `git switch -c upgrade-godot-$ARGUMENTS`.
4. **Pins.** Ask the user to change `godot_version` in `.godot-kit.json` (it's theirs) or get their OK to do it. Also update `GODOT_VERSION` in `.devcontainer/` if present, and the export templates if the project exports.
5. **Re-import:** delete `.godot/`, then `godot --headless --path . --import`. Opening in the new version rewrites `project.godot`'s `config/features` and may touch `.tscn`, `.tres` and `.uid` files. Commit those rewrites alone, as their own "re-import" commit, so real changes stay readable.
6. **GUT.** Check `addons/gut/versions.json` (or the README table) covers the new minor version. If not, re-run `tools/gk/install_gut.sh`: for a Godot newer than GUT's last tagged release it takes `versions.json` from GUT's main branch. The "GUT 0.0.0 is now available" line on its own is harmless.
7. **Native:** rebuild against the new `godot-cpp` or engine source (`tools/gk/native.sh all`). GDExtension `compatibility_minimum` may need bumping.
8. **Gates:** `/godot-kit:verify` gates 1 to 4, plus `tools/gk/export.sh`. Then run every scenario (`tools/gk/scenario.sh all`) and open the screenshots: rendering changes show up there first.
9. **Deprecations.** Grep the new version's warnings in the check output, and ask the `godot-kit:godot-docs` agent about any API that errors or warns.

Report: a table comparing baseline and upgraded results per gate, every new failure with its likely cause and fix size, and a recommendation (upgrade now, after fixes, or wait for the next patch release). Leave the branch for the user.
