extends Node
## Step-scenario runner. Normally launched through tools/gk/scenario.sh. Directly:
##   godot --path . res://addons/godot_kit/runner/scenario_runner.tscn -- --scenario=NAME[,NAME|all]
##        [--out=DIR] [--timeout=SECONDS] [--grid] [--fail-on-warnings]
##
## For each scenario it writes <out>/<name>/trace.json, summary.md and one PNG per step.
## Exit code: 0 = all passed or skipped, 1 = a scenario failed, 2 = timeout or usage error.

## Project scenarios first, then the kit's built-in ones (smoke_all_scenes).
## The project folder can be changed with "scenarios_dir" in res://.godot-kit.json.
const KIT_SCENARIO_DIR := "res://addons/godot_kit/scenarios"
const DEFAULT_SCENARIO_DIR := "res://tests/scenarios"
const DEFAULT_OUT := "res://.test_traces"
const DEFAULT_TIMEOUT_S := 120.0

var _logger := GkTraceLogger.new()
var _results: Array[Dictionary] = []
var _out_root: String = ""
var _active: GkScenarioContext = null
var _active_name: String = ""
var _active_started_ms: int = 0
var _done: bool = false


func _ready() -> void:
	OS.add_logger(_logger)
	_run.call_deferred(_parse_args(OS.get_cmdline_user_args()))


func _run(args: Dictionary) -> void:
	var requested := String(args.get("scenario", ""))
	if requested.is_empty():
		printerr("usage: -- --scenario=NAME[,NAME|all] [--out=DIR] [--timeout=S] [--grid] [--fail-on-warnings]")
		_finish(2)
		return
	var names: PackedStringArray = _all_scenario_names() if requested == "all" else requested.split(",", false)

	_out_root = ProjectSettings.globalize_path(String(args.get("out", DEFAULT_OUT)))
	DirAccess.make_dir_recursive_absolute(_out_root)
	_write_text(_out_root.path_join(".gdignore"), "")  # keep Godot from importing trace PNGs

	var timeout_s := float(args.get("timeout", DEFAULT_TIMEOUT_S))
	get_tree().create_timer(timeout_s, true, false, true).timeout.connect(_on_timeout)

	if args.has("grid"):
		var grid := get_node_or_null(^"/root/GkDebugGrid") as CanvasLayer
		if grid != null:
			grid.visible = true

	var screenshots := DisplayServer.get_name() != "headless"
	for scenario_name: String in names:
		await _run_one(scenario_name.strip_edges(), screenshots, args.has("fail-on-warnings"))
	_finish(0 if _all_passed() else 1)


func _run_one(scenario_name: String, screenshots: bool, fail_on_warnings: bool) -> void:
	var dir := _out_root.path_join(scenario_name)
	_reset_dir(dir)
	var ctx := GkScenarioContext.new(get_tree(), self, _logger, dir, screenshots, fail_on_warnings)
	_active = ctx
	_active_name = scenario_name
	_active_started_ms = Time.get_ticks_msec()

	var path := _scenario_path(scenario_name)
	var script := load(path) as GDScript
	var scenario: GkScenario = null
	if script != null:
		scenario = script.new() as GkScenario
	if scenario == null:
		ctx.expect(false, "%s exists and extends GkScenario" % path)
	else:
		await scenario.run(ctx)
	if ctx.skipped_reason.is_empty():
		await ctx.finish()
	await ctx.unload_scene()
	_record(scenario_name, ctx, false)
	_active = null


func _on_timeout() -> void:
	if _done:
		return
	if _active != null:
		_active.note("Timed out during this scenario; later steps never ran.")
		_record(_active_name, _active, true)
	_finish(2)


func _finish(code: int) -> void:
	if _done:
		return
	_done = true
	OS.remove_logger(_logger)
	for result: Dictionary in _results:
		print(
			(
				"%-7s %s  (%d steps, %.1fs)  %s"
				% [
					result["status"],
					result["scenario"],
					result["steps"],
					float(result["duration_ms"]) / 1000.0,
					result["summary"]
				]
			)
		)
	get_tree().quit(code)


# --- Output -------------------------------------------------------------------


