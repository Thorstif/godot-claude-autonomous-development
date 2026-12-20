extends Node
## Dev-only command bridge: drive a running game through files, with no networking code.
## Active only in debug builds launched with `-- --dev-bridge`; otherwise it does nothing.
##
## Protocol (use tools/gk/bridge.py rather than writing files by hand):
##   request  .dev_bridge/inbox/<id>.json   {"id": "...", "op": "...", ...}
##   reply    .dev_bridge/outbox/<id>.json  {"id": "...", "ok": true|false, ...}
## Ops: ping, state, screenshot, tap {x,y}, action {name}, call {node, method, args},
##      scene {path}, wait {frames}, quit.

const POLL_SECONDS := 0.1

var _root_dir: String = ""
var _busy: bool = false


func _ready() -> void:
	if not (OS.is_debug_build() and OS.get_cmdline_user_args().has("--dev-bridge")):
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root_dir = ProjectSettings.globalize_path("res://").path_join(".dev_bridge")
	for sub: String in ["inbox", "outbox", "shots"]:
		DirAccess.make_dir_recursive_absolute(_root_dir.path_join(sub))
	var marker := FileAccess.open(_root_dir.path_join(".gdignore"), FileAccess.WRITE)
	if marker != null:
		marker.close()
	var timer := Timer.new()
	timer.wait_time = POLL_SECONDS
	timer.autostart = true
	timer.timeout.connect(_poll)
	add_child(timer)
	print("[DevBridge] listening in ", _root_dir)


func _poll() -> void:
	if _busy:
		return
	var inbox := _root_dir.path_join("inbox")
	for file_name: String in DirAccess.get_files_at(inbox):
		if not file_name.ends_with(".json"):
			continue  # skips the client's *.json.tmp files mid-write
		_busy = true
		await _handle(inbox.path_join(file_name))
		_busy = false
		return  # one command per poll


func _handle(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	DirAccess.remove_absolute(path)
	var id := path.get_file().get_basename()
	var parsed: Variant = JSON.parse_string(text)
	var reply: Dictionary = {"ok": false, "error": "request is not a JSON object"}
	if parsed is Dictionary:
		var command: Dictionary = parsed
		id = String(command.get("id", id))
		reply = await _execute(command)
	reply["id"] = id
	_write_json_atomic(_root_dir.path_join("outbox").path_join(id + ".json"), reply)


func _execute(command: Dictionary) -> Dictionary:
	var tree := get_tree()
	var scene := tree.current_scene
	var op := String(command.get("op", ""))
	match op:
		"ping":
			return {
				"ok": true,
				"scene": scene.scene_file_path if scene != null else "",
				"fps": Engine.get_frames_per_second(),
				"paused": tree.paused
			}
		"state":
			if scene == null or not scene.has_method(&"debug_state"):
				return {"ok": false, "error": "current scene has no debug_state()"}
			return {"ok": true, "state": scene.call(&"debug_state")}
		"screenshot":
			if DisplayServer.get_name() == "headless":
				return {"ok": false, "error": "running headless: no renderer, no screenshots"}
			await RenderingServer.frame_post_draw
			var image := get_viewport().get_texture().get_image()
			var file := _root_dir.path_join("shots").path_join("%s.png" % String(command.get("id", "shot")))
			var err := image.save_png(file)
			return {"ok": err == OK, "path": file, "error": error_string(err)}
		"tap":
			await GkInput.tap(tree, Vector2(float(command.get("x", 0.0)), float(command.get("y", 0.0))))
			return {"ok": true}
		"action":
			await GkInput.press_action(tree, StringName(String(command.get("name", ""))))
			return {"ok": true}
		"call":
			var target: Node = null
			if scene != null:
				target = scene.get_node_or_null(NodePath(String(command.get("node", "."))))
			var method := StringName(String(command.get("method", "")))
			if target == null or not target.has_method(method):
				return {"ok": false, "error": "no node '%s' with method %s()" % [command.get("node", "."), method]}
			var args: Array = _whole_floats_to_ints(command.get("args", []))
			return {"ok": true, "result": target.callv(method, args)}
		"scene":
			var err := tree.change_scene_to_file(String(command.get("path", "")))
			if err != OK:
				return {"ok": false, "error": error_string(err)}
			for _i: int in 3:
				await tree.process_frame
			return {"ok": true}
		"wait":
			for _i: int in int(command.get("frames", 1)):
				await tree.process_frame
			return {"ok": true}
		"quit":
			tree.quit()
			return {"ok": true}
	return {"ok": false, "error": "unknown op '%s'" % op}


## JSON has no ints; turn 5.0 back into 5 so typed `int` parameters accept it.
func _whole_floats_to_ints(value: Variant) -> Variant:
	if value is float and is_equal_approx(value, roundf(value)):
		return int(value)
	if value is Array:
		var out: Array = []
		for item: Variant in value:
			out.append(_whole_floats_to_ints(item))
		return out
	if value is Dictionary:
		var out_dict: Dictionary = {}
		for key: Variant in value:
			out_dict[key] = _whole_floats_to_ints(value[key])
		return out_dict
	return value


func _write_json_atomic(path: String, data: Dictionary) -> void:
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		push_error("DevBridge: cannot write %s" % tmp)
		return
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	DirAccess.rename_absolute(tmp, path)
