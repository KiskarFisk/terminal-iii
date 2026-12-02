class_name PowerSystem
extends Node
## The building's power system (design specification section 2.3): every area's load, the
## breakers, the chains through which areas are fed, and the generating sets of the plant rooms.
##
## Each battery and switchgear room heads its district: it is fed from its plant room, and each area
## of its district is fed either directly from it or through an area nearer to it. An area is live
## while its own breaker and every breaker up its chain are closed. Each plant room is a separate
## supply for the districts it serves: a breaker refuses to close when the load it would bring on
## would exceed the supply of its plant room. With all its sets on line, a plant room meets the whole
## load of its districts (the plan draws them so).
##
## Every area has one circuit, numbered by its id, with its breaker box beside its first doorway;
## a stair core has one on each level with a lobby, each fed from the battery room of that floor of
## its sector (the plant level from the ground floor), its box in that lobby. A level the core passes
## without a lobby is on the circuit of the nearest level with one.
##
## A stopped set must be released (by its release file, decrypted and run at the base terminal,
## once files exist)
## before it can be started, and then takes two hours to come on line.

signal changed

## Load per square metre of floor, kW, by kind: computer rooms are heavy, corridors light. A storage
## set comes to about 2 kW per storage terminal, its junctions and corridors included.
const LOAD_DENSITY := {"control_room": 0.4, "office_corridors": 0.03, "stair_core": 0.01, "service_tunnel": 0.01,
	"storage_set": 0.1, "climate_plant": 0.3, "fire_suppression": 0.02, "transmission_room": 0.35,
	"index_room": 0.35, "cable_vault": 0.02, "media_vault": 0.1, "battery_room": 0.05,
	"media_handling": 0.3, "maintenance_workshop": 0.08, "staff_facilities": 0.05}
## Chance that an area is fed through another area of its district rather than directly.
const CHAIN_CHANCE := 0.35
## Share of the first plant room's supply drawn at the start.
const START_LOAD := 0.85
## Every generating set's rating, kW: six to a plant room (BuildingPlan.PLANT_CAPACITY).
const UNIT_RATING := 500.0
## The stages of starting a set and their durations in seconds: two hours from release to on line.
const RUN_UP := [["PRE-HEATING", 5400.0], ["RUNNING UP", 1200.0], ["SYNCHRONISING", 600.0]]

## Circuits of a stair core's levels are numbered from here (circuit()).
const LEVEL_CIRCUITS := 1000000
## Circuits of a storage set's halls are numbered from here (hall_circuit()).
const HALL_CIRCUITS := 2000000
## Share of a storage set's load drawn by its halls, the rest by its junctions and corridors.
const HALL_SHARE := 0.85

var plan: BuildingPlan
## Circuit -> kW drawn while live.
var load := {}
## Circuit -> the circuit feeding it; -1 for a battery room, fed from the plant.
var feeder := {}
## Circuit -> breaker closed.
var closed := {}
## {"number", "plant" (its plant room's id), "state" ("STOPPED", "STARTING", "ON LINE"), "released",
## "stage", "remaining"}.
var units: Array[Dictionary] = []
var unit_capacity := UNIT_RATING
## Development only: breakers close regardless of supply, and an area is live whenever its own
## breaker is closed, whatever feeds it.
var unlimited := false:
	set(value):
		unlimited = value
		changed.emit()

var _children := {}
## Stair core id -> the levels it has a lobby on.
var _lobbies := {}


