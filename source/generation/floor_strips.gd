class_name FloorStrips
extends RefCounted
## Floor strips (design specification section 3.4): painted lines on the floor, followed to a
## destination. So far one kind: a yellow strip from each plant room to the battery rooms it serves.
## It leaves the plant room at the power terminal as one line and splits at junctions towards each
## battery room, running up the stairs between levels and never through a service tunnel.
##
## The route is found twice: through the areas (breadth-first over the doorways, and up and down
## the cores), then through each area's floor (breadth-first over its open cells, round the
## furniture), so it is always correct. The result is plain data: for each area and level, the
## strip's segments in the area's own metres, painted by the building.

const YELLOW := Color(0.85, 0.68, 0.08)
## Height above the floor, and above each stair tread, so the paint does not flicker.
const LIFT := 0.004
## Furniture the strip goes round, by prop kind: its footprint (width, depth) in metres.
const PROP_FOOTPRINTS := {"generator": Vector2(2.9, 5.9), "terminal": Vector2(1.2, 0.7), "switchgear_cabinet": Vector2(0.8, 0.6),
	"air_handling_unit": Vector2(2.6, 12.4), "chiller": Vector2(2.4, 4.2), "selector_valve": Vector2(0.4, 0.4), "zone_panel": Vector2(0.8, 0.4)}


## Area id and level, as "id:level" -> [[from, to], ...] segments (Vector3, area metres) of the
## yellow strip.
static func compute(plan: BuildingPlan) -> Dictionary:
	var ports := {}
	for plant in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "plant_room"):
		_route(plan, plant, ports)
	var segments := {}
	for node: String in ports:
		var id := int(node.get_slice(":", 0))
		var level := int(node.get_slice(":", 1))
		segments[node] = _within(plan, plan.areas[id], level, ports[node])
	return segments


## Adds to `ports` ("id:level" -> the ports of each area on a route) the routes from one plant room
## to each battery room it serves.
static func _route(plan: BuildingPlan, plant: Dictionary, ports: Dictionary) -> void:
	var start := _key(plant["id"], plant["level"])
	# Breadth-first through the areas: over the doorways (never into a tunnel) and up and down cores.
	var parents := {start: []}
	var queue: Array[String] = [start]
	while not queue.is_empty():
		var here: String = queue.pop_front()
		var id := int(here.get_slice(":", 0))
		var level := int(here.get_slice(":", 1))
		var steps: Array = []
		for index in plan.doorways.size():
			var doorway: Dictionary = plan.doorways[index]
			if doorway["level"] != level or (doorway["a"] != id and doorway["b"] != id):
				continue
			var other: int = doorway["b"] if doorway["a"] == id else doorway["a"]
			if not plan.is_tunnel(plan.areas[other]):
				steps.append([_key(other, level), {"doorway": index}])
		var area: Dictionary = plan.areas[id]
		if area["kind"] == "stair_core":
			for next_level in [level - 1, level + 1]:
				if next_level >= area["level"] and next_level < area["level"] + area["levels"]:
					steps.append([_key(id, next_level), {"stair": mini(level, next_level)}])
		for step: Array in steps:
			if not parents.has(step[0]):
				parents[step[0]] = [here, step[1]]
				queue.append(step[0])

	# The ports of each area on the route: where the strip enters and leaves it.
	ports.get_or_add(start, []).append({"start": true})
	for room in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "battery_room" and plan.plant_of_room.get(a["id"]) == plant["id"]):
		var node := _key(room["id"], room["level"])
		if not parents.has(node):
			continue
		ports.get_or_add(node, []).append({"end": true})
		while parents[node].size() > 0:
			var previous: String = parents[node][0]
			var link: Dictionary = parents[node][1]
			for side: String in [node, previous]:
				if not ports.get_or_add(side, []).has(link):
					ports[side].append(link)
			node = previous


static func _key(id: int, level: int) -> String:
	return "%d:%d" % [id, level]


## The strip inside one area on one level: from its first port, the shortest way over the floor to
## each other port, and up the flights where it climbs to the level above.
static func _within(plan: BuildingPlan, area: Dictionary, level: int, area_ports: Array) -> Array:
	var layout := AreaLayout.for_area(plan, area, level)
	var s := layout.cell_size
	var blocked := _blocked(plan, area, layout)
	var exits := plan.exits_for(area, level)
	var cells: Array[Vector2i] = []
	var tails := []
	var segments := []
	for port: Dictionary in area_ports:
		if port.has("doorway"):
			for exit in exits:
				if exit["doorway"] == port["doorway"]:
					var door: Vector2i = exit["cell"]
					cells.append(door)
					var centre := (Vector2(door) + Vector2(0.5, 0.5)) * s
					var edge := centre + Vector2(exit["side"]) * s * 0.5
					tails.append([Vector3(centre.x, LIFT, centre.y), Vector3(edge.x, LIFT, edge.y)])
		elif port.has("stair"):
			if port["stair"] == level:
				# Climbing from here: to the foot of the first flight, then up both flights.
				var first: Dictionary = layout.flights[0]
				var foot: Vector3 = first["start"] - first["direction"] * 0.6
				cells.append(Vector2i(floori(foot.x / s), floori(foot.z / s)))
				segments.append_array(_flights(layout.flights, foot, s))
			else:
				# Arriving from the level below, at the head of its second flight.
				var below := AreaLayout.for_area(plan, area, level - 1)
				var second: Dictionary = below.flights[1]
				var head: Vector3 = second["start"] + second["direction"] * second["run"]
				var off: Vector3 = head + second["direction"] * 0.6
				cells.append(Vector2i(floori(off.x / s), floori(off.z / s)))
				var off_centre := (Vector2(cells.back()) + Vector2(0.5, 0.5)) * s
				tails.append([Vector3(head.x, LIFT, head.z), Vector3(off_centre.x, LIFT, off_centre.y)])
		elif port.has("start"):
			var at: Vector3 = Vector3(layout.size.x, 0.0, layout.size.y) * s * 0.5
			for prop in layout.props:
				if prop.get("designation") == "POWER TERMINAL":
					at = prop["position"] + Vector3(sin(prop["yaw"]), 0.0, cos(prop["yaw"])) * 0.9
			cells.append(_nearest_free(layout, blocked, Vector2i(floori(at.x / s), floori(at.z / s))))
		elif port.has("end"):
			cells.append(_nearest_free(layout, blocked, layout.size / 2))
	if cells.is_empty():
		return segments
	# A tree of shortest paths from the first port reaches every other.
	var parents := _paths(layout, blocked, cells[0])
	if cells.any(func(c: Vector2i) -> bool: return not parents.has(c)):
		parents = _paths(layout, {}, cells[0])
	var drawn := {}
	for target in cells:
		var cell := target
		while parents.has(cell) and parents[cell] != cell:
			var previous: Vector2i = parents[cell]
			var key := [cell, previous] if cell < previous else [previous, cell]
			if not drawn.has(key):
				drawn[key] = true
				var a := (Vector2(cell) + Vector2(0.5, 0.5)) * s
				var b := (Vector2(previous) + Vector2(0.5, 0.5)) * s
				segments.append([Vector3(a.x, LIFT, a.y), Vector3(b.x, LIFT, b.y)])
			cell = previous
	segments.append_array(tails)
	return segments


## Up a dog-leg: up the face and across the tread of every step of both flights, and round the
## end of the middle wall on the half landing. Step segments carry a third element, the strip's
## up (its face normal), and are painted to their exact length, so none hangs off a nosing.
static func _flights(flights: Array, foot: Vector3, s: float) -> Array:
	var segments := []
	var foot_centre := (Vector2(floori(foot.x / s), floori(foot.z / s)) + Vector2(0.5, 0.5)) * s
	segments.append([Vector3(foot_centre.x, LIFT, foot_centre.y), Vector3(flights[0]["start"].x, LIFT, flights[0]["start"].z)])
	# Half the paint's thickness: the face and tread lines overlap by it at each nosing.
	var cover := LIFT + 0.003
	for flight: Dictionary in flights:
		var direction: Vector3 = flight["direction"]
		var going: float = flight["run"] / flight["risers"]
		var riser: float = flight["rise"] / flight["risers"]
		for i in flight["risers"]:
			var bottom: float = flight["base"] + riser * i
			var top: float = bottom + riser
			var nosing: Vector3 = flight["start"] + direction * going * i
			var face := nosing - direction * LIFT
			segments.append([Vector3(face.x, bottom, face.z), Vector3(face.x, top + cover, face.z), -direction])
			var front := nosing - direction * cover
			var back := nosing + direction * going
			segments.append([Vector3(front.x, top + LIFT, front.z), Vector3(back.x, top + LIFT, back.z), Vector3.UP])
	# On the half landing: out from the head of the first flight, across, and back to the foot of
	# the second, round the end of the wall between the lanes.
	if flights.size() > 1:
		var landing: float = flights[1]["base"] + LIFT
		var out: Vector3 = flights[0]["direction"] * AreaLayout.STAIR_LANDING * 0.5
		var head: Vector3 = flights[0]["start"] + flights[0]["direction"] * flights[0]["run"]
		var foot_b: Vector3 = flights[1]["start"]
		var corners: Array[Vector3] = [head, head + out, foot_b + out, foot_b]
		for i in 3:
			segments.append([Vector3(corners[i].x, landing, corners[i].z), Vector3(corners[i + 1].x, landing, corners[i + 1].z)])
	return segments


