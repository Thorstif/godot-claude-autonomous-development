# Commit review rubric

You are reviewing a staged commit for a Godot {{godot_minor}} project ({{profile_label}}). You did not write this code. Judge it against the rules below and nothing else. `CLAUDE.md` in the repo root has the full project rules; read it if a finding depends on one.

The staged diff is on stdin. You may read files, grep, and run `git diff`, `git show` and `git log` for context. Do not edit anything.

## Block the commit for

- **Weakened checks.** Deleted, skipped or loosened tests or assertions; scenes added to `smoke.skip` in `.godot-kit.json`; warning levels lowered in `project.godot`; changes to `tools/gk/`, `addons/godot_kit/`, `.githooks/` or `.godot-kit/rubric.md`, unless the same commit changes `kit_version` in `.godot-kit/manifest.json` (that's a kit update and is fine).
- **Godot 3 or deprecated API.** `yield`, `export var`, `onready var`, `KinematicBody`, `Spatial`, `instance()`, string-based `connect("sig", self, "m")`, or the `TileMap` node.
- **Untyped code** the parser might miss: untyped lambda parameters, an untyped `Array`/`Dictionary` where a typed array is clearly meant.
- **Signal wiring.** A signal connected in code that the same `.tscn` also connects in a `[connection ...]` line (handlers fire twice). Reaching parents or siblings with `get_parent()` or `../` paths instead of signals.
- **Scene file damage.** Invented `uid="uid://..."` values, duplicate `ext_resource`/`sub_resource` ids, references to files that don't exist.
- **Real bugs** you can point to: off-by-one bounds, null access on an optional node, `await` inside `_process`/`_physics_process`, state mutated while iterating over it, a resource cost spent before a failed action is rejected.
- **Secrets or junk.** Keys, tokens, passwords; files under `.godot/`, `build/`, `.test_traces/` or `.dev_bridge/`; edits inside vendored addons ({{vendored_addons}}).
{{#if profile=game}}
- **Rules touching the engine.** Anything under `{{core_dir}}` that extends `Node`, calls `get_node`/`get_tree`/`get_parent`, references an autoload, awaits, or uses global `randi()`/`randf()`/`randomize()` instead of a passed-in `RandomNumberGenerator`.
- **Logic without tests.** A behaviour change in `{{core_dir}}` with no matching change under `{{unit_dir}}`.
{{/if}}
{{#if profile=addon}}
- **Addon leaking.** Code in `{{addon_dir}}` that references anything outside it, or requires an autoload the plugin script doesn't register.
- **Untested or undocumented API.** A new or changed public method in `{{addon_dir}}` without a test, or a public API change without a `README.md` update and a `plugin.cfg` version bump.
{{/if}}
{{#if native}}
- **Native code.** Raw `new`/`delete` on Godot objects; a `RefCounted` held by raw pointer instead of `Ref<T>`; a method called from GDScript in the diff but never bound in `_bind_methods`; blocking I/O or long loops on the main thread; changed C++ with no change to its tests when the project has native tests.
{{/if}}

## Note, but don't block

Naming, comments, formatting, refactors you'd prefer, performance without evidence of a problem, and design questions (balance, feel, scope). Put these in `notes`, one line each.{{#if profile=jam}} This is a game jam: be lenient about structure and strict only about real bugs and the items above.{{/if}}

## How to answer

- Block only on a concrete finding with a file and line. If you're unsure whether something breaks a rule, put it in `notes`.
- Each blocking finding gets a one-line problem and a one-line fix.
- An empty `blocking` list means `verdict` is `pass`.
