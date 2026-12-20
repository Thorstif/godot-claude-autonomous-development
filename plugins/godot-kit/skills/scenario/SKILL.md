---
name: scenario
description: Write, run or debug a godot-kit step scenario — a scripted play-through that saves a screenshot, game state and errors for each step. Use when a flow, UI or visual change needs checking, or a scenario is failing.
argument-hint: "<scenario_name> [what it should cover]"
---

Scenarios are GDScript files in the project's scenario folder (`scenarios_dir` in `.godot-kit.json`, default `tests/scenarios/`). They extend `GkScenario` and run with `tools/gk/scenario.sh <name>`. Traces go to `.test_traces/<name>/`.

## If the scenario `$0` doesn't exist yet, write it

Start from `example_flow.gd` in the scenario folder if it's there, or from the shape below. Rules:

- Drive the game as a player would: `ctx.tap()` and `ctx.press_action()`. Get screen positions from a debug helper on the scene root (e.g. `debug_cell_to_screen(x, y)`). Never hard-code pixels.
- One `await ctx.step("...")` per moment worth seeing. Name steps for what should now be true ("door opens after key"), not for the action.
- Assert on `ctx.state()` (the scene's `debug_state()`), not on pixels. If the state you need isn't exposed, add it to `debug_state()`.
- Wait with `ctx.wait_until(func() -> bool: ..., "what")`, never fixed sleeps.
- One flow per scenario, about 3 to 10 steps.

```gdscript
extends GkScenario

func run(ctx: GkScenarioContext) -> void:
	var root := await ctx.load_scene("res://scenes/main.tscn")
	if root == null:
		return
	await ctx.step("main scene loaded")
	await ctx.press_action(&"jump")
	await ctx.wait_until(func() -> bool: return ctx.state().get("on_floor") == false, "player left the floor")
	await ctx.step("player is airborne")
```

## Run and diagnose

1. `tools/gk/scenario.sh $0`. Add `--grid` when discussing positions (cells A1 to L8); set `RES=390x844` for phone portrait.
2. Read `.test_traces/$0/summary.md`.
3. For each failed step, open its PNG, and read its `log` and `state` in `trace.json`. Decide whether the game or the scenario is wrong. Fix the game unless the scenario's expectation is clearly wrong; if unsure, ask.
4. Re-run until it passes. Then open every step's PNG once and confirm it looks right.

## ctx API

| Call | Does |
|---|---|
| `await ctx.load_scene(path)` | Instance a scene as the current scene and let it settle; returns its root or null |
| `ctx.current()` / `ctx.state()` | Scene under test / its `debug_state()` |
| `ctx.call_scene(&"method", [args])` | Call a method on the scene root |
| `await ctx.tap(Vector2)` / `await ctx.press_action(&"name")` | Synthetic input (window pixels = screenshot pixels) |
| `await ctx.wait_frames(n)` / `wait_seconds(s)` / `wait_until(callable, "what", timeout)` | Waiting |
| `ctx.expect(bool, "what")` / `ctx.expect_eq(actual, expected, "what")` | Checks for the current step |
| `await ctx.step("name")` | Close the step: screenshot, state, checks and logged errors |
| `ctx.note(text)` / `ctx.skip(reason)` | Annotate / skip the whole scenario |

The built-in `smoke_all_scenes` scenario loads every scene; its settings are under `smoke` in `.godot-kit.json`.