## Cells the strip may not cross: under furniture, holes in the floor, and a core's stair well and
## lift shafts; and, as [cell, next cell] pairs, steps across a thin partition between two cells.
static func _blocked(plan: BuildingPlan, area: Dictionary, layout: AreaLayout) -> Dictionary:
	var s := layout.cell_size
	var blocked := layout.open_below.duplicate()
	if area["kind"] == "stair_core":
		var placements := AreaLayout.core_placements(plan, area)
		for cell in placements["stair"]["cells"]:
			blocked[cell] = true
		for lift: Dictionary in placements["lifts"]:
			for cell in AreaLayout._rect_cells(lift["cells"]):
				blocked[cell] = true
	var boxes := []
	for solid in layout.solids:
		# Not those overhead, such as a lintel.
		if solid["centre"].y - solid["size"].y * 0.5 < 2.0:
			boxes.append([solid["centre"], Vector2(solid["size"].x, solid["size"].z), solid["yaw"]])
	for prop in layout.props:
		if PROP_FOOTPRINTS.has(prop["kind"]):
			boxes.append([prop["position"], PROP_FOOTPRINTS[prop["kind"]], prop["yaw"]])
	for box: Array in boxes:
		var centre: Vector3 = box[0]
		var half: Vector2 = box[1] * 0.5
		var turn := Basis(Vector3.UP, box[2])
		var reach := ceili(half.length() / s) + 1
		var middle := Vector2i(floori(centre.x / s), floori(centre.z / s))
		for dz in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var cell := middle + Vector2i(dx, dz)
				var local: Vector3 = turn.inverse() * (Vector3((cell.x + 0.5) * s, 0.0, (cell.y + 0.5) * s) - centre)
				if absf(local.x) < half.x and absf(local.z) < half.y:
					blocked[cell] = true
				# The boundary to the next cell east and south: a partition standing on it blocks the step.
				for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
					var edge := (Vector2(cell) + Vector2(0.5, 0.5) + Vector2(step) * 0.5) * s
					local = turn.inverse() * (Vector3(edge.x, 0.0, edge.y) - centre)
					if absf(local.x) <= half.x and absf(local.z) <= half.y:
						blocked[[cell, cell + step]] = true
						blocked[[cell + step, cell]] = true
	return blocked


## Breadth-first over the open cells not blocked: each reached cell -> the cell it was reached from.
static func _paths(layout: AreaLayout, blocked: Dictionary, from: Vector2i) -> Dictionary:
	var parents := {from: from}
	var queue: Array[Vector2i] = [from]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		for direction in AreaLayout.DIRECTIONS:
			var next: Vector2i = cell + direction
			if layout.is_open(next) and not blocked.has(next) and not blocked.has([cell, next]) and not parents.has(next):
				parents[next] = cell
				queue.append(next)
	return parents


static func _nearest_free(layout: AreaLayout, blocked: Dictionary, near: Vector2i) -> Vector2i:
	var best := near
	var best_distance := INF
	for z in layout.size.y:
		for x in layout.size.x:
			var cell := Vector2i(x, z)
			if layout.is_open(cell) and not blocked.has(cell) and Vector2(cell - near).length() < best_distance:
				best = cell
				best_distance = Vector2(cell - near).length()
	return best