func _init(building_plan: BuildingPlan) -> void:
	plan = building_plan
	name = "PowerSystem"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, "power"])
	for area in plan.areas:
		if area["kind"] == "plant_room":
			_add_units(area)
			continue
		# A goods lift runs from its plant room, a sector gate on its own: neither has a breaker.
		if area["kind"] in ["goods_lift", "sector_gate"]:
			continue
		if area["kind"] == "stair_core":
			_lobbies[area["id"]] = range(area["level"], area["level"] + area["levels"]).filter(func(level: int) -> bool: return plan._has_doorway(area, level))
			for level: int in _lobbies[area["id"]]:
				var circuit_number := circuit(area["id"], level)
				load[circuit_number] = maxf(1.0, roundf(area_load(area) / _lobbies[area["id"]].size()))
				closed[circuit_number] = false
				_children[circuit_number] = []
			continue
		load[area["id"]] = area_load(area)
		closed[area["id"]] = false
		_children[area["id"]] = []

	for room in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "battery_room"):
		feeder[room["id"]] = -1
		var district := plan.fed_areas(room).filter(func(a: Dictionary) -> bool: return a["kind"] != "stair_core")
		district.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return BuildingPlan.separation(a, room) < BuildingPlan.separation(b, room))
		var placed: Array[Dictionary] = []
		for area in district:
			var through: Dictionary = room
			# The control room and the first sector's climate plant straight from their battery rooms, so
			# that their chains, live at the start, are light.
			if not placed.is_empty() and rng.randf() < CHAIN_CHANCE and not _live_at_start(area):
				placed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return BuildingPlan.separation(a, area) < BuildingPlan.separation(b, area))
				through = placed[0]
			feeder[area["id"]] = through["id"]
			_children[through["id"]].append(area["id"])
			placed.append(area)
	# Each level of a core straight from its floor's battery room.
	for core in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "stair_core"):
		for level: int in _lobbies[core["id"]]:
			var room := plan.battery_room(core["sector"], clampi(level, 0, plan.level_count - 1))
			feeder[circuit(core["id"], level)] = room
			_children[room].append(circuit(core["id"], level))

	# At the start: the control room and the first climate plant and their chains are live, and the battery rooms closed; then
	# breakers in a seeded order, each only where its feeder is live, until the load nears the first
	# plant room's supply. The storage sets start dark: powering them is something to work toward.
	# Every other plant room is stopped, so its districts stay dark.
	var first := plan.plant_serving(plan.areas[0]["id"])
	for area in plan.areas.filter(_live_at_start):
		var id: int = area["id"]
		while id >= 0:
			closed[id] = true
			id = feeder[id]
	for area in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "battery_room"):
		_try_close(area["id"])
	var order: Array = closed.keys()
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: int = order[i]
		order[i] = order[j]
		order[j] = swap
	_close_at_start(order, first)
	_add_halls()


func _close_at_start(order: Array, first: int) -> void:
	for pass_number in 3:
		for next: int in order:
			if load_now(first) >= START_LOAD * supply(first):
				return
			if not closed[next] and live(feeder[next]) and plan.areas[area_of(next)]["kind"] != "storage_set":
				_try_close(next)


## Each hall of a storage set on a circuit of its own, fed through the set's circuit (which keeps the
## junctions and corridors): HALL_SHARE of the set's load shared among the halls. Added after the
## start, which leaves the storage sets dark.
func _add_halls() -> void:
	for area in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "storage_set"):
		var id: int = area["id"]
		var count := hall_count(area)
		var whole: float = load[id]
		load[id] = maxf(1.0, roundf(whole * (1.0 - HALL_SHARE)))
		for hall in range(1, count + 1):
			var circuit_number := hall_circuit(id, hall)
			load[circuit_number] = maxf(1.0, roundf(whole * HALL_SHARE / count))
			closed[circuit_number] = false
			feeder[circuit_number] = id
			_children[circuit_number] = []
			_children[id].append(circuit_number)


## The number of halls in a storage set.
func hall_count(area: Dictionary) -> int:
	var halls := {}
	for terminal in AreaLayout.for_area(plan, area, area["level"]).storage_terminals:
		halls[terminal["hall"]] = true
	return halls.size()


## The circuit of a hall of a storage set.
static func hall_circuit(id: int, hall: int) -> int:
	return HALL_CIRCUITS + id * 16 + hall


## The circuit a terminal is on: its hall's, for a storage terminal; otherwise its area's.
static func terminal_circuit(entry: Dictionary) -> int:
	return hall_circuit(entry["area"], entry["hall"]) if entry.has("hall") else entry["area"]


## The load an area draws now, kW: every live circuit of it.
func drawn(id: int) -> float:
	var sum := 0.0
	for circuit_number: int in load:
		if area_of(circuit_number) == id and live(circuit_number):
			sum += load[circuit_number]
	return sum


