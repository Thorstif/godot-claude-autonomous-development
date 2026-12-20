---
name: verify
description: Run a godot-kit project's full quality gate (parse check, unit tests, smoke scenario, native build, visual scenarios) and report results. Use before saying a task is done, or when asked to verify or check the game.
argument-hint: "[scenario names, comma-separated]"
---

Run the gates in order. If one fails, fix the cause and re-run that gate before moving on, unless the user only asked for a report. Read `.godot-kit.json` first: `profile`, `native.enabled` and `gates` decide which gates apply.

1. Native projects (`native.enabled`): `tools/gk/native.sh all`. Run it first, because GDScript checks load the built library.
2. `tools/gk/check.sh`
3. `tools/gk/test.sh` (skip with a note if GUT isn't installed; for jams only if tests exist)
4. `tools/gk/scenario.sh smoke_all_scenes`
5. Visual scenarios: run `$ARGUMENTS` if given. Otherwise, if the change touched scenes, UI, camera or input, run the scenarios covering those flows (`ls` the folder in `scenarios_dir`). If none covers the change, write one with `/godot-kit:scenario` first.

For every scenario run:

- Read `.test_traces/<name>/summary.md` first.
- Open the PNG of every failed step and say what's wrong in it.
- For UI or layout changes, open **every** step's PNG, not just failures. Look for clipped or overlapping text, things off-screen, wrong draw order, and anything hard to tap on a phone. A passing scenario that looks wrong is a failure.
- If the summary says screenshots were OFF, say so: nothing visual was verified.

Report as a short table: gate, result, one-line note. List anything you couldn't run and why. Don't call the task done if a gate failed, or was skipped for a reason the user hasn't accepted.
