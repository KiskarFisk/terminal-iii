extends SceneTree
## Verifies the interiors generated for the areas of the building plan: each fits its
## footprint, every doorway of an area is open and reachable from every other, and the
## breaker box beside the first doorway stands in front of an open cell.
## Run: godot --headless --path . -s res://tests/building_areas_test.gd

var failures := 0
var office_layouts := {}


func _init() -> void:
	var lifts := 0
	for seed_value in range(40):
		var plan := BuildingPlan.generate(seed_value)
		lifts += _verify_lifts(plan, "seed %d" % seed_value)
		for area in plan.areas:
			var levels: Array = range(area["level"], area["level"] + area["levels"]) if area["kind"] == "stair_core" else [area["level"]]
			for level: int in levels:
				_verify_area(plan, area, level, "seed %d %s level %d" % [seed_value, area["designation"], level])
	_verify(lifts > 0, "some cores hold lifts")
	for kind in ["double_loaded", "comb", "open_plan"]:
		_verify(office_layouts.has(kind), "some office corridors are laid out %s" % kind)
	print("BUILDING AREAS TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify_area(plan: BuildingPlan, area: Dictionary, level: int, label: String) -> void:
	var layout := AreaLayout.for_area(plan, area, level)
	var repeat := AreaLayout.for_area(plan, area, level)
	_verify(layout.cells == repeat.cells and layout.exits == repeat.exits, label + ": identical output on repetition")
	_verify(layout.size == area["footprint"].size, label + ": interior fits the footprint")
	_verify(layout.exits.size() == plan.exits_for(area, level).size(), label + ": every doorway applied")
	if layout.exits.is_empty():
		return

	var inside_cells: Array[Vector2i] = []
	for exit in layout.exits:
		var side: Vector2i = exit["side"]
		var position: Vector3 = exit["position"]
		var inside := Vector2i(floori(position.x / layout.cell_size - side.x * 0.5), floori(position.z / layout.cell_size - side.y * 0.5))
		var door := inside + side
		_verify(layout.is_open(door) and layout.door_cells.has(door), label + ": doorway cell open")
		_verify(not layout.is_open(door + side), label + ": doorway in the outer wall")
		_verify(layout.is_open(inside), label + ": doorway leads inside")
		inside_cells.append(inside)
	var reachable := _reachable(layout, inside_cells[0])
	for cell in inside_cells:
		_verify(reachable.has(cell), label + ": every doorway reachable from the first")

	if area["kind"] == "storage_set":
		_verify(reachable.size() == layout.open_cell_count(), label + ": every hall and junction reachable")
		var per_hall := {}
		for terminal in layout.storage_terminals:
			per_hall[terminal["hall"]] = per_hall.get(terminal["hall"], 0) + 1
			var cell := Vector2i(floori(terminal["position"].x / layout.cell_size), floori(terminal["position"].z / layout.cell_size))
			_verify(layout.is_open(cell), label + ": storage terminal %d on an open cell" % terminal["number"])
		_verify(per_hall.size() >= 6, label + ": at least six halls")
		for hall: int in per_hall:
			_verify(per_hall[hall] >= 38, label + ": hall %d holds 38 to 40 storage terminals" % hall)
	if area["kind"] == "office_corridors":
		office_layouts[layout.office_layout] = true
		var terminals := layout.props.filter(func(p: Dictionary) -> bool: return p["kind"] == "terminal")
		_verify(terminals.size() == AreaLayout.APPLICATION_TERMINALS, label + ": two application terminals")
		for terminal: Dictionary in terminals:
			# The cell in front of the terminal, where the operator stands, is reached from the doorway.
			var front: Vector3 = terminal["position"] + Vector3(sin(terminal["yaw"]), 0.0, cos(terminal["yaw"])) * layout.cell_size
			_verify(reachable.has(Vector2i(floori(front.x / layout.cell_size), floori(front.z / layout.cell_size))), label + ": application terminal reachable")
	if area["kind"] == "media_handling":
		# One doorway, into the anteroom; the clean room beyond only through the interlocked door.
		_verify(layout.exits.size() == 1, label + ": one doorway")
		_verify(layout.inner_doors.size() == 1 and layout.inner_doors[0]["interlock"] == layout.exits[0]["doorway"], label + ": inner door interlocked with the doorway")
		var door: Vector3 = layout.inner_doors[0]["position"]
		var door_cell := Vector2i(floori(door.x / layout.cell_size), floori(door.z / layout.cell_size))
		var station: Dictionary = layout.props.filter(func(p: Dictionary) -> bool: return p.get("designation") == "DUPLICATION STATION")[0]
		var station_cell := Vector2i(floori(station["position"].x / layout.cell_size), floori(station["position"].z / layout.cell_size))
		_verify(reachable.has(station_cell) and not _reachable(layout, inside_cells[0], door_cell).has(station_cell), label + ": clean room entered only through the inner door")
	if area["kind"] == "plant_room":
		var units := layout.props.filter(func(p: Dictionary) -> bool: return p["kind"] == "generator")
		_verify(units.size() == AreaLayout.PLANT_UNITS, label + ": six generating sets")
		var first: bool = plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "plant_room")[0] == area
		_verify(units.filter(func(p: Dictionary) -> bool: return p["running"]).size() == (AreaLayout.PLANT_UNITS_RUNNING if first else 0),
			label + ": two sets running in the first plant room, none in the others")
		_verify(layout.props.any(func(p: Dictionary) -> bool: return p.get("designation") == "POWER TERMINAL"), label + ": power terminal placed")
	if area["kind"] == "fire_suppression":
		var valves := layout.props.filter(func(p: Dictionary) -> bool: return p["kind"] == "selector_valve")
		_verify(valves.size() >= 1 or plan.protected_zones(area).is_empty(), label + ": a selector valve for its zones")
		_verify(layout.cylinders.size() >= 2 * AreaLayout.BANK_CYLINDERS, label + ": at least one bank of cylinders")
		for cylinder in layout.cylinders:
			var cell := Vector2i(floori(cylinder["position"].x / layout.cell_size), floori(cylinder["position"].z / layout.cell_size))
			_verify(reachable.has(cell), label + ": cylinder on a reachable cell")
	if area["kind"] == "climate_plant":
		_verify(layout.props.any(func(p: Dictionary) -> bool: return p["kind"] == "air_handling_unit"), label + ": at least one air handling unit")
		_verify(layout.props.any(func(p: Dictionary) -> bool: return p.get("designation") == "ENVIRONMENTAL TERMINAL"), label + ": environmental terminal placed")
	var terminal_of := {"transmission_room": "TRANSMISSION TERMINAL", "index_room": "INDEX TERMINAL",
		"media_vault": "MEDIA TERMINAL", "media_handling": "DUPLICATION STATION"}
	if terminal_of.has(area["kind"]):
		_verify(layout.props.any(func(p: Dictionary) -> bool: return p.get("designation") == terminal_of[area["kind"]]), label + ": %s placed" % terminal_of[area["kind"]])
	if area["kind"] in ["index_room", "cable_vault", "media_vault", "battery_room", "maintenance_workshop", "staff_facilities"]:
		_verify(not layout.instanced.is_empty(), label + ": furnished")
	if area["kind"] not in ["control_room", "office_corridors", "stair_core", "service_tunnel", "storage_set"]:
		_verify(reachable.size() == layout.open_cell_count(), label + ": every room reachable")
		for prop in layout.props:
			var cell := Vector2i(floori(prop["position"].x / layout.cell_size), floori(prop["position"].z / layout.cell_size))
			_verify(prop["kind"] == "sound" or reachable.has(cell), label + ": %s on a reachable cell" % prop["kind"])

	var first: Dictionary = layout.exits[0]
	var side: Vector2i = first["side"]
	var right := Vector2i(-side.y, side.x)
	_verify(layout.is_open(inside_cells[0] + right), label + ": room for the breaker box beside the first doorway")
	if layout.has_terminal:
		var terminal := Vector2i(floori(layout.terminal_position.x / layout.cell_size), floori(layout.terminal_position.z / layout.cell_size))
		_verify(reachable.has(terminal), label + ": base terminal reachable")


