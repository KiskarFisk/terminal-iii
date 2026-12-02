class_name ClimateSystem
extends Node
## Climate control (docs/area_design.md section 9.1.1): every sector's climate plant cools the
## sector's areas through its air handling units, each unit serving a zone of them. An area its
## zone's unit does not cool warms at a rate set by its own equipment's load; at WARNING its
## terminals warn, at TRIP its equipment shuts down on thermal protection (its terminals stop
## responding, and transfers through them break), and comes back once it has cooled to RESET.
## The player is never harmed: a hot area only shimmers.
##
## The climate plant also detects and purges gas (docs/area_design.md section 9.2): a fire
## suppression discharge (started by the storyteller) floods an area with carbon dioxide over
## DISCHARGE_SECONDS; it stays until purged from the sector's environmental terminal, which takes
## minutes by the area's volume and runs only while the climate plant and the area have power.
##
## A unit cools while it is started, its climate plant has power and the plant's chillers are on
## line. The chillers stop whenever the plant loses power and are restarted from the environmental
## terminal, taking CHILLER_RUN_UP to come back. Each unit started adds its share to the climate
## plant's load; with none started the plant draws IDLE_SHARE of it (lights and controls).

signal changed
## A terminal's area has warmed past WARNING (not yet tripped).
signal warned(area_id: int, temperature: float)

## °C: the building's own temperature, held by the units, to which an area without heat settles.
const AMBIENT := 20.0
const WARNING := 30.0
const TRIP := 35.0
const RESET := 28.0
## °C per second for each kW per m² of floor an uncooled area draws: a storage set (0.1 kW per
## m²) warms by about a degree a minute, to its trip point in about a quarter of an hour.
const HEATING := 0.1667
## Share per second of the difference from AMBIENT lost to the building around an area.
const LOSS := 0.0003
## °C per second at which a cooled area is brought back to AMBIENT.
const COOLING := 2.0 / 60.0
## A tripped area's heat, as a share of its working heat: its lighting.
const TRIPPED_HEAT := 0.1
const CHILLER_RUN_UP := 300.0
const IDLE_SHARE := 0.1
## Kinds with no climate of their own: the plant level, and the gates between sectors. Cores and
## tunnels make too little heat to matter and stay at AMBIENT.
const UNCOOLED_KINDS := ["plant_room", "goods_lift", "sector_gate", "stair_core", "service_tunnel"]
## Seconds for a discharge to flood an area.
const DISCHARGE_SECONDS := 20.0
## m³ of air a second the extract draws from an area being purged, and the shortest purge.
const PURGE_FLOW := 25.0
const PURGE_LEAST := 120.0
## Room height taken for an area's volume, m.
const ROOM_HEIGHT := 3.5
## CO2 in percent, as the detectors read it: in normal air, and at a full discharge.
const NORMAL_CO2 := 0.04
const FULL_CO2 := 34.0

var plan: BuildingPlan
var power: PowerSystem
## Area id -> °C.
var temperature := {}
## Area id -> true, while its equipment is shut down on thermal protection.
var tripped := {}
## Climate plant id -> [{"number", "started": bool, "zone": [area ids]}, ...].
var units := {}
## Climate plant id -> {"state": "ON LINE", "STARTING" or "STOPPED", "remaining": seconds}.
var chillers := {}
## Area id -> [climate plant id, index of its unit].
var zone_of := {}
## Climate plant id -> its load with every unit started.
var _full_load := {}
## Area id -> carbon dioxide, as a share of a full discharge (1.0 kills in about 40 seconds).
var gas := {}
## Area ids flooding (a discharge in progress), and being purged.
var discharging := {}
var purging := {}
## "plant:index" of each air handling unit tripped by a fault, until restarted.
var faults := {}
var _since := 0.0


