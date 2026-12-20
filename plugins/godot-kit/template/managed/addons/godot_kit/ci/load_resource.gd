extends SceneTree
## Loads each resource path given after `--` (and instantiates scenes), then exits.
## Exit 1 if anything failed to load. Used by the edit hook for .tscn/.tres files:
##   godot --headless --path . -s res://addons/godot_kit/ci/load_resource.gd -- scenes/battle/battle.tscn


func _initialize() -> void:
	var failed := 0
	for arg: String in OS.get_cmdline_user_args():
		var path := arg if arg.begins_with("res://") else "res://" + arg
		var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if resource == null:
			printerr("LOAD FAILED: ", path)
			failed += 1
			continue
		var packed := resource as PackedScene
		if packed != null:
			var instance := packed.instantiate()
			if instance == null:
				printerr("INSTANTIATE FAILED: ", path)
				failed += 1
			else:
				instance.free()
		print("loaded: ", path)
	quit(1 if failed > 0 else 0)
