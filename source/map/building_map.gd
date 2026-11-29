class_name BuildingMap
extends RefCounted
## Draws one level of a BuildingPlan as a plan image, north (negative Z) at the top:
## each area's footprint in its kind's colour, the upper storey of a two-storey area
## hatched, and the doorways.

const BACKGROUND := Color(0.07, 0.07, 0.08)
const OUTLINE := Color(0.02, 0.02, 0.02)
const DOORWAY := Color(1.0, 1.0, 1.0)
const KIND_COLOURS := {
	"control_room": Color(0.15, 0.65, 0.3),
	"plant_room": Color(0.2, 0.55, 0.6),
	"stair_core": Color(0.9, 0.85, 0.35),
	"office_corridors": Color(0.62, 0.55, 0.45),
	"staff_facilities": Color(0.7, 0.45, 0.5),
	"maintenance_workshop": Color(0.55, 0.45, 0.3),
	"index_room": Color(0.45, 0.5, 0.7),
	"transmission_room": Color(0.6, 0.4, 0.7),
	"media_handling": Color(0.5, 0.65, 0.7),
	"battery_room": Color(0.7, 0.6, 0.25),
	"climate_plant": Color(0.35, 0.55, 0.45),
	"fire_suppression": Color(0.75, 0.3, 0.25),
	"cable_vault": Color(0.4, 0.4, 0.45),
	"media_vault": Color(0.45, 0.35, 0.55),
	"service_tunnel": Color(0.55, 0.52, 0.48),
	"storage_set": Color(0.3, 0.42, 0.62),
}


static func render(plan: BuildingPlan, level: int, pixels_per_cell := 4) -> Image:
	var p := pixels_per_cell
	var bounds := plan.bounds().grow(2)
	var image := Image.create_empty(bounds.size.x * p, bounds.size.y * p, false, Image.FORMAT_RGB8)
	image.fill(BACKGROUND)
	for area in plan.areas_on(level):
		if plan.is_tunnel(area):
			# Walls dark, the corridor itself in the tunnel colour.
			for cell: Vector2i in area["cells"]:
				image.fill_rect(Rect2i((cell - bounds.position) * p, Vector2i.ONE * p), OUTLINE)
			for cell: Vector2i in area["path"]:
				image.fill_rect(Rect2i((cell - bounds.position) * p, Vector2i.ONE * p), KIND_COLOURS["service_tunnel"])
			continue
		var rect := Rect2i((area["footprint"].position - bounds.position) * p, area["footprint"].size * p)
		var colour: Color = KIND_COLOURS.get(area["kind"], Color.GRAY)
		image.fill_rect(rect, OUTLINE)
		image.fill_rect(rect.grow(-1), colour)
		if not plan.accepts_doorway(area, level):
			# Upper storey of a two-storey area: no floor here, hatched.
			for x in range(rect.position.x, rect.end.x):
				for y in range(rect.position.y, rect.end.y):
					if (x + y) % 8 < 3:
						image.set_pixel(x, y, colour.darkened(0.6))
	for doorway in plan.doorways:
		if doorway["level"] != level:
			continue
		var cell: Vector2i = doorway["cell"] - bounds.position
		var side: Vector2i = doorway["side"]
		var span := Vector2i(1, 0) if side.y != 0 else Vector2i(0, 1)
		var from := cell * p + Vector2i(p, p) / 2 - span * p
		image.fill_rect(Rect2i(from + side * (p / 2) - Vector2i.ONE, span * p * 2 + Vector2i.ONE * 2 + side.abs() * p), DOORWAY)
	return image


## Centre of an area's footprint, in image pixels.
static func area_centre(plan: BuildingPlan, area: Dictionary, pixels_per_cell := 4) -> Vector2:
	var bounds := plan.bounds().grow(2)
	return (Vector2(area["footprint"].position - bounds.position) + Vector2(area["footprint"].size) * 0.5) * pixels_per_cell
