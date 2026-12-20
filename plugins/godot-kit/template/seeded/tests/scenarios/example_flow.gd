extends GkScenario
## TEMPLATE for a flow scenario: copy it per flow, rename it, replace the TODOs.
## Each `await ctx.step(...)` becomes one row in summary.md and one screenshot.
## Reports SKIP until MAIN_SCENE exists.

const MAIN_SCENE := "res://scenes/main.tscn"  # TODO: the scene this flow starts in


func run(ctx: GkScenarioContext) -> void:
	if not ResourceLoader.exists(MAIN_SCENE):
		ctx.skip("%s doesn't exist yet" % MAIN_SCENE)
		return

	var root := await ctx.load_scene(MAIN_SCENE)
	if root == null:
		return
	ctx.expect(root.has_method(&"debug_state"), "scene root implements debug_state()")
	await ctx.step("scene loaded")

	# TODO: drive the game the way a player does, through InputMap actions...
	if InputMap.has_action(&"ui_accept"):
		await ctx.press_action(&"ui_accept")
	await ctx.step("after ui_accept")

	# ...or by tapping a position the scene computes for you. Never hard-code pixels:
	# var target: Variant = ctx.call_scene(&"debug_cell_to_screen", [5, 3])
	# if target is Vector2:
	# 	await ctx.tap(target)

	# TODO: assert on ctx.state() (the scene's debug_state()), then close the step.
	# ctx.expect_eq(ctx.state().get("score"), 1, "pressing accept scores a point")
	# await ctx.step("point scored")