## Live from the start: the control room, and the first sector's climate plant, which cools it.
func _live_at_start(area: Dictionary) -> bool:
	return area["id"] == plan.areas[0]["id"] or (area["kind"] == "climate_plant" and area["sector"] == 0)


## An area's load while live, kW: its floor area (every storey, for a core) by its kind's density.
static func area_load(area: Dictionary) -> float:
	var floors: int = area["levels"] if area["kind"] == "stair_core" else 1
	return maxf(1.0, roundf(area["footprint"].get_area() * pow(AreaLayout.CELL_SIZE, 2.0) * floors * LOAD_DENSITY[area["kind"]]))


## The circuit of an area on a level: the area's id, or for a stair core, that level's own.
func circuit(id: int, level: int) -> int:
	if not _lobbies.has(id):
		return id
	var lobbies: Array = _lobbies[id]
	var nearest: int = lobbies[0]
	for lobby: int in lobbies:
		if absi(lobby - level) < absi(nearest - level):
			nearest = lobby
	return LEVEL_CIRCUITS + id * 16 + (nearest - BuildingPlan.PLANT_LEVEL)


## The area a circuit is in.
static func area_of(circuit_number: int) -> int:
	if circuit_number >= HALL_CIRCUITS:
		return (circuit_number - HALL_CIRCUITS) / 16
	return (circuit_number - LEVEL_CIRCUITS) / 16 if circuit_number >= LEVEL_CIRCUITS else circuit_number


## A circuit's name, as CIRCUITS and the FED FROM plates give it: the area, and for a core's level,
## the level, for a storage set's hall, the hall.
func designation(circuit_number: int) -> String:
	var name_of: String = plan.areas[area_of(circuit_number)]["designation"]
	if circuit_number < LEVEL_CIRCUITS:
		return name_of
	if circuit_number >= HALL_CIRCUITS:
		return "%s HALL %d" % [name_of, (circuit_number - HALL_CIRCUITS) % 16]
	return "%s LEVEL %d" % [name_of, (circuit_number - LEVEL_CIRCUITS) % 16 + BuildingPlan.PLANT_LEVEL]


func _add_units(plant: Dictionary) -> void:
	for prop in AreaLayout.for_area(plan, plant, plant["level"]).props:
		if prop["kind"] == "generator":
			units.append({"number": prop["number"], "plant": plant["id"], "state": "ON LINE" if prop["running"] else "STOPPED",
				"released": prop["running"], "stage": 0, "remaining": 0.0})


## Whether an area has power. The plant room always has; a goods lift, straight from its plant
## room, while a unit there is on line.
func live(id: int) -> bool:
	if not closed.has(id):
		var area: Dictionary = plan.areas[id]
		return area["kind"] != "goods_lift" or supply(area["plant"]) > 0.0
	return closed[id] and (unlimited or feeder[id] < 0 or live(feeder[id]))


func has_breaker(id: int) -> bool:
	return closed.has(id)


## The load drawn now from a plant room (by its id), or from every plant room.
func load_now(plant := -1) -> float:
	var sum := 0.0
	for id: int in load:
		if live(id) and (plant < 0 or plan.plant_serving(area_of(id)) == plant):
			sum += load[id]
	return sum


## The supply of a plant room (by its id), or of every plant room.
func supply(plant := -1) -> float:
	return units.filter(func(u: Dictionary) -> bool: return u["state"] == "ON LINE" and (plant < 0 or u["plant"] == plant)).size() * unit_capacity


## Operates the area's breaker, as with E at its box. Opening always succeeds; closing is refused
## (returns false) when the load it would bring on would exceed the supply.
func operate(id: int) -> bool:
	if closed[id]:
		closed[id] = false
	elif not _try_close(id):
		return false
	changed.emit()
	return true


func _try_close(id: int) -> bool:
	var plant := plan.plant_serving(area_of(id))
	if not unlimited and load_now(plant) + _load_brought_on(id) > supply(plant):
		return false
	closed[id] = true
	return true