func _init(building_plan: BuildingPlan, power_system: PowerSystem) -> void:
	plan = building_plan
	power = power_system
	name = "ClimateSystem"
	for plant in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "climate_plant"):
		var numbers := []
		for prop in AreaLayout.for_area(plan, plant, plant["level"]).props:
			if prop["kind"] == "air_handling_unit":
				numbers.append(prop["number"])
		if numbers.is_empty():
			numbers = [1]
		# Zones: the sector's areas in order of their bearing from the plant, dealt out in runs,
		# so each zone is one part of the sector.
		var served := plan.areas.filter(func(a: Dictionary) -> bool: return a["sector"] == plant["sector"] and not UNCOOLED_KINDS.has(a["kind"]))
		var centre := Vector2(plant["footprint"].get_center())
		served.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (Vector2(a["footprint"].get_center()) - centre).angle() < (Vector2(b["footprint"].get_center()) - centre).angle())
		var list := []
		for i in numbers.size():
			var share := served.slice(i * served.size() / numbers.size(), (i + 1) * served.size() / numbers.size())
			list.append({"number": numbers[i], "started": true, "zone": share.map(func(a: Dictionary) -> int: return a["id"])})
			for area: Dictionary in share:
				zone_of[area["id"]] = [plant["id"], i]
		units[plant["id"]] = list
		_full_load[plant["id"]] = power.load.get(plant["id"], 0.0)
		# The first sector's plant is running at the start; the others wait for their supply.
		chillers[plant["id"]] = {"state": "ON LINE" if plant["sector"] == 0 else "STOPPED", "remaining": 0.0}
	for area in plan.areas:
		if not UNCOOLED_KINDS.has(area["kind"]):
			temperature[area["id"]] = AMBIENT


## Whether an area's zone is being cooled: its unit started, its climate plant live, the chillers on line.
func cooled(id: int) -> bool:
	if not zone_of.has(id):
		return false
	var plant: int = zone_of[id][0]
	return units[plant][zone_of[id][1]]["started"] and power.live(plant) and chillers[plant]["state"] == "ON LINE"


## Whether a unit's fans turn: started, and its climate plant live.
func fans_running(plant: int, index: int) -> bool:
	return units[plant][index]["started"] and power.live(plant)


func _process(delta: float) -> void:
	_since += delta
	if _since < 1.0:
		return
	step(_since)
	_since = 0.0


## Advances the climate by the given seconds.
func step(seconds: float) -> void:
	var trips_changed := false
	for plant: int in chillers:
		var chiller: Dictionary = chillers[plant]
		if not power.live(plant):
			if chiller["state"] != "STOPPED":
				chiller["state"] = "STOPPED"
				trips_changed = true
		elif chiller["state"] == "STARTING":
			chiller["remaining"] -= seconds
			if chiller["remaining"] <= 0.0:
				chiller["state"] = "ON LINE"
				trips_changed = true
	for id: int in temperature:
		var before: float = temperature[id]
		var now := before
		if cooled(id):
			now = move_toward(before, AMBIENT, COOLING * seconds)
		else:
			var heat := power.drawn(id) / _floor(id) * HEATING * (TRIPPED_HEAT if tripped.has(id) else 1.0)
			now = before + (heat - LOSS * (before - AMBIENT)) * seconds
		temperature[id] = now
		if not tripped.has(id) and now >= TRIP:
			tripped[id] = true
			trips_changed = true
		elif tripped.has(id) and now <= RESET:
			tripped.erase(id)
			trips_changed = true
		elif not tripped.has(id) and before < WARNING and now >= WARNING:
			warned.emit(id, now)
	for id: int in gas.keys():
		if discharging.has(id):
			gas[id] = minf(gas[id] + seconds / DISCHARGE_SECONDS, 1.0)
			if gas[id] >= 1.0:
				discharging.erase(id)
		if purging.has(id) and purge_running(id):
			gas[id] = maxf(gas[id] - seconds / purge_seconds(id), 0.0)
		if gas[id] <= 0.0 and not discharging.has(id):
			gas.erase(id)
			purging.erase(id)
			trips_changed = true
	if trips_changed:
		changed.emit()


## The climate plant of an area's sector.
func plant_of(id: int) -> int:
	for plant: int in units:
		if plan.areas[plant]["sector"] == plan.areas[id]["sector"]:
			return plant
	return -1


## Floods an area with gas: a fire suppression discharge.
func discharge(id: int) -> void:
	gas[id] = gas.get(id, 0.0)
	discharging[id] = true
	changed.emit()


## Seconds to purge an area of a full discharge.
func purge_seconds(id: int) -> float:
	return maxf(PURGE_LEAST, _floor(id) * ROOM_HEIGHT / PURGE_FLOW)


## Whether a purge can draw from the area now: the climate plant live, and the area (its dampers).
func purge_running(id: int) -> bool:
	return power.live(plant_of(id)) and power.live(id)


## Starts the purge of an area. Returns an error message, or "".
func purge(id: int) -> String:
	var name_of: String = plan.areas[id]["designation"]
	if not gas.has(id):
		return "NO GAS DETECTED IN %s." % name_of
	if purging.has(id):
		return "PURGE OF %s ALREADY IN PROGRESS." % name_of
	purging[id] = true
	changed.emit()
	if not power.live(id):
		return "PURGE OF %s HELD: DAMPERS SHUT, AREA HAS NO POWER." % name_of
	return ""


## Carbon dioxide where the player stands, as a share of a full discharge.
func gas_at(point: Vector3) -> float:
	return gas.get(plan.area_at(point), 0.0)


## The detectors' reading in an area, percent.
func co2(id: int) -> float:
	return NORMAL_CO2 + gas.get(id, 0.0) * (FULL_CO2 - NORMAL_CO2)


## Trips an air handling unit, as a fault: it stops until restarted at the environmental terminal.
func fault(plant: int, index: int) -> void:
	units[plant][index]["started"] = false
	faults["%d:%d" % [plant, index]] = true
	_set_load(plant)
	changed.emit()


func faulted(plant: int, index: int) -> bool:
	return faults.has("%d:%d" % [plant, index])


func _floor(id: int) -> float:
	return plan.areas[id]["footprint"].get_area() * pow(AreaLayout.CELL_SIZE, 2.0)


## The temperature where the player stands: that of the area at the point, or AMBIENT.
func temperature_at(point: Vector3) -> float:
	var cell := Vector2i(floori(point.x / AreaLayout.CELL_SIZE), floori(point.z / AreaLayout.CELL_SIZE))
	var level := floori((point.y + 0.5) / BuildingPlan.STOREY_HEIGHT)
	for id: int in temperature:
		var area: Dictionary = plan.areas[id]
		if area["level"] == level and area["footprint"].has_point(cell):
			return temperature[id]
	return AMBIENT


## Starts or stops a unit (by its number) of a climate plant. Returns an error message, or "".
func set_unit(plant: int, number: int, start: bool) -> String:
	var index := -1
	for i in units[plant].size():
		if units[plant][i]["number"] == number:
			index = i
	if index < 0:
		return "NO SUCH UNIT: %d." % number
	var unit: Dictionary = units[plant][index]
	if unit["started"] == start:
		return "UNIT %d ALREADY %s." % [number, "STARTED" if start else "STOPPED"]
	var share: float = _full_load[plant] * (1.0 - IDLE_SHARE) / units[plant].size()
	if start and power.live(plant) and not power.unlimited:
		var serving := plan.plant_serving(plant)
		if power.load_now(serving) + share > power.supply(serving):
			return "INSUFFICIENT SUPPLY TO START UNIT %d: %d KW NEEDED." % [number, share]
	unit["started"] = start
	faults.erase("%d:%d" % [plant, index])
	_set_load(plant)
	changed.emit()
	return ""


## The climate plant's load, from the units started.
func _set_load(plant: int) -> void:
	var started: int = units[plant].filter(func(u: Dictionary) -> bool: return u["started"]).size()
	power.load[plant] = _full_load[plant] * (IDLE_SHARE + (1.0 - IDLE_SHARE) * float(started) / units[plant].size())
	power.changed.emit()


func start_chillers(plant: int) -> String:
	var chiller: Dictionary = chillers[plant]
	if not power.live(plant):
		return "CHILLERS HAVE NO POWER."
	if chiller["state"] != "STOPPED":
		return "CHILLERS %s." % chiller_state(plant)
	chiller["state"] = "STARTING"
	chiller["remaining"] = CHILLER_RUN_UP
	changed.emit()
	return ""


func chiller_state(plant: int) -> String:
	var chiller: Dictionary = chillers[plant]
	if chiller["state"] == "STARTING":
		return "STARTING, %s REMAINING" % PowerSystem._clock(chiller["remaining"])
	return chiller["state"]


## Gives a climate plant's environmental terminal its commands, for its own sector.
func attach_terminal(terminal: Node, plant: int) -> void:
	var interpreter: RefCounted = terminal.interpreter
	interpreter.register("AIR", func(a: Array[String]) -> String: return _air_command(interpreter, a, plant), "AIR [START|STOP UNIT] | AIR UNIT",
		"LIST THE AIR HANDLING UNITS, START OR STOP ONE, OR LIST A UNIT'S ZONE")
	interpreter.register("CHILLERS", func(a: Array[String]) -> String: return _chillers_command(a, plant), "CHILLERS [START]",
		"REPORT THE CHILLERS, OR RESTART THEM")
	interpreter.register("TEMPERATURES", func(_a: Array[String]) -> String: return _temperatures_command(interpreter, plant), "TEMPERATURES",
		"REPORT THE TEMPERATURE OF EVERY AREA OF THE SECTOR")
	interpreter.register("GAS", func(_a: Array[String]) -> String: return _gas_command(interpreter, plant), "GAS",
		"REPORT THE CO2 DETECTED IN EVERY PROTECTED AREA OF THE SECTOR")
	interpreter.register("PURGE", func(a: Array[String]) -> String: return _purge_command(a, plant), "PURGE AREA",
		"PURGE AN AREA OF GAS")


## Every area of the sector a fire suppression plant protects, with its detectors' reading.
func _gas_command(interpreter: RefCounted, plant: int) -> String:
	interpreter.say("AREA                        CO2 %  STATE")
	for area in plan.areas:
		if area["sector"] != plan.areas[plant]["sector"] or not protected(area):
			continue
		var id: int = area["id"]
		var state := "NORMAL"
		if discharging.has(id):
			state = "DISCHARGE"
		elif purging.has(id):
			state = ("PURGING, %s REMAINING" % PowerSystem._clock(gas[id] * purge_seconds(id))) if purge_running(id) else "PURGE HELD: NO POWER"
		elif gas.has(id):
			state = "DANGER"
		interpreter.say("%-26s %6.2f  %s" % [str(area["designation"]).left(26), co2(id), state])
	return ""


## Whether a fire suppression plant protects the area (docs/area_design.md section 8.3).
static func protected(area: Dictionary) -> bool:
	return not BuildingPlan.UNPROTECTED_KINDS.has(area["kind"]) and not area["kind"] in ["plant_room", "goods_lift"]


func _purge_command(arguments: Array[String], plant: int) -> String:
	if arguments.is_empty():
		return "SYNTAX: PURGE AREA"
	var wanted := " ".join(arguments).to_upper()
	var found := plan.areas.filter(func(a: Dictionary) -> bool: return a["designation"] == wanted)
	if found.is_empty():
		return "NO SUCH AREA: %s." % wanted
	var id: int = found[0]["id"]
	if found[0]["sector"] != plan.areas[plant]["sector"]:
		return "%s IS NOT SERVED FROM THIS PLANT." % wanted
	var error := purge(id)
	return error if error != "" else "PURGE OF %s STARTED. %s TO CLEAR." % [wanted, PowerSystem._clock(gas[id] * purge_seconds(id))]


func _air_command(interpreter: RefCounted, arguments: Array[String], plant: int) -> String:
	if arguments.size() == 2 and arguments[0].to_upper() in ["START", "STOP"] and arguments[1].is_valid_int():
		var error := set_unit(plant, arguments[1].to_int(), arguments[0].to_upper() == "START")
		return error if error != "" else "UNIT %s %s." % [arguments[1], "STARTED" if arguments[0].to_upper() == "START" else "STOPPED"]
	if arguments.size() == 1 and arguments[0].is_valid_int():
		for unit: Dictionary in units[plant]:
			if unit["number"] == arguments[0].to_int():
				interpreter.say("UNIT %d ZONE" % unit["number"])
				for id: int in unit["zone"]:
					interpreter.say("  " + plan.areas[id]["designation"])
				return ""
		return "NO SUCH UNIT: %s." % arguments[0]
	if not arguments.is_empty():
		return "SYNTAX: AIR [START|STOP UNIT] | AIR UNIT"
	interpreter.say("UNIT  ZONE       STATE")
	for i in units[plant].size():
		var unit: Dictionary = units[plant][i]
		var state := ("RUNNING" if fans_running(plant, i) else "NO POWER") if unit["started"] else ("TRIPPED" if faulted(plant, i) else "STOPPED")
		interpreter.say("%-5d %-10s %s" % [unit["number"], "%d AREAS" % unit["zone"].size(), state])
	interpreter.say("")
	interpreter.say("CHILLERS   " + chiller_state(plant))
	return ""


func _chillers_command(arguments: Array[String], plant: int) -> String:
	if arguments.is_empty():
		return "CHILLERS " + chiller_state(plant) + "."
	if arguments.size() == 1 and arguments[0].to_upper() == "START":
		var error := start_chillers(plant)
		return error if error != "" else "CHILLERS STARTING. %s TO COME ON LINE." % PowerSystem._clock(CHILLER_RUN_UP)
	return "SYNTAX: CHILLERS [START]"


func _temperatures_command(interpreter: RefCounted, plant: int) -> String:
	interpreter.say("AREA                       TEMP  STATE")
	for id: int in temperature:
		if plan.areas[id]["sector"] != plan.areas[plant]["sector"]:
			continue
		var state := "TRIPPED" if tripped.has(id) else ("WARNING" if temperature[id] >= WARNING else ("COOLED" if cooled(id) else "UNCOOLED"))
		interpreter.say("%-26s %3d C  %s" % [str(plan.areas[id]["designation"]).left(26), roundi(temperature[id]), state])
	return ""


## What has changed since generation, for the saved session.
func to_save() -> Dictionary:
	var started := {}
	for plant: int in units:
		started[plant] = units[plant].map(func(u: Dictionary) -> bool: return u["started"])
	return {"temperature": temperature.duplicate(), "tripped": tripped.keys(), "started": started, "chillers": chillers.duplicate(true),
		"gas": gas.duplicate(), "discharging": discharging.keys(), "purging": purging.keys(), "faults": faults.keys()}


func from_save(data: Dictionary) -> void:
	for id: int in data.get("temperature", {}):
		if temperature.has(id):
			temperature[id] = data["temperature"][id]
	for id: int in data.get("tripped", []):
		tripped[id] = true
	for plant: int in data.get("started", {}):
		if units.has(plant):
			for i in mini(units[plant].size(), data["started"][plant].size()):
				units[plant][i]["started"] = data["started"][plant][i]
			_set_load(plant)
	for plant: int in data.get("chillers", {}):
		if chillers.has(plant):
			chillers[plant] = data["chillers"][plant]
	gas = data.get("gas", {}).duplicate()
	for id: int in data.get("discharging", []):
		discharging[id] = true
	for id: int in data.get("purging", []):
		purging[id] = true
	for key: String in data.get("faults", []):
		faults[key] = true
	changed.emit()
