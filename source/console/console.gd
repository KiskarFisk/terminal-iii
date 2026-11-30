class_name Console
extends Node
## Terminal console: the status line (row 0), a scrolling region (rows 1-30) holding output
## and the command line, and the operator information area (row 31).
## Output is written at an emulated serial line rate. There is one console per terminal.
## Adapted from TERMINAL II: facility state removed; status line shows the terminal designation.

signal command_entered(text: String)

const STATUS_ROW := 0
const REGION_FIRST := 1
const REGION_LAST := 30
const INFORMATION_ROW := 31
const HISTORY_LIMIT := 50
## Longest command line, in characters; the line wraps across rows.
const INPUT_LIMIT := 240
const NEWLINE := -1

var text_buffer := TextBuffer.new()
var designation := "TERMINAL"
var prompt_text := ">"
var input_enabled := true
## Seconds since the console was started, shown on the status line.
var elapsed_seconds := 0.0

var _queue: Array = []
var _character_budget: float = 0.0
var _column: int = 0
var _row: int = REGION_FIRST
var _prompt_shown: bool = false
var _input: String = ""
var _caret: int = 0
## Rows the prompt and input currently occupy, starting at _row.
var _input_rows: int = 1
var _history: Array = []
var _history_index: int = -1
var _status_drawn := ""
var _information_drawn := false


func _ready() -> void:
	text_buffer.clear_all()


# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

## Queue a line of output. Long lines wrap at the screen width.
func print_line(text: String, attribute: int = TextBuffer.ATTRIBUTE_NORMAL) -> void:
	for character in text:
		_queue.append([TextBuffer.to_code(character), attribute])
	_queue.append([NEWLINE, 0])


func print_lines(lines: Array, attribute: int = TextBuffer.ATTRIBUTE_NORMAL) -> void:
	for line: String in lines:
		print_line(line, attribute)


func clear_screen() -> void:
	_queue.clear()
	text_buffer.clear_rows(REGION_FIRST, REGION_LAST)
	_column = 0
	_row = REGION_FIRST
	_prompt_shown = false


func is_output_pending() -> bool:
	return not _queue.is_empty()


func _emit_character(code: int, attribute: int) -> void:
	if code == NEWLINE:
		_newline()
		return
	if _column >= TextBuffer.COLUMNS:
		_newline()
	text_buffer.put(_column, _row, code, attribute)
	_column += 1


func _newline() -> void:
	_column = 0
	if _row >= REGION_LAST:
		text_buffer.scroll_up(REGION_FIRST, REGION_LAST)
	else:
		_row += 1


func _flush_queue(delta: float) -> void:
	if _queue.is_empty():
		return
	if _prompt_shown:
		_erase_prompt()
	var rate := int(Settings.get_value("output_rate"))
	var count := _queue.size()
	if rate > 0:
		_character_budget += delta * rate / 10.0
		count = mini(int(_character_budget), _queue.size())
		_character_budget -= count
	for index in range(count):
		var entry: Array = _queue[index]
		_emit_character(entry[0], entry[1])
	_queue = _queue.slice(count)
	if _queue.is_empty():
		_character_budget = 0.0


# ---------------------------------------------------------------------------
# Command line
# ---------------------------------------------------------------------------

func _show_prompt() -> void:
	if _column != 0:
		_newline()
	_prompt_shown = true
	_draw_input()


func _erase_prompt() -> void:
	text_buffer.clear_rows(_row, _row + _input_rows - 1)
	_input_rows = 1
	_column = 0
	_prompt_shown = false


## Draw the prompt and input, wrapping at the screen width and scrolling when it reaches the bottom.
func _draw_input() -> void:
	var text := prompt_text + _input
	var rows := text.length() / TextBuffer.COLUMNS + 1
	while _row + rows - 1 > REGION_LAST:
		text_buffer.scroll_up(REGION_FIRST, REGION_LAST)
		_row -= 1
	text_buffer.clear_rows(_row, mini(REGION_LAST, _row + maxi(rows, _input_rows) - 1))
	for index in range(text.length()):
		text_buffer.put(index % TextBuffer.COLUMNS, _row + index / TextBuffer.COLUMNS, TextBuffer.to_code(text[index]), TextBuffer.ATTRIBUTE_NORMAL)
	_input_rows = rows
	var position := prompt_text.length() + _caret
	text_buffer.cursor_column = position % TextBuffer.COLUMNS
	text_buffer.cursor_row = _row + position / TextBuffer.COLUMNS


func handle_key(event: InputEventKey) -> void:
	if not event.pressed:
		return
	if event.ctrl_pressed and event.keycode == KEY_C:
		_input = ""
		_caret = 0
		print_line("^C")
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			_submit()
		KEY_BACKSPACE:
			if _caret > 0:
				_input = _input.erase(_caret - 1, 1)
				_caret -= 1
		KEY_DELETE:
			if _caret < _input.length():
				_input = _input.erase(_caret, 1)
		KEY_LEFT:
			_caret = maxi(0, _caret - 1)
		KEY_RIGHT:
			_caret = mini(_input.length(), _caret + 1)
		KEY_HOME:
			_caret = 0
		KEY_END:
			_caret = _input.length()
		KEY_UP:
			_recall(1)
		KEY_DOWN:
			_recall(-1)
		_:
			var unicode := event.unicode
			if unicode >= 32 and unicode < 127 and _input.length() < INPUT_LIMIT:
				_input = _input.insert(_caret, char(unicode))
				_caret += 1
	if _prompt_shown:
		_draw_input()


func _recall(direction: int) -> void:
	if _history.is_empty():
		return
	_history_index = clampi(_history_index + direction, -1, _history.size() - 1)
	if _history_index < 0:
		_input = ""
	else:
		_input = _history[_history.size() - 1 - _history_index]
	_caret = _input.length()


func _submit() -> void:
	var text := _input.strip_edges()
	if _prompt_shown:
		_draw_input()
		_row += _input_rows - 1
		_input_rows = 1
		_newline()
		_prompt_shown = false
	_input = ""
	_caret = 0
	_history_index = -1
	if text.is_empty():
		return
	if _history.is_empty() or _history[_history.size() - 1] != text:
		_history.append(text)
		if _history.size() > HISTORY_LIMIT:
			_history.pop_front()
	command_entered.emit(text)


## Execute text as though typed (used by tests).
func submit_text(text: String) -> void:
	_input = text
	_caret = text.length()
	_submit()


# ---------------------------------------------------------------------------
# Status line and operator information area
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	elapsed_seconds += delta
	_flush_queue(delta)
	if _queue.is_empty() and not _prompt_shown and input_enabled:
		_show_prompt()
	if not _prompt_shown:
		text_buffer.cursor_column = mini(_column, TextBuffer.COLUMNS - 1)
		text_buffer.cursor_row = _row
	_draw_status_line()
	if not _information_drawn:
		_information_drawn = true
		text_buffer.write_row(INFORMATION_ROW, " READY", TextBuffer.ATTRIBUTE_NORMAL)


func _draw_status_line() -> void:
	var clock := format_time(elapsed_seconds)
	var line := " " + designation
	line = line.rpad(TextBuffer.COLUMNS - clock.length() - 1) + clock + " "
	# Drawn only when it changes: once a second, not every frame.
	if line == _status_drawn:
		return
	_status_drawn = line
	text_buffer.write_row(STATUS_ROW, line, TextBuffer.ATTRIBUTE_INVERSE)


static func format_time(seconds: float) -> String:
	var whole := int(seconds)
	return "%02d:%02d:%02d" % [whole / 3600, (whole / 60) % 60, whole % 60]
