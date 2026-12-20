class_name GkScenarioContext
extends RefCounted
## The API a GkScenario uses. Every method that waits is a coroutine: always `await` it.

var tree: SceneTree
var out_dir: String = ""
var can_screenshot: bool = false
## Frames to let the game settle before each step is recorded.
var settle_frames: int = 3
var steps: Array[Dictionary] = []
var notes: PackedStringArray = []
var skipped_reason: String = ""

var _runner: Node
var _logger: GkTraceLogger
var _log_cursor: int = 0
var _checks: Array[Dictionary] = []
var _step_started_ms: int = 0
var _fail_on_warnings: bool = false


func _init(
	scene_tree: SceneTree,
	runner: Node,
	logger: GkTraceLogger,
	output_dir: String,
	screenshots: bool,
	fail_on_warnings: bool
) -> void:
	tree = scene_tree
	_runner = runner
	_logger = logger
	out_dir = output_dir
	can_screenshot = screenshots
	_fail_on_warnings = fail_on_warnings
	_log_cursor = logger.size()
	_step_started_ms = Time.get_ticks_msec()


# --- Scenes -------------------------------------------------------------------


## The scene under test (follows change_scene_* calls made by the game itself).
func current() -> Node:
	var scene := tree.current_scene
	return null if scene == _runner else scene


## Instances `path` as the current scene and waits for it to settle.
func load_scene(path: String) -> Node:
	await unload_scene()
	var packed := load(path) as PackedScene
	if packed == null:
		expect(false, "scene loads: %s" % path)
		return null
	var scene := packed.instantiate()
	tree.root.add_child(scene)
	tree.current_scene = scene
	await wait_frames(settle_frames)
	return scene


func unload_scene() -> void:
	var scene := current()
	if scene != null:
		scene.queue_free()
		tree.current_scene = _runner
	await tree.process_frame


## The current scene's debug_state(), or {} if it has none.
func state() -> Dictionary:
	var scene := current()
	if scene == null or not scene.has_method(&"debug_state"):
		return {}
	var result: Variant = scene.call(&"debug_state")
	if result is Dictionary:
		return result
	return {}


## Calls a method on the current scene's root. Records a failed check if it is missing.
func call_scene(method: StringName, args: Array = []) -> Variant:
	var scene := current()
	if scene == null or not scene.has_method(method):
		expect(false, "current scene has %s()" % method)
		return null
	return scene.callv(method, args)


# --- Input and time -----------------------------------------------------------


## Tap/click at window pixel coordinates (same pixel space as the screenshots).
func tap(screen_pos: Vector2) -> void:
	await GkInput.tap(tree, screen_pos)


func press_action(action: StringName) -> void:
	await GkInput.press_action(tree, action)


func wait_frames(count: int) -> void:
	for _i: int in count:
		await tree.process_frame


func wait_seconds(seconds: float) -> void:
	await tree.create_timer(seconds).timeout


## Waits until `condition` returns true. Records a failed check on timeout.
func wait_until(condition: Callable, what: String, timeout_s: float = 5.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			expect(false, "within %.1fs: %s" % [timeout_s, what])
			return false
		await tree.process_frame
	return true


# --- Checks -------------------------------------------------------------------


func expect(condition: bool, what: String) -> bool:
	_checks.append({"ok": condition, "what": what})
	return condition


func expect_eq(actual: Variant, expected: Variant, what: String) -> bool:
	var same_kind := typeof(actual) == typeof(expected) or (_is_number(actual) and _is_number(expected))
	var ok: bool = same_kind and actual == expected  # Variant == Variant has no static type
	return expect(ok, "%s (got %s, want %s)" % [what, var_to_str(actual), var_to_str(expected)])


func note(text: String) -> void:
	notes.append(text)


## Marks the whole scenario as skipped (reported, exits 0). Return right after calling it.
func skip(reason: String) -> void:
	skipped_reason = reason


# --- Steps --------------------------------------------------------------------


## Closes the current step: screenshot, state snapshot, checks and errors since the last step.
func step(name: String) -> void:
	await wait_frames(settle_frames)
	var index := steps.size() + 1
	var shot := ""
	if can_screenshot:
		await RenderingServer.frame_post_draw
		var image := tree.root.get_texture().get_image()
		if image != null and not image.is_empty():
			shot = "%02d_%s.png" % [index, _slug(name)]
			image.save_png(out_dir.path_join(shot))
	var logs := _logger.since(_log_cursor)
	_log_cursor += logs.size()
	var blocking := logs.filter(func(entry: Dictionary) -> bool: return _is_blocking(entry))
	var failed_checks := _checks.filter(func(check: Dictionary) -> bool: return not check["ok"])
	(
		steps
		. append(
			{
				"index": index,
				"name": name,
				"ok": blocking.is_empty() and failed_checks.is_empty(),
				"ms": Time.get_ticks_msec() - _step_started_ms,
				"screenshot": shot,
				"checks": _checks.duplicate(),
				"log": logs,
				"state": state(),
			}
		)
	)
	_checks.clear()
	_step_started_ms = Time.get_ticks_msec()


## Called by the runner after run(): flushes trailing checks/errors into a final step.
func finish() -> void:
	if steps.is_empty() or not _checks.is_empty() or _logger.size() > _log_cursor:
		await step("end")


func passed() -> bool:
	return steps.all(func(entry: Dictionary) -> bool: return entry["ok"])


func _is_blocking(entry: Dictionary) -> bool:
	return entry["severity"] == "error" or (_fail_on_warnings and entry["severity"] == "warning")


func _slug(text: String) -> String:
	var regex := RegEx.create_from_string("[^a-z0-9]+")
	return regex.sub(text.to_lower(), "_", true).trim_prefix("_").trim_suffix("_").left(40)


func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT
