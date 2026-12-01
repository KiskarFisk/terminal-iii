extends SceneTree
## Verifies the building plan: determinism, required kinds, no overlaps, no empty level,
## connectivity, valid doorways, cores that join levels and continuous service tunnels.
## Run: godot --headless --path . -s res://tests/building_plan_test.gd

var failures := 0


func _init() -> void:
	for seed_value in range(200):
		_verify_plan(seed_value)
	_verify(BuildingPlan.generate(1).areas != BuildingPlan.generate(2).areas, "different seeds give different plans")
	print("BUILDING PLAN TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify_plan(seed_value: int) -> void:
	var plan := BuildingPlan.generate(seed_value)
	var repeat := BuildingPlan.generate(seed_value)
	var label := "seed %d" % seed_value
	_verify(plan.areas == repeat.areas and plan.doorways == repeat.doorways, label + ": identical output on repetition")

	var counts := {}
	for area in plan.areas:
		counts[area["kind"]] = counts.get(area["kind"], 0) + 1
	for kind: String in BuildingPlan.REQUIRED:
		_verify(counts.get(kind, 0) >= BuildingPlan.REQUIRED[kind], label + ": at least %d %s" % [BuildingPlan.REQUIRED[kind], kind])
	var required_total := 0
	for kind: String in BuildingPlan.REQUIRED:
		required_total += BuildingPlan.REQUIRED[kind]
	_verify(plan.areas.size() >= required_total + BuildingPlan.ADDITIONAL_SLOTS, label + ": every area placed")
	_verify(plan.areas[0]["kind"] == "control_room" and plan.areas[0]["level"] == 0, label + ": control room first, on level 0")
	for near in plan.areas.filter(func(a: Dictionary) -> bool: return BuildingPlan.NEAR_START.has(a["kind"])):
		_verify(near["level"] == 0 and plan.hops_between(0, near["id"]) <= 2, label + ": %s near the control room" % near["designation"])

	for level in plan.level_count:
		var present := plan.areas_on(level)
		for i in present.size():
			for j in range(i + 1, present.size()):
				_verify(not plan.overlaps(present[i], present[j]),
					label + ": %s and %s overlap on level %d" % [present[i]["designation"], present[j]["designation"], level])
		var ordinary := present.filter(func(a: Dictionary) -> bool: return a["kind"] != "stair_core" and a["level"] == level)
		_verify(not ordinary.is_empty(), label + ": level %d holds an area other than a core" % level)

	# The plant level: plant rooms with their floor on it, each beside a core reaching the ground
	# floor, and nothing else there; every battery room served by one plant room, at most three each.
	for level in [BuildingPlan.PLANT_LEVEL, BuildingPlan.PLANT_LEVEL + 1]:
		var present := plan.areas_on(level)
		for i in present.size():
			_verify(present[i]["kind"] in ["plant_room", "stair_core", "goods_lift"], label + ": only plant rooms, cores and goods lifts below ground (%s)" % present[i]["designation"])
			for j in range(i + 1, present.size()):
				_verify(not plan.overlaps(present[i], present[j]), label + ": %s and %s overlap below ground" % [present[i]["designation"], present[j]["designation"]])
	var plants := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "plant_room")
	_verify(plants.size() == BuildingPlan.SECTOR_COUNT, label + ": a plant room for each sector")
	for plant: Dictionary in plants:
		_verify(plant["level"] == BuildingPlan.PLANT_LEVEL and plant["levels"] == 2, label + ": %s on the plant level" % plant["designation"])
		var cores := plan.neighbours(plant["id"]).filter(func(id: int) -> bool: return plan.areas[id]["kind"] == "stair_core")
		_verify(cores.size() == 1 and plan.occupies(plan.areas[cores[0]], 0), label + ": %s reached by a core from the ground floor" % plant["designation"])
		var goods := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "goods_lift" and a["plant"] == plant["id"])
		_verify(goods.size() == 1 and plan.neighbours(goods[0]["id"]).has(plant["id"]) and plan.exits_for(goods[0], 0).size() == 1, label + ": %s has a goods lift from the plant level to the ground floor" % plant["designation"])
		var served := plan.plant_of_room.keys().filter(func(r: int) -> bool: return plan.plant_of_room[r] == plant["id"])
		var floors := {}
		for room: int in served:
			if plan.areas[room]["sector"] == plant["sector"]:
				floors[plan.areas[room]["level"]] = true
		_verify(floors.size() == plan.level_count and served.size() == plan.level_count, label + ": %s serves a battery room on each floor of its sector" % plant["designation"])
	for room in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "battery_room"):
		_verify(plan.plant_of_room.has(room["id"]), label + ": %s served by a plant room" % room["designation"])
	for area in plan.areas.filter(func(a: Dictionary) -> bool: return not BuildingPlan.UNFED_KINDS.has(a["kind"])):
		_verify(plan.districts.has(area["id"]), label + ": %s in a district" % area["designation"])
	var cores := plan.areas.filter(func(a: Dictionary) -> bool: return BuildingPlan.CORE_KINDS.has(a["kind"]))
	for i in cores.size():
		for j in range(i + 1, cores.size()):
			var shared: bool = cores[i]["level"] <= cores[j]["level"] + cores[j]["levels"] - 1 and cores[j]["level"] <= cores[i]["level"] + cores[i]["levels"] - 1
			_verify(not (shared and cores[i]["footprint"].grow(1).intersects(cores[j]["footprint"])), label + ": %s and %s next to each other" % [cores[i]["designation"], cores[j]["designation"]])
	_verify(plan.areas.size() >= 58 and plan.areas.size() <= 72, label + ": 58 to 72 areas (%d)" % plan.areas.size())
	_verify_sectors(plan, label)

	_verify(plan.reachable_area_count(0) == plan.open_area_count(), label + ": every area but the locked ones reachable from the control room without access files")
	for vault in plan.areas.filter(func(a: Dictionary) -> bool: return BuildingPlan.LOCKED_KINDS.has(a["kind"])):
		_verify(plan.neighbours(vault["id"], false).is_empty() and not plan.neighbours(vault["id"]).is_empty(), label + ": %s reached only through locked doors" % vault["designation"])

	for doorway in plan.doorways:
		var a: Dictionary = plan.areas[doorway["a"]]
		var b: Dictionary = plan.areas[doorway["b"]]
		var level: int = doorway["level"]
		var cell: Vector2i = doorway["cell"]
		var side: Vector2i = doorway["side"]
		var name := "%s to %s" % [a["designation"], b["designation"]]
		_verify(plan.accepts_doorway(a, level) and plan.accepts_doorway(b, level), label + ": %s opens on a floor of both" % name)
		_verify(a["footprint"].has_point(cell) and not a["footprint"].has_point(cell + side), label + ": %s at the wall of the first" % name)
		_verify(b["footprint"].has_point(cell + side), label + ": %s leads into the second" % name)
		for area: Dictionary in [a, b]:
			if plan.is_tunnel(area):
				continue
			var footprint: Rect2i = area["footprint"]
			var along := cell.y if side.x != 0 else cell.x
			var low := footprint.position.y if side.x != 0 else footprint.position.x
			var high := footprint.end.y if side.x != 0 else footprint.end.x
			_verify(along - low >= BuildingPlan.DOORWAY_MARGIN and high - 1 - along >= BuildingPlan.DOORWAY_MARGIN,
				label + ": %s clear of the corners" % name)

	for tunnel in plan.areas.filter(func(a: Dictionary) -> bool: return plan.is_tunnel(a)):
		var path: Array = tunnel["path"]
		var continuous := true
		for i in range(1, path.size()):
			if (path[i] - path[i - 1]).abs().x + (path[i] - path[i - 1]).abs().y != 1:
				continuous = false
		_verify(continuous, label + ": %s is a continuous corridor" % tunnel["designation"])
		_verify(plan.neighbours(tunnel["id"]).size() == 2, label + ": %s has a doorway at each end" % tunnel["designation"])
	for core in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "stair_core"):
		_verify(core["levels"] >= 2, label + ": %s spans at least two levels" % core["designation"])
		var joined_levels := {}
		for doorway in plan.doorways:
			if doorway["a"] == core["id"] or doorway["b"] == core["id"]:
				joined_levels[doorway["level"]] = true
		_verify(joined_levels.size() >= 2, label + ": %s has lobbies on at least two levels" % core["designation"])


