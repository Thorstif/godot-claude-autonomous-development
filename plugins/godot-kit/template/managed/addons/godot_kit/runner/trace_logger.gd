class_name GkTraceLogger
extends Logger
## Captures engine and script errors (push_error, script runtime errors, failed
## asserts, engine ERR_* macros) so a scenario can fail on errors that would
## otherwise only scroll past in the console.
##
## Registered with OS.add_logger() by the scenario runner. Logger virtuals may be
## called from any thread, so all access goes through a mutex. Never print from
## inside this class: printing would re-enter the logger.

var _mutex := Mutex.new()
var _entries: Array[Dictionary] = []


func _log_error(
	function: String,
	file: String,
	line: int,
	code: String,
	rationale: String,
	_editor_notify: bool,
	error_type: int,
	script_backtraces: Array[ScriptBacktrace]
) -> void:
	var kinds: PackedStringArray = ["error", "warning", "script", "shader"]
	var entry := {
		"severity": "warning" if error_type == Logger.ERROR_TYPE_WARNING else "error",
		"kind": kinds[clampi(error_type, 0, kinds.size() - 1)],
		"message": rationale if not rationale.is_empty() else code,
		"where": "%s:%d in %s()" % [file, line, function],
	}
	if not script_backtraces.is_empty():
		var trace: ScriptBacktrace = script_backtraces[0]
		var frames: PackedStringArray = []
		for i: int in trace.get_frame_count():
			frames.append(
				"%s:%d %s()" % [trace.get_frame_file(i), trace.get_frame_line(i), trace.get_frame_function(i)]
			)
		entry["backtrace"] = frames
	_append(entry)


func _log_message(message: String, error: bool) -> void:
	# Plain print() output is ignored. printerr() output is recorded for context
	# but does not fail a step on its own.
	if error:
		_append({"severity": "stderr", "kind": "stderr", "message": message.strip_edges(), "where": ""})


func size() -> int:
	_mutex.lock()
	var count := _entries.size()
	_mutex.unlock()
	return count


## Entries logged at or after `cursor` (an earlier size()).
func since(cursor: int) -> Array[Dictionary]:
	_mutex.lock()
	var slice: Array[Dictionary] = []
	slice.assign(_entries.slice(cursor))
	_mutex.unlock()
	return slice


func _append(entry: Dictionary) -> void:
	_mutex.lock()
	_entries.append(entry)
	_mutex.unlock()
