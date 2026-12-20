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

## 2. Ask, explaining each choice first

Ask in two short rounds (use AskUserQuestion when available). Pre-fill every answer you could infer and skip questions it settles. The user has probably never seen the kit, so **never ask for a choice without saying what it does**: put the plain-language effect in each option's description, and in a question dialog, make each question make sense on its own.

**Round 1: facts about the project** (usually mostly inferred):

1. **2D or 3D.**
2. **Godot version to pin**, e.g. `4.7.2`. Default to what `godot --version` reports. The kit needs 4.5 or newer.
3. **Targets**: any of `web, desktop, windows, macos, android, ios`. The first one is the default export. `web` switches the renderer to Compatibility.
4. **Native C++?** `none`, `gdextension` or `module`, with the build and test commands (e.g. `scons -j8 target=template_debug`) and source folders.

**Round 2: how they want to work.** Before asking, give one or two sentences on each, using the descriptions below. Recommend an option, and say it can be changed later.

1. **Profile** (`$ARGUMENTS` may already say). This sets how strict the rules and checks are. It does **not** decide commit review, which is question 2.
   - `game`: the full kit. Before Claude can finish a turn, the parse check **and** the unit tests must pass. Example code and tests are added, and GUT is installed. The `CLAUDE.md` rules ask before gameplay or balance changes.
   - `jam`: for a deadline. Only the parse check gates the end of a turn, and only a scenario example is added. GUT is optional. Claude may tune gameplay on its own and notes what it changed.
   - `addon`: the product is one addon, so the rules guard its public API. Ask for its folder, e.g. `addons/my_addon`.
2. **Commit review.** A separate Claude session (Sonnet by default, up to 30 turns) reads every commit Claude makes against the project rubric. If it finds problems, the commit is blocked until they're fixed. It catches real bugs, but it **costs tokens on every commit**, which adds up on a busy project. Offer:
   - `off` (recommended for most people at first): no review. Turn it on later by setting `review.claude_commits` to `block` in `.godot-kit.json` and running `/godot-kit:update`.
   - `on`: review Claude's commits (`--review block`). Mention that `review.model` can be set to `haiku` to make it cheaper.
   - Ask separately whether they also want **their own** commits reviewed by a git pre-commit hook (`--human-review advise` prints findings; `block` stops the commit). This also costs tokens per commit. Default `off`.
3. **Working style.**
   - `drive` (default): Claude writes the code, tests included.
   - `pair`: for people who want to write the core game logic themselves, e.g. to learn. For new systems in `scripts/core`, Claude proposes a design and writes the failing tests and empty typed functions. They fill in the implementation. Claude still does tools, scenes, tests and bug fixes in full, and writes the logic when told "drive". Switch later by changing `collaboration` in `.godot-kit.json` and running `/godot-kit:update`.
4. **Devcontainer.** This adds a `.devcontainer/` folder: a Linux Docker sandbox with the pinned Godot, screenshot support and Claude Code inside. It lets Claude run long, unattended sessions with wide permissions without touching their own machine. It's only useful if they have Docker and an editor that opens dev containers (VS Code with the Dev Containers extension, for example). It adds files only and changes nothing else. Recommend **no** unless they know they want it. `/godot-kit:update` can add it later with `--devcontainer`.

Don't ask about folder layout. Use the defaults (`scripts/core`, `tests/unit`, `tests/scenarios`) unless the project clearly uses other folders; then pass `--core-dir`, `--unit-dir` or `--scenarios-dir`.

## 3. Run the installer

Dry-run first and show the user the summary in a few lines:

```
python3 "${CLAUDE_PLUGIN_ROOT}/scripts/install.py" init --project . --dry-run \
  --profile <p> --dimension <2d|3d> --godot <version> --targets <list> \
  --review <block|off> --human-review <advise|block|off> \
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
- that `/godot-kit:verify` runs the full gate, and `/godot-kit:scenario <name>` writes play-through tests;
- if commit review is off, one line on how to turn it on later (set `review.claude_commits` to `block` in `.godot-kit.json`, then run `/godot-kit:update`).
