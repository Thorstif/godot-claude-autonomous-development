extends GkScenario
## Built-in scenario: loads every scene in the project, lets it run briefly, and records
## one step per scene. Any engine or script error raised while a scene loads or runs
## fails that step. Runtime errors only appear when a scene is actually reached.
##
## Settings in res://.godot-kit.json:
##   "smoke": {"scene_roots": ["res://"], "exclude_dirs": [...], "skip": [...], "run_frames": 10}
## "skip" lists scenes that can't run standalone. Adding to it needs the human's OK.

const DEFAULT_EXCLUDES: Array[String] = ["res://addons", "res://tests", "res://.godot", "res://build"]


func run(ctx: GkScenarioContext) -> void:
	var roots: Array = GkConfig.get_value("smoke.scene_roots", ["res://"])
	var excludes: Array = DEFAULT_EXCLUDES.duplicate()
	excludes.append_array(GkConfig.get_value("smoke.exclude_dirs", []))
	var skip: Array = GkConfig.get_value("smoke.skip", [])
	var run_frames := int(GkConfig.get_value("smoke.run_frames", 10))

	var paths: Array[String] = []
	for root: Variant in roots:
		_collect_scenes(String(root).trim_suffix("/") if String(root) != "res://" else "res://", excludes, paths)
	paths.sort()
	if paths.is_empty():
		ctx.note("No .tscn files found under %s." % str(roots))
		return
	for path: String in paths:
		if path in skip:
			ctx.note("Skipped by smoke.skip: %s" % path)
			continue
		var scene := await ctx.load_scene(path)
		if scene != null:
			await ctx.wait_frames(run_frames)
		await ctx.step(path.trim_prefix("res://"))


func _collect_scenes(dir: String, excludes: Array, into: Array[String]) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for excluded: Variant in excludes:
		if dir == String(excluded) or dir.begins_with(String(excluded) + "/"):
			return
	for file_name: String in DirAccess.get_files_at(dir):
		if file_name.ends_with(".tscn"):
			into.append(dir.path_join(file_name))
	for sub: String in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			_collect_scenes(dir.path_join(sub), excludes, into)
