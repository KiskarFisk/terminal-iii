class_name TextBuffer
extends RefCounted
## Video text memory: 64 columns x 32 rows of (character code, attribute) pairs.
## Character codes are code page 437. Attributes follow the IBM monochrome adapter:
## intense, inverse, underline and blink, combined as bit flags.

const COLUMNS := 64
const ROWS := 32

const ATTRIBUTE_NORMAL := 0
const ATTRIBUTE_INTENSE := 1
const ATTRIBUTE_INVERSE := 2
const ATTRIBUTE_UNDERLINE := 4
const ATTRIBUTE_BLINK := 8

## Unicode code points of code page 437 positions 128-255.
const CP437_HIGH := [
	0x00C7, 0x00FC, 0x00E9, 0x00E2, 0x00E4, 0x00E0, 0x00E5, 0x00E7, 0x00EA, 0x00EB, 0x00E8, 0x00EF, 0x00EE, 0x00EC, 0x00C4, 0x00C5,
	0x00C9, 0x00E6, 0x00C6, 0x00F4, 0x00F6, 0x00F2, 0x00FB, 0x00F9, 0x00FF, 0x00D6, 0x00DC, 0x00A2, 0x00A3, 0x00A5, 0x20A7, 0x0192,
	0x00E1, 0x00ED, 0x00F3, 0x00FA, 0x00F1, 0x00D1, 0x00AA, 0x00BA, 0x00BF, 0x2310, 0x00AC, 0x00BD, 0x00BC, 0x00A1, 0x00AB, 0x00BB,
	0x2591, 0x2592, 0x2593, 0x2502, 0x2524, 0x2561, 0x2562, 0x2556, 0x2555, 0x2563, 0x2551, 0x2557, 0x255D, 0x255C, 0x255B, 0x2510,
	0x2514, 0x2534, 0x252C, 0x251C, 0x2500, 0x253C, 0x255E, 0x255F, 0x255A, 0x2554, 0x2569, 0x2566, 0x2560, 0x2550, 0x256C, 0x2567,
	0x2568, 0x2564, 0x2565, 0x2559, 0x2558, 0x2552, 0x2553, 0x256B, 0x256A, 0x2518, 0x250C, 0x2588, 0x2584, 0x258C, 0x2590, 0x2580,
	0x03B1, 0x00DF, 0x0393, 0x03C0, 0x03A3, 0x03C3, 0x00B5, 0x03C4, 0x03A6, 0x0398, 0x03A9, 0x03B4, 0x221E, 0x03C6, 0x03B5, 0x2229,
	0x2261, 0x00B1, 0x2265, 0x2264, 0x2320, 0x2321, 0x00F7, 0x2248, 0x00B0, 0x2219, 0x00B7, 0x221A, 0x207F, 0x00B2, 0x25A0, 0x00A0,
]

static var _unicode_to_cp437: Dictionary = {}

var codes := PackedByteArray()
var attributes := PackedByteArray()
var cursor_column: int = 0
var cursor_row: int = 0
var cursor_visible: bool = true
var dirty: bool = true


func _init() -> void:
	codes.resize(COLUMNS * ROWS)
	attributes.resize(COLUMNS * ROWS)
	clear_all()


static func to_code(character: String) -> int:
	if _unicode_to_cp437.is_empty():
		for index in range(CP437_HIGH.size()):
			_unicode_to_cp437[CP437_HIGH[index]] = 128 + index
	var point := character.unicode_at(0)
	if point >= 32 and point < 127:
		return point
	return int(_unicode_to_cp437.get(point, 63))


func clear_all() -> void:
	codes.fill(32)
	attributes.fill(ATTRIBUTE_NORMAL)
	dirty = true


func clear_rows(first: int, last: int) -> void:
	for row in range(first, last + 1):
		for column in range(COLUMNS):
			codes[row * COLUMNS + column] = 32
			attributes[row * COLUMNS + column] = ATTRIBUTE_NORMAL
	dirty = true


func put(column: int, row: int, code: int, attribute: int) -> void:
	if column < 0 or column >= COLUMNS or row < 0 or row >= ROWS:
		return
	var index := row * COLUMNS + column
	# Unchanged cells leave the buffer clean, so a screen not changing is not uploaded again.
	if codes[index] == code and attributes[index] == attribute:
		return
	codes[index] = code
	attributes[index] = attribute
	dirty = true


func get_code(column: int, row: int) -> int:
	return codes[row * COLUMNS + column]


## Write text at a position without wrapping; returns the column after the text.
func write_text(column: int, row: int, text: String, attribute: int = ATTRIBUTE_NORMAL) -> int:
	for character in text:
		if column >= COLUMNS:
			break
		put(column, row, to_code(character), attribute)
		column += 1
	return column


## Fill a whole row with text padded by spaces.
func write_row(row: int, text: String, attribute: int = ATTRIBUTE_NORMAL) -> void:
	var padded := text.rpad(COLUMNS).left(COLUMNS)
	write_text(0, row, padded, attribute)


## Scroll rows first..last up by one line; the last row is cleared.
func scroll_up(first: int, last: int) -> void:
	for row in range(first, last):
		for column in range(COLUMNS):
			codes[row * COLUMNS + column] = codes[(row + 1) * COLUMNS + column]
			attributes[row * COLUMNS + column] = attributes[(row + 1) * COLUMNS + column]
	clear_rows(last, last)


## Text of one row, for tests and diagnostics.
func row_text(row: int) -> String:
	var text := ""
	for column in range(COLUMNS):
		var code := codes[row * COLUMNS + column]
		text += char(code) if code >= 32 and code < 127 else "?"
	return text
