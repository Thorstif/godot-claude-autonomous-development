class_name GkScenario
extends RefCounted
## Base class for step scenarios in res://tests/scenarios/.
##
## Override run(). Each `await ctx.step("...")` closes a step and records:
##   - a screenshot (when a renderer is available),
##   - the current scene's debug_state(),
##   - every ctx.expect*() made since the previous step,
##   - every engine/script error logged since the previous step.
## A step fails if any check failed or any error was logged.
##
## Run with: tools/gk/scenario.sh <file name without .gd>


func run(ctx: GkScenarioContext) -> void:
	await ctx.wait_frames(1)
	ctx.expect(false, "run() is overridden")
