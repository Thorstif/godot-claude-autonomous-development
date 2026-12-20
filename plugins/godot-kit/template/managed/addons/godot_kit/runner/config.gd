class_name GkConfig
extends RefCounted
## Reads res://.godot-kit.json, the project's godot-kit settings (written by the installer,
## owned by the project). Returns {} if it's missing or invalid.

const PATH := "res://.godot-kit.json"


static func load_config() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if parsed is Dictionary:
		return parsed
	return {}


## Reads a nested value such as get_value("smoke.skip", []).
static func get_value(key_path: String, fallback: Variant) -> Variant:
	var node: Variant = load_config()
	for key: String in key_path.split("."):
		if not (node is Dictionary) or not (node as Dictionary).has(key):
			return fallback
		node = (node as Dictionary)[key]
	return node
