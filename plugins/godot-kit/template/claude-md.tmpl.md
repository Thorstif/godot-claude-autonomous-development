## Engine (hard pins)

- **Godot {{godot_version}}**, GDScript{{#if native}} plus native C++ ({{native_kind}}){{/if}}. The pin lives in `.godot-kit.json`. If `godot --version` disagrees, stop and say so.
- Training data mixes Godot 3 and early Godot 4. **If an API looks unfamiliar, or you aren't sure it exists in {{godot_minor}}, check it with the `godot-kit:godot-docs` agent before using it.** Never write: `yield`, `export var`, `onready var`, `KinematicBody`, `Spatial`, `instance()`, `connect("sig", self, "method")`, or the `TileMap` node (deprecated in 4.3).
{{#if web}}
- Renderer: **Compatibility** (`gl_compatibility`), required for the Web export. Don't use Forward+/Mobile-only features (SDFGI, volumetric fog, compute shaders).
{{/if}}
{{#if dimension=2d}}
- Tiles: **`TileMapLayer`**, one node per layer. Never `TileMap`.
{{/if}}
{{#if dimension=3d}}
- Grid-based 3D boards: **`GridMap`**. Any 2D tile layer: `TileMapLayer`, never `TileMap`.
{{/if}}

## Commands: the loop is headless

Run these yourself. Never ask the human to press Play to check something you can check here.

| Purpose | Command |
|---|---|
| Parse-check scripts | `tools/gk/check.sh` (`--changed` for git-modified files, or file paths) |
| Unit tests (GUT) | `tools/gk/test.sh` (optionally a folder or file) |
| Load every scene | `tools/gk/scenario.sh smoke_all_scenes` |
| Scripted play-through with screenshots | `tools/gk/scenario.sh <name>` (`--grid`, `RES=390x844` for phone portrait) |
| Release export | `tools/gk/export.sh` (preset "{{export_preset}}") |
| Upload to itch.io (optional) | `/godot-kit:publish-itch`. Only when the user asks, with their go-ahead for each upload. Never run `butler login` or handle itch.io API keys |
{{#if native}}
| Native build / tests | `tools/gk/native.sh build`, `tools/gk/native.sh test` |
{{/if}}
| Drive a running game | `godot --path . -- --dev-bridge --grid`, then `python3 tools/gk/bridge.py <op>` |

Scenario traces land in `.test_traces/<name>/`. Read `summary.md` first, then **open the PNGs**. A passing scenario with a wrong-looking screenshot is a failure. Screenshots need a renderer: `scenario.sh` uses `xvfb-run` when there's no display, and `--headless` runs record no screenshots.

## Definition of done

{{#if profile=game}}
1. `tools/gk/check.sh` is clean.
2. `tools/gk/test.sh` passes, and new logic has new tests.
3. `tools/gk/scenario.sh smoke_all_scenes` passes.
4. UI, camera, input or flow changes: a scenario covers it and you looked at its screenshots.
{{/if}}
{{#if profile=jam}}
This is a game jam: speed beats architecture. Still:
1. `tools/gk/check.sh` is clean (typing rules still apply; they cost you nothing).
2. `tools/gk/scenario.sh smoke_all_scenes` passes.
3. Unit tests only for logic that's easy to get wrong (scoring, timers, procedural generation).
{{/if}}
{{#if profile=addon}}
This project's product is the addon in `{{addon_dir}}`. Everything else (demo scenes, tests) exists to exercise it.
1. `tools/gk/check.sh` is clean.
2. `tools/gk/test.sh` passes, and every public method has tests.
3. `tools/gk/scenario.sh smoke_all_scenes` passes (the demo scenes load).
4. A public API change updates `{{addon_dir}}/README.md` and bumps `version` in `plugin.cfg` (semver).
{{/if}}
{{#if native}}
- Native changes: `tools/gk/native.sh build` and `tools/gk/native.sh test` pass, then the GDScript checks above, because they load the rebuilt library.
{{/if}}

Say which checks you ran. Never weaken a check to make it pass: don't delete or skip tests, lower warning levels, or add scenes to `smoke.skip` in `.godot-kit.json` without asking.

## Architecture

{{#if profile=game}}
- **Rules don't touch the scene tree.** Game rules (grid, turns, combat, economy, AI, generation) live in `{{core_dir}}` as `RefCounted` classes: no `extends Node`, `get_node`, `get_tree`, autoload references or `await`. That keeps them headless-testable and lets AI and generators simulate.
- **Determinism:** randomness goes through a `RandomNumberGenerator` passed in and seeded per run. Never global `randi()`/`randf()`/`randomize()` in core.
- Core reports what happened through return values or signals; views animate it. Views issue commands; they never mutate core state directly.
- Tunable data lives in `Resource` subclasses and `.tres` files, not constants in code.
{{/if}}
{{#if profile=jam}}
- Keep it simple: scenes with scripts are fine. Pull logic into a plain `RefCounted` class only when it gets tricky enough to deserve a test.
{{/if}}
{{#if profile=addon}}
- The addon is self-contained: nothing in `{{addon_dir}}` may reference code outside it. No required autoloads unless `plugin.cfg`'s plugin script registers them, and the README says so.
- The public API is everything without a leading `_`. Keep it small, typed and documented with `##` doc comments.
- Editor-only code lives in `@tool` scripts and stays out of the runtime path.
{{/if}}
- Every gameplay scene's root script implements `func debug_state() -> Dictionary` with the state worth seeing in a trace (positions, health, turn, selection). Scenarios assert on it.
- Input goes through InputMap actions. If the game targets touch, there are no hover-only interactions and tap targets are at least 48 px.

## GDScript rules (hard)

- **Static typing everywhere**: every variable, parameter and return type (`:=` is fine when the type is obvious). `untyped_declaration` is an *error* in `project.godot`; don't change it.
- **Signals up, calls down.** Never `get_parent()` or `../` paths to reach parents or siblings.
- **Connect signals in code** (`button.pressed.connect(_on_pressed)`). First check the `.tscn` has no `[connection ...]` for the same signal, or handlers fire twice.
- Cache nodes: `@onready var _x: Type = %Name`. Use scene-unique names over long paths. No `get_node()` in `_process`.
- **Autoloads only for truly global state.** Ask before adding one.
- `class_name` on any script another script references. No `await` in `_process`/`_physics_process`. Private members start with `_`.

## Scene and resource files

`.tscn`/`.tres` are text and you may edit them:
- Never invent `uid="uid://..."` values; omit `uid` on new `ext_resource` lines and Godot fills it in.
- `ext_resource`/`sub_resource` ids must be unique within a file.
- Godot 4.4+ keeps a `.uid` file next to every script and shader: commit it, and move or rename it with its script.
- After editing a scene, run the smoke scenario. It's the only check that loads it.
{{#if native}}

## Native code ({{native_kind}})

{{#if native_kind=module}}
- This is an **engine module**: Godot itself is rebuilt with it. `godot_bin` in `.godot-kit.json` must point at the custom editor build (e.g. `bin/godot.linuxbsd.editor.x86_64`), never a stock Godot, and the Web export needs custom export templates built the same way.
{{/if}}
- Source lives in {{native_paths}}. Build with `tools/gk/native.sh build` after every C++ change; the Stop hook builds and tests automatically when native files changed.
- GDScript only sees the rebuilt library after a build. If a GDScript check fails with "identifier not declared" for a native class, build first, then re-run `godot --headless --import`.
- Keep the boundary narrow: the simulation stays in C++, Godot handles presentation. Expose a few coarse methods and signals, not per-entity calls every frame.
- Memory: `Ref<T>` for `RefCounted` types, `memnew`/`memdelete` for others, never raw `new`/`delete` on Godot objects. Nothing that blocks the main thread.
- Register every exposed class and method in the binding code ({{#if native_kind=module}}`register_types.cpp` and `_bind_methods`{{/if}}{{#if native_kind=gdextension}}`register_types.cpp`, `_bind_methods` and the `.gdextension` file{{/if}}). A missing binding is a silent failure in GDScript.
{{/if}}
{{#if review}}

## Commits

- Stage with `git add` in one command, then run `git commit` alone. Combined commands are refused because the commit review runs before the command and wouldn't see what you staged in it.
- A separate reviewer checks every commit against `.godot-kit/rubric.md`. If it blocks, fix the findings, re-stage and commit again.
- If you think a finding is wrong after one retry, stop and ask. Never skip hooks (`--no-verify`, `-n`).
{{/if}}

## Authority

**Decide on your own:** implementation within the architecture above; new tests and scenarios; refactors inside one module; scene layout; names; bug fixes with a test that reproduces them{{#if profile=jam}}; gameplay tuning (note what you changed){{/if}}.

**Ask first:** new autoloads, addons or dependencies; `project.godot` or export preset changes; Resource schema changes that existing `.tres` files rely on; {{#unless profile=jam}}gameplay and balance decisions; {{/unless}}{{#if profile=addon}}public API changes; {{/if}}deleting files you didn't create; Godot version changes (use `/godot-kit:upgrade-godot`).

**Never:** `git push`, force-push or rewrite history; edit vendored addons ({{vendored_addons}}), `.godot/`, or the kit's own files (`addons/godot_kit/`, `tools/gk/`, `.godot-kit/rubric.md`; they're updated with `/godot-kit:update`); disable or delete a failing test to get green; bypass the commit review; change `core.hooksPath` or the `gk.*` git settings. To read them, use `git config --get <key>`: the form without `--get` is denied, along with any command chained to it.

When you hit an "ask first" item mid-task, finish everything else, then ask once with a concrete proposal.
{{#if collaboration=pair}}

## Working style: pair mode

The developer writes the core logic themselves. For new systems in `{{core_dir}}`, propose the design, write the failing tests and typed stubs, and explain what's left to implement. Write the full implementation only when told to "drive". Tools, tests, scenarios, scene plumbing and bug fixes are always fine to do in full.
{{/if}}