## The load that closing the breaker would bring on: the area and every closed area below it,
## or nothing if its feeder is dead.
func _load_brought_on(id: int) -> float:
	if feeder[id] >= 0 and not live(feeder[id]):
		return 0.0
	var sum := 0.0
	var stack: Array = [id]
	while not stack.is_empty():
		var next: int = stack.pop_back()
		sum += load[next]
		for child: int in _children[next]:
			if closed[child]:
				stack.append(child)
	return sum


func unit(number: int) -> Dictionary:
	for candidate in units:
		if candidate["number"] == number:
			return candidate
	return {}


## Starts a stopped, released set. Returns an error message, or "".
func start(number: int) -> String:
	var target := unit(number)
	if target.is_empty():
		return "NO SUCH UNIT: %d." % number
	if target["state"] != "STOPPED":
		return "UNIT %d IS %s." % [number, unit_state(target)]
	if not target["released"]:
		return "UNIT %d NOT RELEASED FOR SERVICE. RUN ITS RELEASE FILE AT THE BASE TERMINAL." % number
	target["state"] = "STARTING"
	target["stage"] = 0
	target["remaining"] = RUN_UP[0][1]
	changed.emit()
	return ""


func release(number: int) -> void:
	unit(number)["released"] = true
	changed.emit()


## Brings a starting or released set on line at once (development console only).
func bring_on_line(number: int) -> void:
	unit(number)["released"] = true
	unit(number)["state"] = "ON LINE"
	changed.emit()


func unit_state(target: Dictionary) -> String:
	match target["state"]:
		"STARTING":
			return "%s, %s REMAINING" % [RUN_UP[target["stage"]][0], _clock(target["remaining"] + _later_stages(target))]
		"STOPPED":
			return "STOPPED, RELEASED" if target["released"] else "STOPPED, NOT RELEASED"
	return "ON LINE"


func _later_stages(target: Dictionary) -> float:
	var sum := 0.0
	for i in range(target["stage"] + 1, RUN_UP.size()):
		sum += RUN_UP[i][1]
	return sum


func _process(delta: float) -> void:
	for target in units:
		if target["state"] != "STARTING":
			continue
		target["remaining"] -= delta
		while target["state"] == "STARTING" and target["remaining"] <= 0.0:
			target["stage"] += 1
			if target["stage"] == RUN_UP.size():
				target["state"] = "ON LINE"
			else:
				target["remaining"] += RUN_UP[target["stage"]][1]
			changed.emit()


## Gives a plant room's power terminal its commands, answering for that plant room alone.
func attach_terminal(terminal: Node, plant: int) -> void:
	var interpreter: RefCounted = terminal.interpreter
	interpreter.register("UNITS", func(_a: Array[String]) -> String: return _report_units(interpreter, plant), "UNITS", "REPORT THE STATE OF EACH GENERATING UNIT")
	interpreter.register("LOAD", func(_a: Array[String]) -> String: return _report_load(interpreter, plant), "LOAD", "REPORT SUPPLY, LOAD AND THE LOAD OF EACH DISTRICT")
	interpreter.register("START", func(a: Array[String]) -> String: return _start_command(a, plant), "START UNIT", "START A STOPPED UNIT RELEASED FOR SERVICE")
	interpreter.register("CIRCUITS", func(a: Array[String]) -> String: return _circuits_command(interpreter, a, plant), "CIRCUITS [AREA]",
		"LIST EVERY CIRCUIT AND WHAT FEEDS IT, OR TRACE ONE AREA'S CHAIN")


func _report_units(interpreter: RefCounted, plant: int) -> String:
	interpreter.say("UNIT  RATING    STATE")
	for target in units:
		if target["plant"] == plant:
			interpreter.say("%-5d %-9s %s" % [target["number"], "%d KW" % unit_capacity, unit_state(target)])
	return ""


func _rooms_of(plant: int) -> Array:
	return plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "battery_room" and plan.plant_of_room.get(a["id"]) == plant)


func _report_load(interpreter: RefCounted, plant: int) -> String:
	interpreter.say("SUPPLY   %6d KW" % supply(plant))
	interpreter.say("LOAD     %6d KW" % load_now(plant))
	interpreter.say("RESERVE  %6d KW" % (supply(plant) - load_now(plant)))
	interpreter.say("")
	interpreter.say("DISTRICT               LOAD")
	for room in _rooms_of(plant):
		var sum := 0.0
		for id: int in load:
			if live(id) and _head(id) == room["id"]:
				sum += load[id]
		interpreter.say("%-18s %6d KW" % [room["designation"], sum])
	return ""


func _head(id: int) -> int:
	while feeder[id] >= 0:
		id = feeder[id]
	return id


func _start_command(arguments: Array[String], plant: int) -> String:
	if arguments.size() != 1 or not arguments[0].is_valid_int():
		return "SYNTAX: START UNIT"
	var target := unit(arguments[0].to_int())
	if not target.is_empty() and target["plant"] != plant:
		return "UNIT %s IS IN %s." % [arguments[0], plan.areas[target["plant"]]["designation"]]
	var error := start(arguments[0].to_int())
	return error if error != "" else "UNIT %s STARTING. PRE-HEATING." % arguments[0]


## Hours, minutes and seconds, as the consoles show time. (Console.format_time, not named here so
## that headless tests need not load the console and its settings.)
static func _clock(seconds: float) -> String:
	var whole := int(seconds)
	return "%02d:%02d:%02d" % [whole / 3600, (whole / 60) % 60, whole % 60]


## Whether the area feeding this one is live (the plant feeds the battery rooms and is always live).
func supplied(id: int) -> bool:
	return not feeder.has(id) or feeder[id] < 0 or live(feeder[id])


## What feeds an area, as its breaker box's plate names it.
func feeder_name(id: int) -> String:
	return plan.areas[plan.plant_serving(area_of(id))]["designation"] if feeder[id] < 0 else designation(feeder[id])


## The chains as an indented tree from each battery room the plant room serves, each area's state and the load it draws
## when live (shown whether or not it is, so the player can plan what to switch); or, given an
## circuit's name (an area, or a level of a core: CORE C LEVEL 1), its chain from the battery room down to it.
func _circuits_command(interpreter: RefCounted, arguments: Array[String], plant: int) -> String:
	if not arguments.is_empty():
		var wanted := " ".join(arguments).to_upper()
		var found := feeder.keys().filter(func(c: int) -> bool: return designation(c) == wanted)
		if found.is_empty():
			return "NO SUCH CIRCUIT: %s." % wanted
		var chain: Array[int] = []
		var id: int = found[0]
		while id >= 0:
			chain.push_front(id)
			id = feeder[id]
		interpreter.say(plan.areas[plan.plant_serving(area_of(chain[0]))]["designation"])
		for depth in chain.size():
			interpreter.say(_circuit_line(chain[depth], depth + 1))
		return ""
	interpreter.say("CIRCUIT                     STATE        LOAD")
	for room in _rooms_of(plant):
		var stack: Array = [[room["id"], 0]]
		while not stack.is_empty():
			var entry: Array = stack.pop_back()
			interpreter.say(_circuit_line(entry[0], entry[1]))
			var below: Array = _children[entry[0]].duplicate()
			below.reverse()
			for child: int in below:
				stack.append([child, entry[1] + 1])
	return ""


func _circuit_line(id: int, depth: int) -> String:
	var state := "LIVE" if live(id) else ("OPEN" if not closed[id] else "NO SUPPLY")
	var indented: String = ("  ".repeat(depth) + designation(id)).left(27)
	return "%-27s %-9s %7s" % [indented, state, "%d KW" % load[id]]


## What has changed since generation, for the saved session.
func to_save() -> Dictionary:
	return {"closed": closed.duplicate(), "units": units.duplicate(true), "unlimited": unlimited}


func from_save(data: Dictionary) -> void:
	for id: int in data["closed"]:
		if closed.has(id):
			closed[id] = data["closed"][id]
	for saved: Dictionary in data["units"]:
		var target := unit(saved["number"])
		if not target.is_empty():
			target.merge(saved, true)
	unlimited = data["unlimited"]