## The sectors (design specification section 3.2.3): each in its own column, joined to the others
## only through gates, one between neighbours and at most two to a sector; each with its own climate
## plant and fire suppression; its floors fed from its own battery rooms, within its plant room's
## supply; the control room and index room in the first; media vaults in some sectors, not all.
func _verify_sectors(plan: BuildingPlan, label: String) -> void:
	var count := BuildingPlan.SECTOR_COUNT
	var gates := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "sector_gate")
	_verify(gates.size() == count - 1, label + ": a gate between each pair of sectors joined")
	var gates_of := {}
	for gate: Dictionary in gates:
		var joined := plan.neighbours(gate["id"]).map(func(id: int) -> int: return plan.areas[id]["sector"])
		joined.sort()
		var expected: Array = gate["sectors"].duplicate()
		expected.sort()
		_verify(joined == expected and joined[0] != joined[1], label + ": %s joins its two sectors" % gate["designation"])
		for sector: int in gate["sectors"]:
			gates_of[sector] = gates_of.get(sector, 0) + 1
	for sector: int in gates_of:
		_verify(gates_of[sector] <= 2, label + ": %s has at most two gates" % BuildingPlan.sector_name(sector))
	for doorway in plan.doorways:
		var a: Dictionary = plan.areas[doorway["a"]]
		var b: Dictionary = plan.areas[doorway["b"]]
		_verify(a["sector"] == b["sector"] or a["kind"] == "sector_gate" or b["kind"] == "sector_gate",
			label + ": %s to %s stays within a sector" % [a["designation"], b["designation"]])
	var load := {}
	for area in plan.areas:
		_verify(area["kind"] == "sector_gate" or (area["sector"] >= 0 and area["sector"] < count), label + ": %s in a sector" % area["designation"])
		if plan.districts.has(area["id"]):
			var room: Dictionary = plan.areas[plan.districts[area["id"]]]
			_verify(room["sector"] == area["sector"] and room["level"] == clampi(area["level"], 0, plan.level_count - 1),
				label + ": %s fed on its own floor of its sector" % area["designation"])
		if plan.districts.has(area["id"]) or area["kind"] == "battery_room":
			load[area["sector"]] = load.get(area["sector"], 0.0) + PowerSystem.area_load(area)
	for sector: int in load:
		_verify(load[sector] <= BuildingPlan.PLANT_CAPACITY, label + ": %s within its plant room's supply" % BuildingPlan.sector_name(sector))
	var vaults := {}
	for sector in count:
		var held := plan.areas.filter(func(a: Dictionary) -> bool: return a["sector"] == sector)
		for kind in ["climate_plant", "fire_suppression"]:
			_verify(held.any(func(a: Dictionary) -> bool: return a["kind"] == kind), label + ": %s has its own %s" % [BuildingPlan.sector_name(sector), kind])
		if held.any(func(a: Dictionary) -> bool: return a["kind"] == "media_vault"):
			vaults[sector] = true
	_verify(vaults.size() >= 1 and vaults.size() <= maxi(1, count - 1), label + ": media vaults in some sectors, not every one")
	for kind: String in BuildingPlan.UNIQUE_KINDS:
		var found := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == kind)
		_verify(found.size() == 1 and found[0]["sector"] == 0, label + ": one %s, in the first sector" % kind)
	# Each sector in its own column: no two sectors' areas overlap in plan, on any levels.
	var placed := plan.areas.filter(func(a: Dictionary) -> bool: return a["sector"] >= 0 and not plan.is_tunnel(a))
	for i in placed.size():
		for j in range(i + 1, placed.size()):
			if placed[i]["sector"] != placed[j]["sector"]:
				_verify(not placed[i]["footprint"].intersects(placed[j]["footprint"]),
					label + ": %s and %s of different sectors overlap in plan" % [placed[i]["designation"], placed[j]["designation"]])


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