## Cells reached from the start over open cells, but not through the closed cell.
func _reachable(layout: AreaLayout, start: Vector2i, closed := Vector2i(-1, -1)) -> Dictionary:
	var visited := {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		for direction in AreaLayout.DIRECTIONS:
			var next := cell + direction
			if layout.is_open(next) and next != closed and not visited.has(next):
				visited[next] = true
				queue.append(next)
	return visited


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)


## Every lift: inside its core, clear of the stair well and of each other, before an open lobby
## row on every level, stopping at least at the core's lowest and highest levels.
func _verify_lifts(plan: BuildingPlan, label: String) -> int:
	var count := 0
	for core in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "stair_core"):
		var placements := AreaLayout.core_placements(plan, core)
		var taken: Dictionary = placements["stair"]["cells"].duplicate()
		for lift: Dictionary in placements["lifts"]:
			count += 1
			var stops: Array = lift["stops"]
			_verify(stops.size() >= 2, label + ": lift has two stops or more")
			for level in range(core["level"], core["level"] + core["levels"]):
				var lobby := not plan.exits_for(core, level).is_empty()
				_verify(lobby or not stops.has(level), label + ": lift stops only where its core has a doorway (level %d)" % level)
				if lobby and (level == core["level"] or level == core["level"] + core["levels"] - 1):
					_verify(stops.has(level), label + ": lift stops at the ends of its core")
			for cell in AreaLayout._rect_cells(lift["cells"]):
				_verify(not taken.has(cell), label + ": lift shaft clear of the stair and other shafts")
				taken[cell] = true
			for level in range(core["level"], core["level"] + core["levels"]):
				var layout := AreaLayout.for_area(plan, core, level)
				for cell in AreaLayout._lobby_row(lift["cells"], lift["front"]):
					_verify(layout.is_open(cell) and not layout.open_below.has(cell), label + ": lobby before the lift on level %d" % level)
	return count
