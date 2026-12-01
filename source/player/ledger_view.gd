class_name LedgerView
extends CanvasLayer
## A volume of the index ledgers, open at its shelf (docs/area_design.md section 11.2): one printed
## page shown large at the left of the view, read without power. While it is open it holds the
## keyboard and the player stands at the shelf. Page Up and Page Down (or the scroll wheel) turn the
## pages, Escape puts the volume back; Tab raises the notepad beside it, which then has the keys
## (the wheel still turns the ledger). The first page of each volume is its contents.

## The player (untyped, so the view does not depend on the player and all it uses).
var player
var archive: Archive
var is_up := false
var volume := 0
var page := 0
var _pages: Array = []
var _sheet := Control.new()
var _font := SystemFont.new()
var _row := 20


func _ready() -> void:
	layer = 2
	_font.font_names = PackedStringArray(["Courier New", "Courier", "monospace"])
	_sheet.visible = false
	_sheet.draw.connect(_draw_page)
	add_child(_sheet)
	get_viewport().size_changed.connect(_place)
	_place()


## Opens a volume (from 0) at its contents, once the ledgers are printed.
func open(number: int) -> void:
	if archive == null or not archive.ledger_ready():
		return
	volume = number
	_pages = pages_of(archive.ledger_volume(number), number)
	page = 0
	is_up = true
	_sheet.visible = true
	if player != null:
		player.hold("ledger", true)
	_sheet.queue_redraw()


func close() -> void:
	is_up = false
	_sheet.visible = false
	if player != null:
		player.hold("ledger", false)


func turn(by: int) -> void:
	page = clampi(page + by, 0, _pages.size() - 1)
	_sheet.queue_redraw()


## A volume's pages as lines of print: the contents (the first series on each page), then the
## entries, Archive.LEDGER_LINES to a page.
static func pages_of(lines: Array, number: int) -> Array:
	var entries := []
	for i in range(0, lines.size(), Archive.LEDGER_LINES):
		var printed := []
		for entry: Array in lines.slice(i, i + Archive.LEDGER_LINES):
			printed.append("%-44s %-6s %5d %s" % [str(entry[0]).left(44), entry[1], entry[2], "FILE" if entry[2] == 1 else "FILES"])
		entries.append(printed)
	var contents := ["CONTENTS", ""]
	for i in entries.size():
		contents.append("PAGE %2d   %s" % [i + 2, str(lines[i * Archive.LEDGER_LINES][0])])
	return [contents] + entries


func _input(event: InputEvent) -> void:
	if not is_up:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				close()
			KEY_PAGEUP:
				turn(-1)
			KEY_PAGEDOWN:
				turn(1)
			_:
				return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		turn(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
		get_viewport().set_input_as_handled()


## Most of the view's height, at the left, the type sized so that a page's lines fill it.
func _place() -> void:
	var view := get_viewport().get_visible_rect().size
	_row = maxi(floori(view.y * 0.9 / (Archive.LEDGER_LINES + 6)), 10)
	var size := Vector2(_row * 34, _row * (Archive.LEDGER_LINES + 6))
	_sheet.position = Vector2(24.0, (view.y - size.y) * 0.5)
	_sheet.size = size
	_sheet.queue_redraw()


## A printed page: the heading, the volume and page, and the lines.
func _draw_page() -> void:
	var size := _sheet.size
	_sheet.draw_rect(Rect2(Vector2(4, 4), size), Color(0, 0, 0, 0.35))
	_sheet.draw_rect(Rect2(Vector2.ZERO, size), Color(0.9, 0.88, 0.8))
	if _pages.is_empty():
		return
	var ink := Color(0.14, 0.14, 0.16)
	var font_size := int(_row * 0.78)
	var left := _row * 1.2
	var heading := "INDEX LEDGER   VOLUME %d OF %d   CURRENT EDITION" % [volume + 1, Archive.LEDGER_VOLUMES]
	_sheet.draw_string(_font, Vector2(left, _row * 1.6), heading, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
	_sheet.draw_string(_font, Vector2(left, _row * 2.6), "PAGE %d OF %d" % [page + 1, _pages.size()], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
	_sheet.draw_line(Vector2(left, _row * 3.2), Vector2(size.x - left, _row * 3.2), ink, 1.0)
	var lines: Array = _pages[page]
	for i in lines.size():
		_sheet.draw_string(_font, Vector2(left, _row * (4.6 + i)), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
