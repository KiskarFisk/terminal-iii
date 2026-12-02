class_name Storyteller
extends Node
## The storyteller (design specification section 2.5): chooses when and where the hazards of
## section 2.4 happen. It keeps a tension from 0 to 100, raised by each hazard it starts and by every
## second the player spends in danger, and falling slowly while all is calm; it considers a new
## hazard only when tension is below CALM_BELOW and its cooldown has run out. The cooldown shortens,
## and larger hazards become possible, as work orders are completed.
##
## Every hazard has a warning phase (the building shows it) and then runs until resolved. Before a
## hazard starts, and again as its warning ends, it is tried against the building: with it applied,
## everything each running hazard needs (a breaker box, the climate plant) must still be reachable
## from where the player stands, through doors neither locked nor sealed and gates neither locked nor
## sealed (stairs need no power, so a dark lift never cuts a way off). A hazard failing the test is
## not started, or is dropped at the end of its warning.
##
## A hazard: {"kind", "target", "unit" (climate only), "phase" ("WARNING" or "ACTIVE"),
## "remaining" (seconds of warning, or of a lockdown), "released" (a lockdown shortened)}. Targets: a
## circuit (breaker), a battery room (unit_trip), an area (lockdown, gas), a sector (sector_lockdown),
## a climate plant (climate, with the unit's index).

signal warning(hazard: Dictionary)
signal started(hazard: Dictionary)
signal ended(hazard: Dictionary)

## By kind: tension added on starting, warning seconds, work orders completed before it can happen,
## weight among the kinds possible, and whether it can kill.
const KINDS := {
	"breaker": {"tension": 15.0, "warning": 4.0, "from": 0, "weight": 4.0, "lethal": false},
	"climate": {"tension": 10.0, "warning": 5.0, "from": 0, "weight": 2.0, "lethal": false},
	"lockdown": {"tension": 20.0, "warning": 10.0, "from": 0, "weight": 3.0, "lethal": false},
	"gas": {"tension": 45.0, "warning": 30.0, "from": 2, "weight": 2.0, "lethal": true},
	"unit_trip": {"tension": 30.0, "warning": 4.0, "from": 3, "weight": 1.5, "lethal": false},
	"sector_lockdown": {"tension": 35.0, "warning": 10.0, "from": 3, "weight": 0.6, "lethal": false},
}
const CALM_BELOW := 30.0
## Tension lost a second while the player is out of danger.
const DECAY := 2.0 / 60.0
## Tension gained a second: in gas, shut in by a lockdown, in an unlit area.
const IN_GAS := 1.0
const SHUT_IN := 0.1
const IN_DARK := 0.05
## Cooldown between hazards, seconds: with no work orders completed, and from ESCALATION_ORDERS on.
const COOLDOWN_FIRST := 900.0
const COOLDOWN_LAST := 300.0
const ESCALATION_ORDERS := 10
## Work orders completed from which a non-lethal hazard may start while another runs.
const OVERLAP_FROM := 6
const MOST_AT_ONCE := 2
## Seconds a lockdown lasts, and what a release from the base terminal leaves of it.
const LOCKDOWN_SECONDS := Vector2(120.0, 240.0)
const SECTOR_LOCKDOWN_SECONDS := Vector2(300.0, 480.0)
const RELEASE_SECONDS := 30.0
## Areas within this many doorways of the player count as on the player's way.
const NEAR_HOPS := 3
## Seconds before looking again when nothing fair could be started.
const RETRY_SECONDS := 60.0
## Kinds of area never sealed by an area lockdown: the control room (where lockdowns are released),
## the plant level, the gates (sealed only with their sector) and the tunnels.
const NEVER_SEALED := ["control_room", "plant_room", "goods_lift", "sector_gate", "service_tunnel"]

var plan: BuildingPlan
var power: PowerSystem
var climate: ClimateSystem
var archive: Archive
## Returns where the player stands (set by the building); with none set, nothing happens.
var where := Callable()
var enabled := true
var tension := 0.0
var cooldown := COOLDOWN_FIRST
var hazards: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var _since := 0.0
## Area id -> [[other area id, doorway index], ...].
var _edges := {}


func _init(building_plan: BuildingPlan, power_system: PowerSystem, climate_system: ClimateSystem, the_archive: Archive) -> void:
	plan = building_plan
	power = power_system
	climate = climate_system
	archive = the_archive
	name = "Storyteller"
	rng.randomize()
	for i in plan.doorways.size():
		var doorway: Dictionary = plan.doorways[i]
		_edges.get_or_add(doorway["a"], []).append([doorway["b"], i])
		_edges.get_or_add(doorway["b"], []).append([doorway["a"], i])


