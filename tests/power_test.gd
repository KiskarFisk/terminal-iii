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
		if area["kind"] == "goods_lift":
			# Straight from its plant room: live while a unit there is on line.
			_verify(not power.has_breaker(area["id"]) and power.live(area["id"]) == (power.supply(area["plant"]) > 0.0), label + ": %s runs from its plant room" % area["designation"])
			continue
		if area["kind"] == "sector_gate":
			_verify(not power.has_breaker(area["id"]) and power.live(area["id"]), label + ": %s self-powered" % area["designation"])
			continue
		if area["kind"] == "stair_core":
			# Level by level, each lobby's circuit straight from its floor's battery room.
			for level in range(area["level"], area["level"] + area["levels"]):
				var circuit := power.circuit(area["id"], level)
				var room := plan.battery_room(area["sector"], clampi(level, 0, plan.level_count - 1))
				_verify(PowerSystem.area_of(circuit) == area["id"], label + ": %s level %d on a circuit of its own core" % [area["designation"], level])
				if not plan.exits_for(area, level).is_empty():
					_verify(power.has_breaker(circuit) and power.feeder[circuit] == room, label + ": %s level %d fed from its floor's battery room" % [area["designation"], level])
			continue
		var id: int = area["id"]
		var steps := 0
		while power.feeder[id] >= 0 and steps < plan.areas.size():
			id = power.feeder[id]
			steps += 1
		_verify(plan.areas[id]["kind"] == "battery_room" and plan.areas[id]["sector"] == area["sector"] and plan.areas[id]["level"] == area["level"],
			label + ": %s fed from the battery room of its floor and sector" % area["designation"])
	_verify(power.live(plan.areas[0]["id"]), label + ": control room live at the start")
	var plants := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "plant_room")
	_verify(plants.size() >= 2, label + ": at least two plant rooms (%d)" % plants.size())
	for plant: Dictionary in plants:
		_verify(power.load_now(plant["id"]) <= power.supply(plant["id"]), label + ": %s's load within its supply at the start" % plant["designation"])
		_verify(power.units.filter(func(u: Dictionary) -> bool: return u["plant"] == plant["id"]).size() == AreaLayout.PLANT_UNITS, label + ": six units in %s" % plant["designation"])
		var rooms := plan.plant_of_room.keys().filter(func(r: int) -> bool: return plan.plant_of_room[r] == plant["id"])
		_verify(rooms.size() >= 1 and rooms.size() <= BuildingPlan.PLANT_ROOMS_SERVED, label + ": %s serves one to three battery rooms" % plant["designation"])
		var full := 0.0
		for id: int in power.load:
			if plan.plant_serving(id) == plant["id"]:
				full += power.load[id]
		_verify(full <= AreaLayout.PLANT_UNITS * PowerSystem.UNIT_RATING, label + ": %s can carry all its districts (%d kW)" % [plant["designation"], full])
	var first := plan.plant_serving(plan.areas[0]["id"])
	_verify(power.units.filter(func(u: Dictionary) -> bool: return u["state"] == "ON LINE").size() == AreaLayout.PLANT_UNITS_RUNNING
		and power.supply() == power.supply(first), label + ": two sets on line at the start, in the first plant room")

	# Every breaker shows its feeder and whether that is live; CIRCUITS lists every circuit once.
	for id: int in power.closed:
		_verify(power.supplied(id) == (power.feeder[id] < 0 or power.live(power.feeder[id])), label + ": supply lamp follows the feeder")
		var plant_name: String = plan.areas[plan.plant_serving(id)]["designation"]
		_verify(power.feeder_name(id) == (plant_name if power.feeder[id] < 0 else plan.areas[power.feeder[id]]["designation"]), label + ": feeder named")
	# CIRCUITS at each power terminal lists its own circuits; together, every circuit once.
	var listed := 0
	for plant: Dictionary in plants:
		var listing := Listing.new()
		power._circuits_command(listing, [], plant["id"])
		listed += listing.lines.size() - 1
	_verify(listed == power.closed.size(), label + ": CIRCUITS lists every circuit (%d lines for %d)" % [listed, power.closed.size()])
	var traced := Listing.new()
	var deepest: int = power.closed.keys()[0]
	var words: Array[String] = []
	words.assign(Array(plan.areas[deepest]["designation"].split(" ")))
	power._circuits_command(traced, words, first)
	_verify(traced.lines.size() >= 3 and traced.lines.back().strip_edges().begins_with(plan.areas[deepest]["designation"]), label + ": CIRCUITS traces one area")

	# Close every open breaker in turn: each either closes within the supply or is refused.
	var refused := 0
	for id: int in power.closed:
		if power.closed[id]:
			continue
		if not power.operate(id):
			refused += 1
			_verify(not power.closed[id], label + ": a refused breaker stays open")
		for plant: Dictionary in plants:
			_verify(power.load_now(plant["id"]) <= power.supply(plant["id"]), label + ": load within each plant room's supply after closing")
	_verify(refused > 0, label + ": the starting supply cannot carry the whole building")
	var other: Dictionary = plants.filter(func(p: Dictionary) -> bool: return p["id"] != first)[0]
	_verify(power.load_now(other["id"]) == 0.0, label + ": the other plant rooms' districts dark while they are stopped")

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
	_verify(power.load_now() == power.load.values().reduce(func(a: float, b: float) -> float: return a + b), label + ": every set on line carries the whole building")

	# Free power (development): with every unit stopped and a feeder open, a breaker still closes and
	# lights its area.
	var fresh := PowerSystem.new(plan)
	for unit in fresh.units:
		unit["state"] = "STOPPED"
	var fed: int = fresh.feeder.keys().filter(func(id: int) -> bool: return fresh.feeder[id] >= 0)[0]
	fresh.closed[fresh.feeder[fed]] = false
	fresh.closed[fed] = false
	fresh.unlimited = true
	_verify(fresh.operate(fed) and fresh.live(fed), label + ": free power closes and lights any area")
	fresh.free()

	# Started from nothing: with every breaker open but the chains of the control room and the first
	# climate plant, each storage set of the first sector can have its junctions and any one hall on,
	# so a unit's release key can be read. Each hall is on its own circuit, fed through the set's.
	var start := PowerSystem.new(plan)
	var kept := {}
	for area in plan.areas.filter(start._live_at_start):
		var id: int = area["id"]
		while id >= 0:
			kept[id] = true
			id = start.feeder[id]
	for circuit: int in start.closed:
		start.closed[circuit] = kept.has(circuit)
	for area in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "storage_set"):
		var id: int = area["id"]
		var halls := start.hall_count(area)
		_verify(halls >= BuildingPlan.FEWEST_HALLS, label + ": %s has %d halls" % [area["designation"], halls])
		for hall in range(1, halls + 1):
			var circuit := PowerSystem.hall_circuit(id, hall)
			_verify(start.feeder[circuit] == id and PowerSystem.area_of(circuit) == id, label + ": %s hall %d fed through the set" % [area["designation"], hall])
		if area["sector"] != 0:
			continue
		# The set's own breaker closes the junctions: its halls stay dark until their own close.
		var chain: Array[int] = []
		var link: int = start.feeder[id]
		while link >= 0 and not kept.has(link):
			chain.push_front(link)
			link = start.feeder[link]
		for next in chain + [id]:
			_verify(start.operate(next), label + ": from nothing, %s closes" % start.designation(next))
		_verify(not start.live(PowerSystem.hall_circuit(id, 1)), label + ": the halls of %s dark until their breakers close" % area["designation"])
		var largest := 1
		for hall in range(1, halls + 1):
			if start.load[PowerSystem.hall_circuit(id, hall)] > start.load[PowerSystem.hall_circuit(id, largest)]:
				largest = hall
		_verify(start.operate(PowerSystem.hall_circuit(id, largest)), label + ": from nothing, a hall of %s can be powered" % area["designation"])
		for next in [PowerSystem.hall_circuit(id, largest), id] + chain.duplicate():
			start.closed[next] = false
	start.free()
	power.free()


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)


## Stands in for a terminal's interpreter, collecting what is said.
class Listing:
	var lines: Array[String] = []

	func say(text: String) -> void:
		lines.append(text)
