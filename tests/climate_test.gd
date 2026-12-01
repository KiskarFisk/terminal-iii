extends SceneTree
## Verifies climate control: every cooled area in one zone of its own sector; the first sector
## cooled at the start, the second's chillers stopped; an uncooled machine room heating to its trip
## point, its terminal then shut down, and back once cooled; an unpowered area not heating; the
## chillers stopping with their plant's power and restarted by command; a unit's load; the save.
## Run: godot --headless --path . -s res://tests/climate_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	for seed_value in range(3):
		_verify_seed(seed_value)
	print("CLIMATE TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify_seed(seed_value: int) -> void:
	var label := "seed %d" % seed_value
	var plan := BuildingPlan.generate(seed_value)
	var power := PowerSystem.new(plan)
	var climate := ClimateSystem.new(plan, power)
	var archive := Archive.new(plan, power)
	archive.overheated = func(id: int) -> bool: return climate.tripped.has(id)

	for area in plan.areas:
		if ClimateSystem.UNCOOLED_KINDS.has(area["kind"]):
			continue
		var zone: Array = climate.zone_of.get(area["id"], [])
		_verify(not zone.is_empty() and plan.areas[zone[0]]["sector"] == area["sector"], label + ": %s in a zone of its sector" % area["designation"])
	var plants := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "climate_plant")
	var first: Dictionary = plants.filter(func(a: Dictionary) -> bool: return a["sector"] == 0)[0]
	var second: Dictionary = plants.filter(func(a: Dictionary) -> bool: return a["sector"] == 1)[0]
	var control: int = plan.areas[0]["id"]
	_verify(power.live(first["id"]) and climate.cooled(control), label + ": the first sector cooled at the start")
	_verify(climate.chillers[second["id"]]["state"] == "STOPPED", label + ": the second sector's chillers stopped")
	climate.step(600.0)
	_verify(climate.temperature[control] == ClimateSystem.AMBIENT, label + ": a cooled control room holds its temperature")

	# Every unit of the first plant stopped: its load falls, the control room heats and trips.
	var full: float = power.load[first["id"]]
	var warned := []
	climate.warned.connect(func(id: int, _t: float) -> void: warned.append(id))
	for unit: Dictionary in climate.units[first["id"]]:
		_verify(climate.set_unit(first["id"], unit["number"], false) == "", label + ": unit %d stops" % unit["number"])
	_verify(power.load[first["id"]] < full * 0.2, label + ": a climate plant with no unit started draws little")
	_verify(not climate.cooled(control), label + ": with its unit stopped the control room is not cooled")
	for i in 900:
		climate.step(1.0)
	_verify(warned.has(control), label + ": the control room warned on passing %d C" % ClimateSystem.WARNING)
	_verify(climate.tripped.has(control) and archive.unreachable("BASE").contains("OVERHEATED"), label + ": the control room trips, its terminal shut down")
	var unpowered := plan.areas.filter(func(a: Dictionary) -> bool: return climate.temperature.has(a["id"]) and not power.live(a["id"]))
	_verify(unpowered.all(func(a: Dictionary) -> bool: return climate.temperature[a["id"]] == ClimateSystem.AMBIENT), label + ": unpowered areas do not heat")

	for unit: Dictionary in climate.units[first["id"]]:
		climate.set_unit(first["id"], unit["number"], true)
	_verify(power.load[first["id"]] == full, label + ": every unit started, the full load again")
	for i in 900:
		climate.step(1.0)
	_verify(not climate.tripped.has(control) and not archive.unreachable("BASE").contains("OVERHEATED"), label + ": cooled again, the control room works (%s, %d C)" % [archive.unreachable("BASE"), climate.temperature[control]])

	# The plant's power cut and restored: the chillers must be restarted, and take their run-up.
	power.closed[first["id"]] = false
	climate.step(1.0)
	_verify(climate.chillers[first["id"]]["state"] == "STOPPED", label + ": the chillers stop with their plant's power")
	power.closed[first["id"]] = true
	climate.step(1.0)
	_verify(not climate.cooled(control), label + ": power back, no cooling until the chillers run")
	_verify(climate.start_chillers(first["id"]) == "", label + ": chillers restarted")
	climate.step(ClimateSystem.CHILLER_RUN_UP + 1.0)
	_verify(climate.chillers[first["id"]]["state"] == "ON LINE" and climate.cooled(control), label + ": the chillers on line after their run-up")

	var again := ClimateSystem.new(plan, power)
	climate.temperature[control] = 31.0
	climate.set_unit(first["id"], climate.units[first["id"]][0]["number"], false)
	again.from_save(climate.to_save())
	_verify(again.temperature[control] == 31.0 and not again.units[first["id"]][0]["started"], label + ": the climate comes back from the save")
	archive.free()
	climate.free()
	again.free()
	power.free()


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
