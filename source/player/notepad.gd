class_name Notepad
extends CanvasLayer
## The operator's notepad (design specification section 2.2.5): a ruled paper pad, raised with Tab
## into the lower right of the view and lowered with Tab or Escape. While it is up it has the
## keyboard and the pointer: the player stands still and types on it, line by line, one line to a
## rule. Page Up and Page Down turn the pages. Every page is kept with the session.

const PAGES := 50
const LINES := 20
const COLUMNS := 40
## The pad's height as a share of the view's, its proportions, and its place from the lower-right corner.
const HEIGHT_SHARE := 0.6
const ASPECT := 0.75
const MARGIN := 24.0
## Rules above the first line, for the page number.
const HEAD_RULES := 2

## The player (untyped, so the notepad does not depend on the player and all it uses).
var player
var is_up := false
var page := 0
var pages: Array[String] = []
var _pad := Control.new()
var _text := TextEdit.new()
var _font := SystemFont.new()
var _rule := 20


func _ready() -> void:
	layer = 2
	pages.resize(PAGES)
	pages.fill("")
	_font.font_names = PackedStringArray(["Courier New", "Courier", "monospace"])
	_pad.visible = false
	_pad.draw.connect(_draw_pad)
	add_child(_pad)
	_text.add_theme_font_override("font", _font)
	_text.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_text.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_text.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	_text.add_theme_color_override("caret_color", Color(0.12, 0.12, 0.16))
	_text.add_theme_color_override("selection_color", Color(0.55, 0.68, 0.82, 0.5))
	_text.text_changed.connect(_keep_to_page)
	_pad.add_child(_text)
	get_viewport().size_changed.connect(_place)
	_place()


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if not is_up:
		if event.physical_keycode == KEY_TAB and player != null and not player.held_except(["ledger"]):
			set_up(true)
			get_viewport().set_input_as_handled()
		return
	match event.physical_keycode:
		KEY_TAB, KEY_ESCAPE:
			set_up(false)
		KEY_PAGEUP:
			turn(-1)
		KEY_PAGEDOWN:
			turn(1)
		_:
			return
	get_viewport().set_input_as_handled()


func set_up(up: bool) -> void:
	is_up = up
	_pad.visible = up
	if player != null:
		player.hold("notepad", up)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if up else Input.MOUSE_MODE_CAPTURED
	if up:
		_text.grab_focus()
	else:
		_text.release_focus()


func turn(by: int) -> void:
	pages[page] = _text.text
	page = clampi(page + by, 0, PAGES - 1)
	_text.text = pages[page]
	var last := _text.get_line_count() - 1
	_text.set_caret_line(last)
	_text.set_caret_column(_text.get_line(last).length())
	_pad.queue_redraw()


## Typed at the caret, as from the keyboard.
func type(text: String) -> void:
	_text.insert_text_at_caret(text)
	_keep_to_page()


## As on paper: no more lines than rules, none longer than the page is wide.
func _keep_to_page() -> void:
	var kept := _text.text.split("\n").slice(0, LINES)
	for i in kept.size():
		kept[i] = kept[i].left(COLUMNS)
	var text := "\n".join(kept)
	if text != _text.text:
		var line := mini(_text.get_caret_line(), LINES - 1)
		var column := _text.get_caret_column()
		_text.text = text
		_text.set_caret_line(line)
		_text.set_caret_column(mini(column, _text.get_line(line).length()))
	pages[page] = _text.text


## Sized to the view: a share of its height, a page's proportions, in the lower right. The type is
## sized so that one line fills one rule.
func _place() -> void:
	var view := get_viewport().get_visible_rect().size
	# At least 12 px a rule, as a window with no size yet (or headless) would give none.
	_rule = maxi(floori(view.y * HEIGHT_SHARE / (LINES + HEAD_RULES + 1)), 12)
	var height := float(_rule * (LINES + HEAD_RULES + 1))
	var size := Vector2(height * ASPECT, height)
	_pad.position = view - size - Vector2.ONE * MARGIN
	_pad.size = size
	var font_size := int(_rule * 0.62)
	_text.add_theme_font_size_override("font_size", font_size)
	_text.add_theme_constant_override("line_spacing", _rule - int(_font.get_height(font_size)))
	_text.position = Vector2(size.x * 0.12 + 6.0, _rule * HEAD_RULES)
	_text.size = Vector2(size.x * 0.88 - 12.0, _rule * LINES + 4)
	_pad.queue_redraw()


## Ruled paper: a pale page, blue rules under every line, a red margin, the page number.
func _draw_pad() -> void:
	var size := _pad.size
	_pad.draw_rect(Rect2(Vector2(4, 4), size), Color(0, 0, 0, 0.35))
	_pad.draw_rect(Rect2(Vector2.ZERO, size), Color(0.93, 0.92, 0.86))
	for i in range(HEAD_RULES + 1, HEAD_RULES + LINES + 1):
		_pad.draw_line(Vector2(0, _rule * i), Vector2(size.x, _rule * i), Color(0.55, 0.68, 0.82, 0.6), 1.0)
	_pad.draw_line(Vector2(size.x * 0.12, 0), Vector2(size.x * 0.12, size.y), Color(0.82, 0.35, 0.35, 0.6), 1.0)
	_pad.draw_string(_font, Vector2(size.x * 0.12 + 8, _rule * 1.4), "PAGE %d OF %d" % [page + 1, PAGES], HORIZONTAL_ALIGNMENT_LEFT, -1, int(_rule * 0.5), Color(0.3, 0.3, 0.35))


## The pages written on, and the page open.
func to_save() -> Dictionary:
	pages[page] = _text.text
	var written := {}
	for i in PAGES:
		if pages[i] != "":
			written[i] = pages[i]
	return {"page": page, "pages": written}


func from_save(data: Dictionary) -> void:
	var written: Dictionary = data.get("pages", {})
	for i: int in written:
		if i >= 0 and i < PAGES and written[i] is String:
			pages[i] = written[i]
	page = clampi(data.get("page", 0), 0, PAGES - 1)
	_text.text = pages[page]
	_pad.queue_redraw()