func _process(delta: float) -> void:
	_since += delta
	if _since >= 1.0:
		step(_since)
		_since = 0.0


## Advances the storyteller by the given seconds.
func step(seconds: float) -> void:
	if not where.is_valid():
		return
	var here := plan.area_at(where.call())
	for hazard in hazards.duplicate():
		_advance(hazard, seconds)
	if _in_danger(here):
		tension = minf(tension + _danger(here) * seconds, 100.0)
	else:
		tension = maxf(tension - DECAY * seconds, 0.0)
	if not enabled:
		return
	cooldown -= seconds
	if cooldown > 0.0 or tension >= CALM_BELOW or here < 0:
		return
	if not hazards.is_empty() and (archive.completed_orders < OVERLAP_FROM or hazards.size() >= MOST_AT_ONCE):
		return
	cooldown = _cooldown() if consider(here) else RETRY_SECONDS


func _advance(hazard: Dictionary, seconds: float) -> void:
	if hazard["phase"] == "WARNING":
		hazard["remaining"] -= seconds
		if hazard["remaining"] > 0.0:
			return
		hazards.erase(hazard)
		if fair(hazard):
			hazards.append(hazard)
			_activate(hazard)
		else:
			ended.emit(hazard)
		return
	var over := false
	match hazard["kind"]:
		"breaker", "unit_trip":
			over = power.closed[hazard["target"]]
		"lockdown", "sector_lockdown":
			hazard["remaining"] -= seconds
			over = hazard["remaining"] <= 0.0
		"gas":
			over = not climate.gas.has(hazard["target"])
		"climate":
			over = not climate.faulted(hazard["target"], hazard["unit"])
	if over:
		hazards.erase(hazard)
		ended.emit(hazard)


func _activate(hazard: Dictionary) -> void:
	hazard["phase"] = "ACTIVE"
	match hazard["kind"]:
		"breaker", "unit_trip":
			power.closed[hazard["target"]] = false
			power.changed.emit()
		"lockdown":
			hazard["remaining"] = rng.randf_range(LOCKDOWN_SECONDS.x, LOCKDOWN_SECONDS.y)
		"sector_lockdown":
			hazard["remaining"] = rng.randf_range(SECTOR_LOCKDOWN_SECONDS.x, SECTOR_LOCKDOWN_SECONDS.y)
		"gas":
			climate.discharge(hazard["target"])
		"climate":
			climate.fault(hazard["target"], hazard["unit"])
	tension = minf(tension + KINDS[hazard["kind"]]["tension"], 100.0)
	started.emit(hazard)


## Starts a hazard's warning, if it is fair. Returns whether it began.
func begin(hazard: Dictionary) -> bool:
	hazard.merge({"phase": "WARNING", "remaining": KINDS[hazard["kind"]]["warning"], "unit": -1, "released": false})
	if not fair(hazard):
		return false
	hazards.append(hazard)
	warning.emit(hazard)
	return true


## Chooses a hazard suited to the player's situation and begins it. Returns whether one began.
func consider(here: int) -> bool:
	var reach := _reach(here, _sealed({}))
	var choices := candidates(here, reach)
	var overlapping := not hazards.is_empty()
	if overlapping:
		choices = choices.filter(func(c: Dictionary) -> bool: return not KINDS[c["kind"]]["lethal"])
	# Weighted draws without replacement, until one is fair.
	for attempt in 12:
		if choices.is_empty():
			return false
		var total := 0.0
		for choice in choices:
			total += choice["weight"]
		var pick := rng.randf() * total
		var chosen: Dictionary = choices.back()
		for choice in choices:
			pick -= choice["weight"]
			if pick <= 0.0:
				chosen = choice
				break
		choices.erase(chosen)
		var hazard := {"kind": chosen["kind"], "target": chosen["target"], "unit": chosen.get("unit", -1)}
		if begin(hazard):
			return true
	return false


