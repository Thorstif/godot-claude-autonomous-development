extends CanvasLayer
## Dev-only labelled screen grid: columns A-L, rows 1-8, scaled to the window.
## Gives the human and Claude shared names for screen regions
## ("the AP bar spans C8-F8, move it up one row") instead of "nudge it left".
## Toggle with F3 in debug builds; scenarios switch it on with --grid.
## Removes itself in release builds.

const COLUMNS := 12
const ROWS := 8
const LINE_COLOR := Color(1.0, 0.2, 0.8, 0.35)
const LABEL_COLOR := Color(1.0, 0.2, 0.8, 0.9)
const FONT_SIZE := 14

var _canvas: Control


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = OS.get_cmdline_user_args().has("--grid")
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_grid)
	_canvas.resized.connect(_canvas.queue_redraw)
	add_child(_canvas)


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_F3:
		visible = not visible
		get_viewport().set_input_as_handled()


func _draw_grid() -> void:
	var area := _canvas.size
	var cell := Vector2(area.x / COLUMNS, area.y / ROWS)
	var font := ThemeDB.fallback_font
	for column: int in COLUMNS + 1:
		_canvas.draw_line(Vector2(cell.x * column, 0.0), Vector2(cell.x * column, area.y), LINE_COLOR)
	for row: int in ROWS + 1:
		_canvas.draw_line(Vector2(0.0, cell.y * row), Vector2(area.x, cell.y * row), LINE_COLOR)
	for column: int in COLUMNS:
		for row: int in ROWS:
			var label := "%s%d" % [char(65 + column), row + 1]
			var origin := Vector2(cell.x * column + 4.0, cell.y * row + FONT_SIZE + 2.0)
			_canvas.draw_string(font, origin, label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, LABEL_COLOR)