func _record(scenario_name: String, ctx: GkScenarioContext, timed_out: bool) -> void:
	var status := "PASS"
	if not ctx.skipped_reason.is_empty():
		status = "SKIP"
	elif timed_out:
		status = "TIMEOUT"
	elif not ctx.passed():
		status = "FAIL"
	var data := {
		"scenario": scenario_name,
		"status": status,
		"duration_ms": Time.get_ticks_msec() - _active_started_ms,
		"godot": Engine.get_version_info()["string"],
		"display": DisplayServer.get_name(),
		"renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method", ""),
		"window": "%dx%d" % [get_window().size.x, get_window().size.y],
		"screenshots": ctx.can_screenshot,
		"skipped_reason": ctx.skipped_reason,
		"notes": ctx.notes,
		"steps": ctx.steps,
	}
	_write_text(ctx.out_dir.path_join("trace.json"), JSON.stringify(data, "  "))
	var summary_path := ctx.out_dir.path_join("summary.md")
	_write_text(summary_path, _summary_markdown(data))
	(
		_results
		. append(
			{
				"scenario": scenario_name,
				"status": status,
				"steps": ctx.steps.size(),
				"duration_ms": data["duration_ms"],
				"summary": summary_path,
			}
		)
	)


func _summary_markdown(data: Dictionary) -> String:
	var lines: PackedStringArray = []
	lines.append("# %s: %s" % [data["scenario"], data["status"]])
	lines.append("")
	lines.append(
		(
			"Godot %s · display %s · window %s · screenshots %s · %.1f s"
			% [
				data["godot"],
				data["display"],
				data["window"],
				"on" if data["screenshots"] else "OFF (headless)",
				float(data["duration_ms"]) / 1000.0
			]
		)
	)
	if not String(data["skipped_reason"]).is_empty():
		lines.append("")
		lines.append("Skipped: %s" % data["skipped_reason"])
	for text: String in data["notes"]:
		lines.append("")
		lines.append("Note: %s" % text)
	var steps: Array = data["steps"]
	if steps.is_empty():
		return "\n".join(lines) + "\n"

	lines.append("")
	lines.append("| # | Step | Result | Screenshot |")
	lines.append("|---|---|---|---|")
	for entry: Dictionary in steps:
		lines.append(
			(
				"| %d | %s | %s | %s |"
				% [entry["index"], entry["name"], "ok" if entry["ok"] else "**FAIL**", entry["screenshot"]]
			)
		)

	var failures := steps.filter(func(entry: Dictionary) -> bool: return not entry["ok"])
	if not failures.is_empty():
		lines.append("")
		lines.append("## Failures")
		for entry: Dictionary in failures:
			lines.append("")
			lines.append("### %d. %s" % [entry["index"], entry["name"]])
			for check: Dictionary in entry["checks"]:
				if not check["ok"]:
					lines.append("- check failed: %s" % check["what"])
			for log_entry: Dictionary in entry["log"]:
				if log_entry["severity"] != "stderr":
					lines.append("- %s: %s  (%s)" % [log_entry["kind"], log_entry["message"], log_entry["where"]])
			lines.append("- state: `%s`" % JSON.stringify(entry["state"]))
	return "\n".join(lines) + "\n"


# --- Helpers ------------------------------------------------------------------


func _parse_args(raw: PackedStringArray) -> Dictionary:
	var args := {}
	for arg: String in raw:
		if not arg.begins_with("--"):
			continue
		var body := arg.trim_prefix("--")
		var eq := body.find("=")
		if eq == -1:
			args[body] = true
		else:
			args[body.left(eq)] = body.substr(eq + 1)
	return args


func _scenario_dirs() -> PackedStringArray:
	var project_dir := String(GkConfig.load_config().get("scenarios_dir", DEFAULT_SCENARIO_DIR))
	return PackedStringArray([project_dir, KIT_SCENARIO_DIR])


## The project's scenario wins over a kit scenario of the same name.
func _scenario_path(scenario_name: String) -> String:
	for dir: String in _scenario_dirs():
		var candidate := dir.path_join(scenario_name + ".gd")
		if ResourceLoader.exists(candidate):
			return candidate
	return _scenario_dirs()[0].path_join(scenario_name + ".gd")


func _all_scenario_names() -> PackedStringArray:
	var names: PackedStringArray = []
	for dir: String in _scenario_dirs():
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for file_name: String in DirAccess.get_files_at(dir):
			var base := file_name.get_basename()
			if file_name.ends_with(".gd") and not file_name.begins_with("_") and not names.has(base):
				names.append(base)
	names.sort()
	return names


func _all_passed() -> bool:
	return _results.all(func(result: Dictionary) -> bool: return result["status"] in ["PASS", "SKIP"])


func _reset_dir(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for file_name: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file_name))


func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("ScenarioRunner: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return
	file.store_string(text)
	file.close()
