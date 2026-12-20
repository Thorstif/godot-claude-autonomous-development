---
name: init
description: Set up a Godot project (new or existing) with godot-kit — headless checks, GUT tests, scenario screenshots, hooks, commit review and a strict CLAUDE.md. Use when the user asks to set up, bootstrap or add the kit/Claude setup to a Godot project.
argument-hint: "[profile: game|jam|addon]"
---

Set up this project with godot-kit. The installer does the file work; your job is to pick the right options, run it, and leave the project green.

## 1. Look before asking

Run `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/install.py" status --project .` and read:
- Is there a `project.godot`? Its `config/name` and `config/features` (Godot minor version)?
- Existing code: `.gd` files, `addons/` (which are vendored?), `export_presets.cfg` (targets), any `SConstruct`, `CMakeLists.txt`, `*.gdextension`, `src/` or `modules/` (native code), and `godot --version`.
- An existing `CLAUDE.md` or `.claude/settings.json` is fine; the installer merges into both.

If `set_up` is true, stop: this is a job for `/godot-kit:update`.

## 2. Ask once, then go

Ask the user in **one** round (use AskUserQuestion when available). Pre-fill every answer you could infer and ask only what you couldn't:

1. **Profile** (`$ARGUMENTS` may already say): `game` (full kit), `jam` (fast: no commit review, lighter gates), or `addon` (the product is one addon; ask for its folder, e.g. `addons/my_addon`).
2. **2D or 3D.**
3. **Godot version to pin**, e.g. `4.7.2`. Default to what `godot --version` reports. The kit needs 4.5 or newer.
4. **Targets**: any of `web, desktop, windows, macos, android, ios`. The first one is the default export. `web` switches the renderer to Compatibility.
5. **Native C++?** `none`, `gdextension` or `module`, with the build and test commands (e.g. `scons -j8 target=template_debug`) and source folders.
6. **Working style**: `drive` (you implement) or `pair` (you write tests and typed stubs for core logic; they implement).
7. **Devcontainer** for unattended runs: yes or no.

Don't ask about folder layout. Use the defaults (`scripts/core`, `tests/unit`, `tests/scenarios`) unless the project clearly uses other folders; then pass `--core-dir`, `--unit-dir` or `--scenarios-dir`.

## 3. Run the installer

Dry-run first and show the user the summary in a few lines:

```
python3 "${CLAUDE_PLUGIN_ROOT}/scripts/install.py" init --project . --dry-run \
  --profile <p> --dimension <2d|3d> --godot <version> --targets <list> \
  [--addon-dir addons/x] [--native gdextension|module --native-paths src/ --native-build "<cmd>" --native-test "<cmd>"] \
  [--collaboration pair] [--devcontainer]
```

Then run it again without `--dry-run`. Report any `warnings` verbatim; they're settings the installer deliberately left alone (e.g. an existing renderer setting).

## 4. Make it green

1. `tools/gk/install_gut.sh` (skip for jams unless they want tests). It needs network access to GitHub.
2. `godot --headless --path . --import`
3. `tools/gk/check.sh`. In an existing project this may surface real typing errors, since `untyped_declaration` is now an error. List them and offer to fix them; don't fix silently in bulk.
4. `tools/gk/test.sh` (if GUT is installed).
5. `tools/gk/scenario.sh smoke_all_scenes`. If a scene can't run standalone, ask before adding it to `smoke.skip` in `.godot-kit.json`.
6. Native projects: `tools/gk/native.sh all`.

## 5. Fill in the project section

`CLAUDE.md` now has a `## Project` section above the kit's managed block (or keeps the user's existing text). If it's still the placeholder, ask the user for two or three sentences: what the game is, scope right now, anything unusual. Write those in. Never edit inside the `godot-kit:begin`/`end` markers.

## 6. Hand over

Tell the user, briefly:
- what was installed and which checks passed;
- anything left for them: creating an export preset in the editor (`tools/gk/export.sh` needs it), committing, project-specific review rules in `.godot-kit/rubric.local.md`;
- that `/godot-kit:verify` runs the full gate, and `/godot-kit:scenario <name>` writes play-through tests.
