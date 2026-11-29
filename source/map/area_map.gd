class_name AreaMap
extends RefCounted
## Draws an AreaLayout as a plan image, north (negative Z) at the top. Works from the
## layout's description alone, so every carving method is drawn the same way.

const SOLID := Color(0.1, 0.1, 0.11)
const CORRIDOR := Color(0.78, 0.77, 0.72)
const ROOM := Color(0.62, 0.68, 0.74)
const FIXTURE := Color(0.95, 0.9, 0.55)
const DOORWAY := Color(0.2, 0.85, 0.3)
const LOCKED_DOOR := Color(0.9, 0.2, 0.15)
const TERMINAL := Color(0.1, 0.6, 0.25)
const PROP := Color(0.35, 0.36, 0.38)
const BREAKER := Color(0.95, 0.55, 0.1)
const PLAYER_START := Color(0.25, 0.45, 0.95)


static func render(layout: AreaLayout, pixels_per_cell := 16) -> Image:
	var p := pixels_per_cell
	var image := Image.create_empty(layout.size.x * p, layout.size.y * p, false, Image.FORMAT_RGB8)
	image.fill(SOLID)
	for z in layout.size.y:
		for x in layout.size.x:
			if layout.is_open(Vector2i(x, z)):
				image.fill_rect(Rect2i(x * p, z * p, p, p), CORRIDOR)
	for room in layout.room_cells:
		image.fill_rect(Rect2i(room.position * p, room.size * p), ROOM)

	var cell := func(position: Vector3) -> Vector2: return Vector2(position.x, position.z) / layout.cell_size
	for fixture in layout.fixtures:
		_mark(image, cell.call(fixture["position"]), p, p / 4, FIXTURE)
	for prop in layout.props:
		if prop["kind"] != "clock":
			_mark(image, cell.call(prop["position"]), p, p / 2, PROP)

	for exit in layout.exits:
		var side := Vector2(exit["side"])
		var colour := LOCKED_DOOR if exit["kind"] == AreaLayout.ExitKind.LOCKED_DOOR else DOORWAY
		var centre: Vector2 = cell.call(exit["position"]) + side * 0.5
		_mark(image, centre, p, p, colour)
		if exit["kind"] == AreaLayout.ExitKind.DOORWAY:
			# The breaker box is on the same wall, beside the doorway.
			var right := Vector2(-side.y, side.x)
			_mark(image, cell.call(exit["position"]) - side * 0.15 + right * (0.85 / layout.cell_size), p, p / 2, BREAKER)

	_mark(image, cell.call(layout.terminal_position), p, p, TERMINAL)
	_mark(image, cell.call(layout.player_position), p, p / 2, PLAYER_START)
	return image


## A square of the given size centred on a point in cell coordinates (a whole number is the
## top-left corner of that cell).
static func _mark(image: Image, point: Vector2, pixels_per_cell: int, mark_size: int, colour: Color) -> void:
	var centre := Vector2i((point * pixels_per_cell).round())
	image.fill_rect(Rect2i(centre - Vector2i.ONE * (mark_size / 2), Vector2i.ONE * mark_size), colour)
