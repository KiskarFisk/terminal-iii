class_name AreaMap
extends RefCounted
## Draws an AreaLayout as a plan image, north (negative Z) at the top.

const SOLID := Color(0.1, 0.1, 0.11)
const CORRIDOR := Color(0.78, 0.77, 0.72)
const ROOM := Color(0.62, 0.68, 0.74)
const FIXTURE := Color(0.95, 0.9, 0.55)
const DOORWAY := Color(0.2, 0.85, 0.3)
const LOCKED_DOOR := Color(0.9, 0.2, 0.15)
const TERMINAL := Color(0.1, 0.6, 0.25)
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
	for room in layout.rooms:
		var from := AreaLayout.node_origin_cell(room.position)
		var to := AreaLayout.node_origin_cell(room.end - Vector2i(1, 1)) + Vector2i(2, 2)
		image.fill_rect(Rect2i(from * p, (to - from) * p), ROOM)

	for z in layout.node_count.y:
		for x in layout.node_count.x:
			if layout.is_node_open(Vector2i(x, z)):
				_mark(image, Vector2(AreaLayout.node_origin_cell(Vector2i(x, z)) + Vector2i(1, 1)), p, p / 4, FIXTURE)

	for exit in layout.exits:
		var origin := AreaLayout.node_origin_cell(exit["node"])
		var side: Vector2i = exit["side"]
		var wall_cell := origin + (side * 2 if side.x > 0 or side.y > 0 else side)
		var span := Vector2i(1, 0) if side.y != 0 else Vector2i(0, 1)
		var colour := LOCKED_DOOR if exit["kind"] == AreaLayout.ExitKind.LOCKED_DOOR else DOORWAY
		image.fill_rect(Rect2i(wall_cell * p, (Vector2i.ONE + span) * p), colour)
		if exit["kind"] == AreaLayout.ExitKind.DOORWAY:
			# The breaker box is on the same wall, beside the doorway.
			var outward := Vector2(side)
			var right := Vector2(-outward.y, outward.x)
			_mark(image, Vector2(origin + Vector2i(1, 1)) + outward * 0.9 + right * (0.85 / layout.cell_size), p, p / 2, BREAKER)

	var centre := AreaLayout.node_origin_cell(layout.central_node()) + Vector2i(1, 1)
	_mark(image, Vector2(centre), p, p, TERMINAL)
	_mark(image, Vector2(centre) + Vector2(0.0, 2.2 / layout.cell_size), p, p / 2, PLAYER_START)
	return image


## A square of the given size centred on a point in cell coordinates (a whole number is the
## top-left corner of that cell).
static func _mark(image: Image, point: Vector2, pixels_per_cell: int, mark_size: int, colour: Color) -> void:
	var centre := Vector2i((point * pixels_per_cell).round())
	image.fill_rect(Rect2i(centre - Vector2i.ONE * (mark_size / 2), Vector2i.ONE * mark_size), colour)