## Every hazard the stage of the game allows now, each weighted by its kind and by relevance: an area
## on the player's way or on the route of a running transfer counts three times.
func candidates(here: int, reach: Dictionary, any_stage := false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var orders := archive.completed_orders
	var sector: int = plan.areas[here]["sector"]
	var relevant := _transfer_areas()
	var add := func(kind: String, target: int, area: int, unit := -1) -> void:
		if (orders < KINDS[kind]["from"] and not any_stage) or hazards.any(func(h: Dictionary) -> bool: return h["kind"] == kind and h["target"] == target and h["unit"] == unit):
			return
		var near: bool = reach.get(area, 1 << 20) <= NEAR_HOPS or relevant.has(area)
		result.append({"kind": kind, "target": target, "unit": unit, "weight": KINDS[kind]["weight"] * (3.0 if near else 1.0)})
	for circuit: int in power.closed:
		var area := PowerSystem.area_of(circuit)
		if power.closed[circuit] and power.live(circuit) and reach.has(area) and plan.areas[area]["kind"] != "battery_room":
			add.call("breaker", circuit, area)
	for area in plan.areas:
		var id: int = area["id"]
		if not reach.has(id):
			continue
		if area["kind"] == "battery_room" and area["sector"] == sector and power.live(id):
			add.call("unit_trip", id, id)
		if not NEVER_SEALED.has(area["kind"]) and _edges.has(id):
			add.call("lockdown", id, id)
		if ClimateSystem.protected(area) and area["kind"] not in ["control_room", "climate_plant"] and power.live(id):
			add.call("gas", id, id)
	if plan.areas.any(func(a: Dictionary) -> bool: return a["kind"] == "sector_gate" and a["sectors"].has(sector)):
		add.call("sector_lockdown", sector, here)
	var plant := climate.plant_of(here)
	if plant >= 0:
		for i in climate.units[plant].size():
			if climate.fans_running(plant, i):
				add.call("climate", plant, plant, i)
	return result


## The areas of every running transfer: its two ends, and for a line, every area its route passes.
func _transfer_areas() -> Dictionary:
	var result := {}
	for transfer in archive.transfers:
		for end in [transfer["from"], transfer["to"]]:
			if archive.terminals.has(end) and archive.terminals[end]["area"] >= 0:
				result[archive.terminals[end]["area"]] = true
		if transfer.get("line", false):
			for id: int in archive.lines.route(transfer["from"], transfer["to"]):
				result[id] = true
	return result


## Whether, with the hazard applied alongside those running, everything each of them needs can still
## be reached from where the player stands.
func fair(extra: Dictionary) -> bool:
	if not where.is_valid():
		return false
	var here := plan.area_at(where.call())
	if here < 0:
		return false
	if KINDS[extra["kind"]]["lethal"] and hazards.any(func(h: Dictionary) -> bool: return h != extra and KINDS[h["kind"]]["lethal"]):
		return false
	# A copy of the power state: the breaker the hazard would open, opened.
	var opened := -1
	if extra["kind"] in ["breaker", "unit_trip"] and power.closed[extra["target"]]:
		opened = extra["target"]
		power.closed[opened] = false
	var sealed := _sealed(extra)
	var reach := _reach(here, sealed)
	var ok := true
	for hazard in hazards + [extra]:
		if not _needs_met(hazard, here, reach, sealed):
			ok = false
			break
	if opened >= 0:
		power.closed[opened] = true
	return ok


func _needs_met(hazard: Dictionary, here: int, reach: Dictionary, sealed: Dictionary) -> bool:
	var target: int = hazard["target"]
	match hazard["kind"]:
		"breaker":
			return reach.has(PowerSystem.area_of(target))
		"unit_trip":
			return reach.has(target)
		"climate":
			return reach.has(target)
		"lockdown":
			# Never shut in with gas.
			return not climate.gas.has(target) and not hazards.any(func(h: Dictionary) -> bool: return h["kind"] == "gas" and h["target"] == target)
		"gas":
			# The environmental terminal reachable without passing through the gas, and power there and
			# to the area's breaker (whose own breaker, inside the area, may be off).
			var plant := climate.plant_of(target)
			var sealed_in := hazards.any(func(h: Dictionary) -> bool: return h["kind"] == "lockdown" and h["target"] == target)
			return not sealed_in and plant >= 0 and _reach(here, sealed, target).has(plant) and power.live(plant) and power.supplied(target)
	return true


## What the lockdowns (those running, and the one given) seal: {"doorways": {index: true},
## "gates": {area id: true}, "areas": {area id: true}}.
func _sealed(extra: Dictionary) -> Dictionary:
	var result := {"doorways": {}, "gates": {}, "areas": {}}
	for hazard in hazards + [extra]:
		if hazard.is_empty() or (hazard != extra and hazard["phase"] != "ACTIVE"):
			continue
		if hazard["kind"] == "lockdown":
			result["areas"][hazard["target"]] = true
			for edge: Array in _edges.get(hazard["target"], []):
				result["doorways"][edge[1]] = true
		elif hazard["kind"] == "sector_lockdown":
			for area in plan.areas:
				if area["kind"] == "sector_gate" and area["sectors"].has(hazard["target"]):
					result["gates"][area["id"]] = true
	return result


## Doorway counts from the player's area to every area reachable, through doors neither locked nor
## sealed, past gates neither locked nor sealed and never by goods lift, and (when given) never
## entering the area avoided.
func _reach(here: int, sealed: Dictionary, avoid := -1) -> Dictionary:
	var hops := {here: 0}
	var queue: Array[int] = [here]
	while not queue.is_empty():
		var id: int = queue.pop_front()
		for edge: Array in _edges.get(id, []):
			var next: int = edge[0]
			if hops.has(next) or next == avoid or plan.doorways[edge[1]]["locked"] or sealed["doorways"].has(edge[1]):
				continue
			var area: Dictionary = plan.areas[next]
			if area["kind"] == "goods_lift" or (area["kind"] == "sector_gate" and (area.get("locked", false) or sealed["gates"].has(next))):
				continue
			hops[next] = hops[id] + 1
			queue.append(next)
	return hops


func _in_danger(here: int) -> bool:
	return _danger(here) > 0.0


func _danger(here: int) -> float:
	if here < 0:
		return 0.0
	if climate.gas.has(here):
		return IN_GAS
	if _sealed({})["areas"].has(here):
		return SHUT_IN
	var circuit := power.circuit(here, plan.areas[here]["level"])
	if power.has_breaker(circuit) and not power.live(circuit):
		return IN_DARK
	return 0.0


func _cooldown() -> float:
	return lerpf(COOLDOWN_FIRST, COOLDOWN_LAST, minf(float(archive.completed_orders) / ESCALATION_ORDERS, 1.0))


## A doorway's lockdown state for its door: "" (none), "WARNING" or "SEALED".
func doorway_state(index: int) -> String:
	var doorway: Dictionary = plan.doorways[index]
	return _state_of(func(h: Dictionary) -> bool: return h["kind"] == "lockdown" and (h["target"] == doorway["a"] or h["target"] == doorway["b"]))


## A gate's lockdown state for its large door.
func gate_state(id: int) -> String:
	var sectors: Array = plan.areas[id]["sectors"]
	return _state_of(func(h: Dictionary) -> bool: return h["kind"] == "sector_lockdown" and sectors.has(h["target"]))


func _state_of(matches: Callable) -> String:
	var state := ""
	for hazard in hazards:
		if matches.call(hazard):
			if hazard["phase"] == "ACTIVE":
				return "SEALED"
			state = "WARNING"
	return state


## Gives the base terminal the LOCKDOWN command (design specification section 2.4).
func attach_terminal(terminal: Node) -> void:
	var interpreter: RefCounted = terminal.interpreter
	interpreter.register("LOCKDOWN", func(a: Array[String]) -> String: return _lockdown_command(interpreter, a), "LOCKDOWN [RELEASE N]",
		"LIST THE LOCKDOWNS IN FORCE, OR RELEASE ONE EARLY")


func _lockdowns() -> Array[Dictionary]:
	return hazards.filter(func(h: Dictionary) -> bool: return h["kind"] in ["lockdown", "sector_lockdown"] and h["phase"] == "ACTIVE")


func _lockdown_name(hazard: Dictionary) -> String:
	return BuildingPlan.sector_name(hazard["target"]) if hazard["kind"] == "sector_lockdown" else plan.areas[hazard["target"]]["designation"]


func _lockdown_command(interpreter: RefCounted, arguments: Array[String]) -> String:
	var list := _lockdowns()
	if arguments.size() == 2 and arguments[0].to_upper() == "RELEASE" and arguments[1].is_valid_int():
		var number := arguments[1].to_int()
		if number < 1 or number > list.size():
			return "NO SUCH LOCKDOWN: %d." % number
		var hazard: Dictionary = list[number - 1]
		if hazard["released"] or hazard["remaining"] <= RELEASE_SECONDS:
			return "RELEASE OF %s ALREADY IN PROGRESS." % _lockdown_name(hazard)
		hazard["released"] = true
		hazard["remaining"] = RELEASE_SECONDS
		return "RELEASE ACCEPTED. %s OPENS IN %s." % [_lockdown_name(hazard), PowerSystem._clock(RELEASE_SECONDS)]
	if not arguments.is_empty():
		return "SYNTAX: LOCKDOWN [RELEASE N]"
	if list.is_empty():
		return "NO LOCKDOWN IN FORCE."
	interpreter.say("N  SEALED                      REMAINING")
	for i in list.size():
		interpreter.say("%-2d %-27s %s%s" % [i + 1, _lockdown_name(list[i]).left(27), PowerSystem._clock(list[i]["remaining"]), "  RELEASING" if list[i]["released"] else ""])
	return ""


func to_save() -> Dictionary:
	return {"tension": tension, "cooldown": cooldown, "hazards": hazards.duplicate(true)}


func from_save(data: Dictionary) -> void:
	tension = data.get("tension", 0.0)
	cooldown = data.get("cooldown", COOLDOWN_FIRST)
	hazards.assign(data.get("hazards", []))
