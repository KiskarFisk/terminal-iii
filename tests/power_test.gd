extends SceneTree
## Verifies the power system: every area is fed through a chain ending at a battery room, the
## control room is live at the start, the load never exceeds the supply, a breaker refuses to close
## beyond the supply, every set on line meets the whole load, and a set must be released and run
## up before it comes on line.
## Run: godot --headless --path . -s res://tests/power_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	for seed_value in range(40):
		_verify_seed(seed_value)
	print("POWER TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify_seed(seed_value: int) -> void:
	var label := "seed %d" % seed_value
	var power := PowerSystem.new(BuildingPlan.generate(seed_value))
	var plan := power.plan
	for area in plan.areas:
		if area["kind"] == "plant_room":
			_verify(power.live(area["id"]) and not power.has_breaker(area["id"]), label + ": plant room always live")
			continue
		var id: int = area["id"]
		var steps := 0
		while power.feeder[id] >= 0 and steps < plan.areas.size():
			id = power.feeder[id]
			steps += 1
		_verify(plan.areas[id]["kind"] == "battery_room", label + ": %s fed from a battery room" % area["designation"])
	_verify(power.live(plan.areas[0]["id"]), label + ": control room live at the start")
	_verify(power.load_now() <= power.supply(), label + ": load within supply at the start")
	_verify(power.units.filter(func(u: Dictionary) -> bool: return u["state"] == "ON LINE").size() == AreaLayout.PLANT_UNITS_RUNNING, label + ": two sets on line at the start")

	# Close every open breaker in turn: each either closes within the supply or is refused.
	var refused := 0
	for id: int in power.closed:
		if power.closed[id]:
			continue
		if not power.operate(id):
			refused += 1
			_verify(not power.closed[id], label + ": a refused breaker stays open")
		_verify(power.load_now() <= power.supply(), label + ": load within supply after closing")
	_verify(refused > 0, label + ": the starting supply cannot carry the whole building")

	var stopped: Dictionary = power.units.filter(func(u: Dictionary) -> bool: return u["state"] == "STOPPED")[0]
	_verify(power.start(stopped["number"]) != "", label + ": an unreleased set will not start")
	power.release(stopped["number"])
	_verify(power.start(stopped["number"]) == "", label + ": a released set starts")
	power._process(3600.0)
	_verify(stopped["state"] == "STARTING", label + ": still starting after an hour")
	power._process(3601.0)
	_verify(stopped["state"] == "ON LINE", label + ": on line after two hours")

	for unit in power.units:
		power.bring_on_line(unit["number"])
	for id: int in power.closed:
		if not power.closed[id]:
			_verify(power.operate(id), label + ": every breaker closes with every set on line")
	_verify(power.load_now() <= power.supply(), label + ": every set on line carries the whole building")
	power.free()


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
