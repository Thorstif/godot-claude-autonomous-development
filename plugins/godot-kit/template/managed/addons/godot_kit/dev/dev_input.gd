class_name GkInput
extends RefCounted
## Synthetic input shared by scenarios and the dev bridge.
##
## Positions are window pixels, which match screenshot pixels as long as the
## project's stretch mode is "canvas_items" or "disabled" (the godot-kit installer sets it in project.godot).
## Events go through Input.parse_input_event(), so they reach _input,
## _unhandled_input and GUI controls exactly like real input.


static func tap(tree: SceneTree, screen_pos: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = screen_pos
	motion.global_position = screen_pos
	Input.parse_input_event(motion)
	await tree.process_frame
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = screen_pos
		click.global_position = screen_pos
		Input.parse_input_event(click)
		await tree.process_frame


static func press_action(tree: SceneTree, action: StringName) -> void:
	if not InputMap.has_action(action):
		push_error("GkInput: unknown input action '%s'" % action)
		return
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		await tree.process_frame
