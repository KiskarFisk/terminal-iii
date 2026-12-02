extends SceneTree
## Verifies the storyteller and its hazards (design specification sections 2.4 and 2.5): the kinds
## the stage of the game allows; a breaker trip after its warning, ended by closing the breaker; a
## lockdown sealing an area's doorways, released early from the base terminal's command; the fairness
## test refusing a lockdown that would seal off a tripped breaker, and a gas leak whose climate plant
## is sealed off, and a second lethal hazard; a gas leak discharging and purged; a climate fault
## ended by restarting the unit; tension rising and falling; the state kept in the save.
## Run: godot --headless --path . -s res://tests/storyteller_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	for seed_value in range(3):
		_verify_seed(seed_value)
	print("STORYTELLER TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify_seed(seed_value: int) -> void:
	var label := "seed %d" % seed_value
	var plan := BuildingPlan.generate(seed_value)
	var power := PowerSystem.new(plan)
	power.unlimited = true
	for id: int in power.closed:
		power.closed[id] = true
	var archive := Archive.new(plan, power)
	var climate := ClimateSystem.new(plan, power)
	var teller := Storyteller.new(plan, power, climate, archive)
	teller.enabled = false
	var control: Dictionary = plan.areas[0]
	var standing := [_point_in(plan, control)]
	teller.where = func() -> Vector3: return standing[0]
	var here: int = control["id"]
	_verify(plan.area_at(standing[0]) == here, label + ": the player stands in the control room")

	# The stage of the game.
	var kinds := func() -> Dictionary:
		var found := {}
		for c in teller.candidates(here, teller._reach(here, teller._sealed({}))):
			found[c["kind"]] = true
		return found
	var early: Dictionary = kinds.call()
	_verify(early.has("breaker") and early.has("lockdown") and early.has("climate"), label + ": breaker, lockdown and climate hazards from the start %s" % [early.keys()])
	_verify(not early.has("gas") and not early.has("unit_trip") and not early.has("sector_lockdown"), label + ": no gas, unit trip or sector lockdown at the start")
	archive.completed_orders = 3
	var later: Dictionary = kinds.call()
	_verify(later.has("gas") and later.has("unit_trip") and later.has("sector_lockdown"), label + ": gas, unit trips and sector lockdowns later %s" % [later.keys()])

	# A breaker trip: the warning, then the breaker open; closing it ends the hazard.
	var neighbour := _neighbour(plan, teller._reach(here, teller._sealed({})))
	var trip := {"kind": "breaker", "target": neighbour}
	_verify(teller.begin(trip) and trip["phase"] == "WARNING" and power.closed[neighbour], label + ": a breaker trip begins with its warning")
	teller.step(5.0)
	_verify(trip["phase"] == "ACTIVE" and not power.closed[neighbour], label + ": after its warning the breaker is open")
	_verify(teller.tension >= Storyteller.KINDS["breaker"]["tension"] - 1.0, label + ": tension rises (%d)" % teller.tension)
	# Fairness: a lockdown of the tripped area would seal off its breaker box.
	_verify(not teller.begin({"kind": "lockdown", "target": neighbour}), label + ": no lockdown sealing off a tripped breaker")
	power.closed[neighbour] = true
	teller.step(1.0)
	_verify(teller.hazards.is_empty(), label + ": closing the breaker ends the trip")

	# A lockdown: the area's doorways sealed, released early from the base terminal.
	var lockdown := {"kind": "lockdown", "target": neighbour}
	_verify(teller.begin(lockdown), label + ": a lockdown begins")
	var doorway := plan.doorways.find(plan.doorways.filter(func(d: Dictionary) -> bool: return d["a"] == neighbour or d["b"] == neighbour)[0])
	_verify(teller.doorway_state(doorway) == "WARNING", label + ": its doors warn")
	teller.step(10.5)
	_verify(teller.doorway_state(doorway) == "SEALED" and not teller._reach(here, teller._sealed({})).has(neighbour), label + ": then its doors are sealed")
	var said := []
	var reply := teller._lockdown_command(_Sayer.new(said), ["RELEASE", "1"] as Array[String])
	_verify(reply.begins_with("RELEASE ACCEPTED") and lockdown["remaining"] <= Storyteller.RELEASE_SECONDS, label + ": released from the base terminal (%s)" % reply)
	teller.step(Storyteller.RELEASE_SECONDS + 1.0)
	_verify(teller.hazards.is_empty() and teller.doorway_state(doorway) == "", label + ": the lockdown ends")

	# A gas leak: warning, discharge, no second lethal hazard, purged.
	var sector_areas := plan.areas.filter(func(a: Dictionary) -> bool: return a["sector"] == control["sector"] and ClimateSystem.protected(a) and a["kind"] not in ["control_room", "climate_plant"])
	var target: int = sector_areas.filter(func(a: Dictionary) -> bool: return teller._reach(here, teller._sealed({})).has(a["id"]))[0]["id"]
	var plant := climate.plant_of(target)
	# Fairness: not while the climate plant is sealed off.
	var sealing := {"kind": "lockdown", "target": plant}
	if teller.begin(sealing):
		teller.step(10.5)
		_verify(not teller.begin({"kind": "gas", "target": target}), label + ": no gas leak while its climate plant is sealed off")
		teller.hazards.clear()
	var leak := {"kind": "gas", "target": target}
	_verify(teller.begin(leak), label + ": a gas leak begins in %s" % plan.areas[target]["designation"])
	_verify(not teller.begin({"kind": "gas", "target": plant}), label + ": never two lethal hazards at once")
	teller.step(30.5)
	_verify(climate.discharging.has(target), label + ": the gas discharges after the alarm")
	climate.step(ClimateSystem.DISCHARGE_SECONDS + 1.0)
	_verify(is_equal_approx(climate.gas[target], 1.0) and climate.gas_at(_point_in(plan, plan.areas[target])) >= 0.99, label + ": the area is flooded")
	_verify(climate.purge(target) == "", label + ": a purge starts")
	climate.step(climate.purge_seconds(target) * 0.5)
	_verify(climate.gas.has(target) and climate.gas[target] < 0.6, label + ": half purged (%.2f)" % climate.gas.get(target, 0.0))
	climate.step(climate.purge_seconds(target) * 0.5 + 1.0)
	teller.step(1.0)
	_verify(not climate.gas.has(target) and teller.hazards.is_empty(), label + ": purged, the leak is over")

	# A climate fault: the unit trips; restarting it ends the hazard.
	var fault := {"kind": "climate", "target": climate.plant_of(here), "unit": 0}
	_verify(teller.begin(fault), label + ": a climate fault begins")
	teller.step(6.0)
	_verify(climate.faulted(fault["target"], 0) and not climate.units[fault["target"]][0]["started"], label + ": the unit trips")
	climate.set_unit(fault["target"], climate.units[fault["target"]][0]["number"], true)
	teller.step(1.0)
	_verify(teller.hazards.is_empty(), label + ": restarting the unit ends the fault")

	# Tension falls in calm; the state is kept.
	var before := teller.tension
	teller.step(60.0)
	_verify(teller.tension < before, label + ": tension falls while calm")
	teller.begin({"kind": "lockdown", "target": neighbour})
	var again := Storyteller.new(plan, power, climate, archive)
	again.from_save(teller.to_save())
	_verify(again.hazards.size() == 1 and is_equal_approx(again.tension, teller.tension), label + ": the storyteller comes back from the save")

	# Left to itself (calm, cooldown over), it starts something.
	teller.hazards.clear()
	teller.tension = 0.0
	teller.cooldown = 0.0
	teller.enabled = true
	teller.step(1.0)
	_verify(teller.hazards.size() == 1, label + ": calm and cooled down, the storyteller begins a hazard")
	again.free()
	teller.free()
	climate.free()
	archive.free()
	power.free()


## A point on the floor of an area, at its lowest level: its middle cell, or the nearest open one.
func _point_in(plan: BuildingPlan, area: Dictionary) -> Vector3:
	var footprint: Rect2i = area["footprint"]
	var centre := Vector2(footprint.get_center()) * AreaLayout.CELL_SIZE
	return Vector3(centre.x, area["level"] * BuildingPlan.STOREY_HEIGHT, centre.y)


## The nearest area reachable, other than the player's own, that has a breaker and can be sealed.
func _neighbour(plan: BuildingPlan, reach: Dictionary) -> int:
	var best := -1
	for id: int in reach:
		if reach[id] > 0 and plan.areas[id]["kind"] not in Storyteller.NEVER_SEALED + ["stair_core", "battery_room"] and (best < 0 or reach[id] < reach[best]):
			best = id
	return best


class _Sayer:
	var said: Array

	func _init(list: Array) -> void:
		said = list

	func say(text: String) -> void:
		said.append(text)


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
