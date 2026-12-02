class_name Archive
extends Node
## The archive's data and its movement (design specification sections 2.2.1 to 2.2.4).
##
## Every file exists from the start, on one terminal, determined by the seed. A storage terminal in
## the storage halls is 90 to 99 % full of its 500 MB; the other terminals hold far less. Files are
## generated for a terminal the first time anything looks at it, always alike for the same seed.
##
## Transfers between terminals run over the building's switched network at its real rate. A
## transfer needs power, for its whole duration, at its source and destination areas and at the
## transmission room serving each of them (the nearest); losing any of these breaks it, and a broken
## transfer is lost: it must be started again.

const KB := 1024
const MB := 1024 * 1024
const STORAGE_CAPACITY := 500 * MB
const OTHER_CAPACITY := 100 * MB
## Up to 98.5 %, so the lock and text files planted on top still leave a terminal within 99 %.
const STORAGE_FILL := Vector2(0.90, 0.985)
const OTHER_FILL := Vector2(0.0, 0.3)
## Effective rates, bytes per second: the network is the bottleneck of every network transfer.
const NETWORK_RATE := 5 * KB
## A transfer between a terminal and a disk pack mounted at it runs at the drive's rate.
const DISK_RATE := 500 * KB
## A physical line patched at the frames: 230.4 kbit/s wideband (design specification section 2.2.4).
const LINE_RATE := 26 * KB
const PACK_CAPACITY := 100 * MB
## Decryption at the duplication station is slow: bytes per second.
const DECRYPT_RATE := 250
const KEY_SIZE := Vector2i(24 * KB, 96 * KB)
## Kinds of area with a terminal of their own, and the identifier the terminal answers to.
const TERMINAL_PREFIX := {"control_room": "BASE", "plant_room": "POWER", "climate_plant": "ENVIRON",
	"transmission_room": "TRANS", "index_room": "INDEX", "media_vault": "MEDIA", "media_handling": "DUPL"}
const LOCATE_LIMIT := 20
## The programs of the application terminals (design specification section 4.2): the code each
## records against a file it has processed, its rate in bytes per second, and the word for it.
const PROGRAMS := {"CONVERT": {"code": "C", "rate": 40 * KB, "word": "CONVERTED"},
	"SORT": {"code": "S", "rate": 20 * KB, "word": "SORTED"},
	"VERIFY": {"code": "V", "rate": 60 * KB, "word": "VERIFIED"},
	"REDACT": {"code": "R", "rate": 15 * KB, "word": "REDACTED"}}
## The outgoing line at a transmission terminal: 9 600 bit/s, 960 bytes/s.
const OUTGOING_RATE := 960
## Work orders (section 2.2): one arrives every 40 minutes of play; each asks for a series of a
## size the outgoing line can carry in an hour or two, sometimes processed first.
const ORDER_INTERVAL := 2400.0
const ORDER_SIZE := Vector2i(200 * KB, 4 * MB)

signal transfer_ended(transfer: Dictionary)
## A lock was released at the base terminal: {"kind": "door", "doorway": index}, {"kind": "gate", "area": id}
## or {"kind": "unit", "number"}.
signal lock_released(lock: Dictionary)

var plan: BuildingPlan
var power: PowerSystem
## Identifier -> {"area": id, "capacity": bytes, "storage": bool}.
var terminals := {}
## Identifier -> {"names": PackedStringArray, "sizes": PackedInt64Array}, generated on first use.
var _contents := {}
## Running transfers: {"file", "size", "from", "to", "move", "done", "number"}.
var transfers: Array[Dictionary] = []
var _transfer_count := 0
## Area id -> id of the transmission room serving it.
var _serving := {}
## Identifier -> the interpreter of that terminal while it is built, for reporting transfers.
var _interpreters := {}
## Index searches in progress (LOCATE).
var _searches: Array[Dictionary] = []
const SEARCH_BUDGET_MSEC := 4
## The only files in the archive held as text, readable with TYPE: name -> lines. Each is planted on
## one storage terminal chosen by the seed. Every other file is coded records.
const TEXT_FILES := {
	"RIB.KF.LOG": [
		"KF: I'm home!",
		"Rib: Yipeee >~<",
		"KF: What're you up to rn :3",
		"Rib: ahh nothing much actuallyyy",
		"Rib: I was just working on my philosophy paper a bit agoo",
		"Rib: might play games or something in a bit :0",
		"KF: I have some free time, wanna play something together? :3c",
		"Rib: I thought you'd never ask :3",
		"Rib: Sure",
		"KF: Hehehe",
	],
}
## Locks (design specification section 2.2): serial -> {"kind": "door", "doorway": index},
## {"kind": "gate", "area": id} or {"kind": "unit", "number": n}, with "released" once run at the
## base terminal. Every locked door and gate and every generating unit has a serial on a plate; each
## locked door and gate and stopped unit has a file, encrypted, on some storage terminal, its name
## partly scrambled but carrying the serial. The file is in the lock's own sector or one before it
## (a gate counting as the sector before it), so it can always be reached without passing the lock.
var locks := {}
var door_serials := {}
var unit_serials := {}
## Sector gate id -> its lock's serial, for the gates locked.
var gate_serials := {}
## Identifier -> [[name, size], ...]: lock files added to a terminal's generated files.
var _planted := {}
## Disk packs: identifier -> {"area": home area id, "position": Vector3 in that area, "location":
## "HOME", "CARRIED" or the identifier of the terminal it is mounted at}.
var packs := {}
## The player's inventory (an object with add(item) -> bool, remove(item) and items), set by main.
var inventory: Object
## Application terminals: identifier -> program; area id -> its terminals' identifiers in order.
var programs := {}
var application_terminals := {}
## Seconds of play, the clock of work orders.
var play_time := 0.0
## Work orders: {"number", "arrived", "series", "files", "steps", "done"}.
var orders: Array[Dictionary] = []
var completed_orders := 0
var _next_order := 0.0
## File name -> the processing (steps) of each copy of it transmitted out of the building.
var transmitted := {}
## Terminals whose files have changed since generation, which the saved session keeps in full.
var _dirty := {}


func _init(building_plan: BuildingPlan, power_system: PowerSystem) -> void:
	plan = building_plan
	power = power_system
	name = "Archive"
	transfer_ended.connect(_report)
	for area in plan.areas:
		if area["kind"] == "storage_set":
			for terminal in AreaLayout.for_area(plan, area, area["level"]).storage_terminals:
				terminals["S%04d" % terminal["number"]] = {"area": area["id"], "capacity": STORAGE_CAPACITY, "storage": true, "serial": terminal["number"], "hall": terminal["hall"]}
		elif TERMINAL_PREFIX.has(area["kind"]):
			terminals[identifier_for(area)] = {"area": area["id"], "capacity": OTHER_CAPACITY, "storage": false, "serial": 1000 + area["id"]}
	var rooms := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "transmission_room")
	for area in plan.areas:
		var nearest: Dictionary = rooms[0]
		for room: Dictionary in rooms:
			if BuildingPlan.separation(area, room) < BuildingPlan.separation(area, nearest):
				nearest = room
		_serving[area["id"]] = nearest["id"]
	_add_locks()
	_add_text_files()
	_add_packs()
	_add_application_terminals()
	lines = Lines.new(plan, terminals)
	# The first work order is waiting when the game begins; the rest arrive every ORDER_INTERVAL.
	_new_order()
	_next_order = ORDER_INTERVAL


func _add_locks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, "locks"])
	var storage := terminals.keys().filter(func(id: String) -> bool: return terminals[id]["storage"])
	var serial_for := func() -> int:
		var serial := rng.randi_range(10000, 99999)
		while locks.has(serial):
			serial = rng.randi_range(10000, 99999)
		return serial
	for index in plan.doorways.size():
		if plan.doorways[index]["locked"]:
			var serial: int = serial_for.call()
			door_serials[index] = serial
			locks[serial] = {"kind": "door", "doorway": index, "released": false}
	for gate in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "sector_gate" and a["locked"]):
		var serial: int = serial_for.call()
		gate_serials[gate["id"]] = serial
		locks[serial] = {"kind": "gate", "area": gate["id"], "released": false}
	for unit in power.units:
		var serial: int = serial_for.call()
		unit_serials[unit["number"]] = serial
		locks[serial] = {"kind": "unit", "number": unit["number"], "released": unit["released"]}
	for serial: int in locks:
		if locks[serial]["released"]:
			continue
		var scrambled := char(rng.randi_range(65, 90))
		for i in 7:
			var code := rng.randi_range(0, 35)
			scrambled += char(48 + code) if code < 10 else char(55 + code)
		var latest := _lock_sector(locks[serial])
		var allowed := storage.filter(func(id: String) -> bool: return plan.areas[terminals[id]["area"]]["sector"] <= latest)
		var where: String = allowed[rng.randi_range(0, allowed.size() - 1)]
		_planted.get_or_add(where, []).append(["%s.S%05d.ENC" % [scrambled, serial], rng.randi_range(KEY_SIZE.x, KEY_SIZE.y)])


## The sector a lock belongs to: a door's, a gate's first (the one before it), a unit's plant room's.
func _lock_sector(lock: Dictionary) -> int:
	match lock["kind"]:
		"door":
			return plan.areas[plan.doorways[lock["doorway"]]["a"]]["sector"]
		"gate":
			return plan.areas[lock["area"]]["sectors"].min()
	for target in power.units:
		if target["number"] == lock["number"]:
			return plan.areas[target["plant"]]["sector"]
	return 0


func _add_text_files() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, "text files"])
	var storage := terminals.keys().filter(func(id: String) -> bool: return terminals[id]["storage"])
	for file: String in TEXT_FILES:
		var size := 0
		for line: String in TEXT_FILES[file]:
			size += line.length() + 1
		_planted.get_or_add(storage[rng.randi_range(0, storage.size() - 1)], []).append([file, size])


func _add_packs() -> void:
	for area in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "media_handling"):
		for prop in AreaLayout.for_area(plan, area, area["level"]).props:
			if prop["kind"] == "disk_pack":
				var identifier := "P%02d" % (packs.size() + 1)
				packs[identifier] = {"area": area["id"], "position": prop["position"], "location": "HOME"}
				terminals[identifier] = {"area": -1, "capacity": PACK_CAPACITY, "storage": false, "pack": true, "serial": 1500 + packs.size()}


## The identifier of the terminal in an area of one of the kinds with a terminal: its prefix, and
## the area's number in its sector, with the sector's letter (TRANSA2), where it has one.
static func identifier_for(area: Dictionary) -> String:
	var number: String = area["designation"].get_slice(" ", area["designation"].get_slice_count(" ") - 1)
	return TERMINAL_PREFIX[area["kind"]] + (number if number.right(-1).is_valid_int() else "")


func names(identifier: String) -> PackedStringArray:
	return _files(identifier)["names"]


func used(identifier: String) -> int:
	var sum := 0
	for size in _files(identifier)["sizes"]:
		sum += size
	for transfer in transfers:
		if transfer["to"] == identifier and not transfer.get("in_place", false):
			sum += transfer["size"]
	return sum


func size_of(identifier: String, file: String) -> int:
	var index := names(identifier).find(file)
	return _files(identifier)["sizes"][index] if index >= 0 else -1


## The processing a file has been through, as program codes in order ("SV": sorted, then verified).
func steps_of(identifier: String, file: String) -> String:
	var index := names(identifier).find(file)
	return _files(identifier)["steps"][index] if index >= 0 else ""


func _add_file(identifier: String, file: String, size: int, steps: String) -> void:
	_dirty[identifier] = true
	var files := _files(identifier)
	files["names"].append(file)
	files["sizes"].append(size)
	files["steps"].append(steps)


func _remove_file(identifier: String, file: String) -> void:
	_dirty[identifier] = true
	var files := _files(identifier)
	var index: int = files["names"].find(file)
	files["names"].remove_at(index)
	files["sizes"].remove_at(index)
	files["steps"].remove_at(index)


# --- Index ledgers (docs/area_design.md section 11.2) ------------------------
#
# The printed index: every series held when the session began (a file's name without its last
# qualifier), with the one terminal holding it and its number of files, in alphabetical order,
# bound in LEDGER_VOLUMES volumes. Printed from the files as generated, not as they are now, so a
# file moved since is still listed where it was. Printed once, on a worker thread, when the index
# room is first built: it reads every terminal's files, about a second's work.

const LEDGER_VOLUMES := AreaLayout.LEDGER_VOLUMES
const LEDGER_LINES := 40

## [[series, terminal, files], ...] once printed.
var ledger: Array = []
var _ledger_task := -1
## Whether the task has been waited for, as every task must be once.
var _ledger_done := false


## Starts printing the ledgers, if not begun. What the worker reads is copied here first.
func print_ledger() -> void:
	if _ledger_task >= 0:
		return
	var sources := []
	for identifier: String in terminals:
		var entry: Dictionary = terminals[identifier]
		if entry.get("pack", false):
			continue
		var planted := []
		for file: Array in _planted.get(identifier, []):
			planted.append(file[0])
		sources.append([identifier, hash([plan.seed_value, identifier]), entry["capacity"], _fill_range(entry), entry["serial"], planted])
	_ledger_task = WorkerThreadPool.add_task(func() -> void: ledger = _printed(sources))


static func _printed(sources: Array) -> Array:
	var lines := []
	for source: Array in sources:
		var names: Array = Array(ArchiveNames.fill(source[1], source[2], source[3], source[4])["names"]) + source[5]
		var counts := {}
		for name: String in names:
			var series := name.substr(0, name.rfind("."))
			counts[series] = counts.get(series, 0) + 1
		for series: String in counts:
			lines.append([series, source[0], counts[series]])
	lines.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return lines


func ledger_ready() -> bool:
	if not _ledger_done and _ledger_task >= 0 and WorkerThreadPool.is_task_completed(_ledger_task):
		WorkerThreadPool.wait_for_task_completion(_ledger_task)
		_ledger_done = true
	return _ledger_done


## The lines of one volume (from 0), the ledger split evenly between the volumes.
func ledger_volume(volume: int) -> Array:
	var per := ceili(ledger.size() / float(LEDGER_VOLUMES))
	return ledger.slice(volume * per, (volume + 1) * per)


## A volume's range, as on the board above the shelf: its first and last series, by their first
## two qualifiers (COURT.CIRC28 - FIN.ARGUSMAR).
func ledger_range(volume: int) -> String:
	var lines := ledger_volume(volume)
	if lines.is_empty():
		return ""
	var short := func(series: String) -> String: return ".".join(series.split(".").slice(0, 2))
	return "%s - %s" % [short.call(lines.front()[0]), short.call(lines.back()[0])]


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _ledger_task >= 0 and not _ledger_done:
		WorkerThreadPool.wait_for_task_completion(_ledger_task)


func _fill_range(entry: Dictionary) -> Vector2:
	return Vector2.ZERO if entry.get("pack", false) else (STORAGE_FILL if entry["storage"] else OTHER_FILL)


func _files(identifier: String) -> Dictionary:
	if not _contents.has(identifier):
		var entry: Dictionary = terminals[identifier]
		_contents[identifier] = ArchiveNames.fill(hash([plan.seed_value, identifier]), entry["capacity"], _fill_range(entry), entry["serial"])
		var steps := PackedStringArray()
		steps.resize(_contents[identifier]["names"].size())
		_contents[identifier]["steps"] = steps
		for planted: Array in _planted.get(identifier, []):
			_add_file(identifier, planted[0], planted[1], "")
	return _contents[identifier]


func is_pack(identifier: String) -> bool:
	return terminals[identifier].get("pack", false)


## The terminal a file store answers through: itself, or for a disk pack the terminal it is mounted
## at ("" when not mounted).
func host(identifier: String) -> String:
	if not is_pack(identifier):
		return identifier
	var location: String = packs[identifier]["location"]
	return location if terminals.has(location) else ""


## The physical lines and the jumpers at the frames (docs/area_design.md section 12.2).
var lines: Lines


## Whether an area's equipment is shut down on thermal protection (set by the building, from the
## climate; unset, never).
var overheated := Callable()


func _overheated(area: int) -> bool:
	return overheated.is_valid() and overheated.call(area)


## Whether an area's equipment works: powered, and not shut down by heat.
func _working(area: int) -> bool:
	return power.live(area) and not _overheated(area)


## Whether a terminal works: its circuit (a storage terminal's hall's) live, and its area not shut
## down by heat.
func _terminal_working(identifier: String) -> bool:
	return power.live(PowerSystem.terminal_circuit(terminals[identifier])) and not _overheated(terminals[identifier]["area"])


## Whether the network reaches a terminal: its area and the transmission room serving it are live.
func reachable(identifier: String) -> bool:
	return unreachable(identifier) == ""


## Why the network does not reach a terminal, or "" if it does: the terminal itself is dead, or the
## transmission room serving it has no power. A disk pack answers through the terminal it is
## mounted at.
func unreachable(identifier: String) -> String:
	if is_pack(identifier):
		return "PACK %s NOT MOUNTED." % identifier if host(identifier) == "" else unreachable(host(identifier))
	var area: int = terminals[identifier]["area"]
	if not power.live(PowerSystem.terminal_circuit(terminals[identifier])):
		return "TERMINAL %s NOT RESPONDING." % identifier
	if _overheated(area):
		return "TERMINAL %s SHUT DOWN: OVERHEATED." % identifier
	if not power.live(_serving[area]):
		return "NO NETWORK TO %s: %s HAS NO POWER." % [identifier, plan.areas[_serving[area]]["designation"]]
	if _overheated(_serving[area]):
		return "NO NETWORK TO %s: %s OVERHEATED." % [identifier, plan.areas[_serving[area]]["designation"]]
	return ""


## Starts a transfer. Returns an error message, or "".
func start_transfer(file: String, from: String, to: String, move: bool) -> String:
	for identifier in [from, to]:
		if not terminals.has(identifier):
			return "NO SUCH TERMINAL: %s." % identifier
	if from == to:
		return "SOURCE AND DESTINATION ARE THE SAME TERMINAL."
	# Between a terminal and a pack mounted at it the transfer is local, at the drive's rate, and
	# needs only that terminal's power; otherwise it crosses the network.
	var local := host(from) != "" and host(from) == host(to)
	# Two terminals patched end to end, the route powered: over the line instead.
	if not local and lines.connected(from, to) and line_fault(from, to) == "":
		var line_size := size_of(from, file)
		var refused := _transfer_refused(file, from, to, line_size)
		if refused != "":
			return refused
		_begin({"file": file, "size": line_size, "from": from, "to": to, "move": move, "local": false, "steps": steps_of(from, file),
			"rate": LINE_RATE, "host": "", "line": true, "route": lines.route(from, to)})
		return ""
	for identifier in [from, to]:
		var error := unreachable(identifier)
		if local and is_pack(identifier):
			continue
		if local and not _terminal_working(identifier):
			return "TERMINAL %s NOT RESPONDING." % identifier
		if not local and error != "":
			return error
	var size := size_of(from, file)
	var refused := _transfer_refused(file, from, to, size)
	if refused != "":
		return refused
	_begin({"file": file, "size": size, "from": from, "to": to, "move": move, "local": local, "steps": steps_of(from, file),
		"rate": DISK_RATE if local else NETWORK_RATE, "host": host(from) if local else ""})
	return ""


## Why a file cannot be sent from one terminal to another, whatever the path, or "".
func _transfer_refused(file: String, from: String, to: String, size: int) -> String:
	if size < 0:
		return "FILE NOT FOUND ON %s: %s." % [from, file]
	if transfers.any(func(t: Dictionary) -> bool: return t["file"] == file and t["from"] == from):
		return "FILE IN USE: %s." % file
	if names(to).has(file):
		return "FILE ALREADY EXISTS ON %s: %s." % [to, file]
	if used(to) + size > terminals[to]["capacity"]:
		return "INSUFFICIENT SPACE ON %s: %s NEEDED, %s FREE." % [to, format_size(size), format_size(terminals[to]["capacity"] - used(to))]
	return ""


## Why a line between two terminals cannot carry a transfer, or "": an end not working, or an
## area of its route without power.
func line_fault(a: String, b: String) -> String:
	for identifier in [a, b]:
		var area: int = terminals[identifier]["area"]
		if not power.live(PowerSystem.terminal_circuit(terminals[identifier])):
			return "TERMINAL %s NOT RESPONDING." % identifier
		if _overheated(area):
			return "TERMINAL %s SHUT DOWN: OVERHEATED." % identifier
	for id: int in lines.route(a, b):
		if not power.live(id):
			return "LINE ROUTE BROKEN: %s HAS NO POWER." % plan.areas[id]["designation"]
	return ""


func _begin(transfer: Dictionary) -> void:
	_transfer_count += 1
	transfer["number"] = _transfer_count
	transfer["done"] = 0.0
	transfers.append(transfer)


## Whether a running transfer still has what it needs: a local one, its terminal's power and its
## pack still mounted there; a network one, both ends reachable.
func _connected(transfer: Dictionary) -> bool:
	if transfer.get("line", false):
		return lines.connected(transfer["from"], transfer["to"]) and line_fault(transfer["from"], transfer["to"]) == ""
	if transfer["local"]:
		var at: String = transfer["host"]
		return _terminal_working(at) and host(transfer["from"]) == at and host(transfer["to"]) == at
	return reachable(transfer["from"]) and reachable(transfer["to"])


## Decrypts a lock file held on this duplication station, writing the key beside it. Slow: at
## DECRYPT_RATE, and broken like any transfer if the station loses power.
func start_decryption(file: String, here: String) -> String:
	if not file.ends_with(".ENC"):
		return "NOT AN ENCRYPTED FILE: %s." % file
	var size := size_of(here, file)
	if size < 0:
		return "FILE NOT FOUND ON %s: %s. COPY IT HERE FIRST." % [here, file]
	var output := file.trim_suffix(".ENC") + ".KEY"
	if names(here).has(output) or transfers.any(func(t: Dictionary) -> bool: return t.get("output") == output):
		return "ALREADY DECRYPTED: %s." % output
	if used(here) + size > terminals[here]["capacity"]:
		return "INSUFFICIENT SPACE ON %s." % here
	_begin({"file": file, "size": size, "from": here, "to": here, "move": false, "local": true,
		"rate": DECRYPT_RATE, "host": here, "output": output, "decrypt": true})
	return ""


## Runs a decrypted key at the base terminal: the lock with its serial is released.
func release(file: String, here: String) -> String:
	if size_of(here, file) < 0:
		return "FILE NOT FOUND ON %s: %s." % [here, file]
	var qualifiers := file.split(".")
	if not file.ends_with(".KEY") or qualifiers.size() != 3 or not qualifiers[1].trim_prefix("S").is_valid_int():
		return "NOT A DECRYPTED KEY: %s." % file
	var serial := qualifiers[1].trim_prefix("S").to_int()
	if not locks.has(serial):
		return "NO LOCK WITH SERIAL %05d." % serial
	var lock: Dictionary = locks[serial]
	if lock["released"]:
		return "SERIAL %05d ALREADY RELEASED." % serial
	lock["released"] = true
	if lock["kind"] == "unit":
		power.release(lock["number"])
	lock_released.emit(lock)
	return "SERIAL %05d RELEASED: %s." % [serial, {"unit": "UNIT %d RELEASED FOR SERVICE" % lock.get("number", 0), "gate": "GATE UNLOCKED"}.get(lock["kind"], "DOOR UNLOCKED")]


## Mounts the first disk pack carried at this terminal (one pack per terminal).
func mount(here: String) -> String:
	if packs.keys().any(func(p: String) -> bool: return packs[p]["location"] == here):
		return "DRIVE OCCUPIED. UNMOUNT FIRST."
	var carried := packs.keys().filter(func(p: String) -> bool: return packs[p]["location"] == "CARRIED")
	if carried.is_empty():
		return "NO DISK PACK CARRIED."
	var pack: String = carried[0]
	inventory.remove(pack)
	packs[pack]["location"] = here
	return "PACK %s MOUNTED ON %s." % [pack, here]


func unmount(here: String) -> String:
	var mounted := packs.keys().filter(func(p: String) -> bool: return packs[p]["location"] == here)
	if mounted.is_empty():
		return "NO PACK MOUNTED."
	if not inventory.add(mounted[0]):
		return "NO ROOM TO CARRY THE PACK."
	packs[mounted[0]]["location"] = "CARRIED"
	return "PACK %s UNMOUNTED." % mounted[0]


## Takes a pack from where it lies into the inventory, if there is room.
func pick_up(pack: String) -> bool:
	if packs[pack]["location"] != "HOME" or not inventory.add(pack):
		return false
	packs[pack]["location"] = "CARRIED"
	return true


## Lays a carried pack down where the player fell (design specification section 2.4): it lies there,
## in that area on that level, to be picked up again.
func drop(pack: String, area: int, level: int, position: Vector3) -> void:
	packs[pack].merge({"area": area, "level": level, "position": position, "location": "HOME"}, true)
	if inventory != null:
		inventory.remove(pack)


## Deletes a file: over the network, or (local) at the terminal itself, which needs only its own power.
func delete(identifier: String, file: String, local := false) -> String:
	if not terminals.has(identifier):
		return "NO SUCH TERMINAL: %s." % identifier
	if not local and unreachable(identifier) != "":
		return unreachable(identifier)
	var index := names(identifier).find(file)
	if index < 0:
		return "FILE NOT FOUND ON %s: %s." % [identifier, file]
	if transfers.any(func(t: Dictionary) -> bool: return t["file"] == file and t["from"] == identifier):
		return "FILE IN USE: %s." % file
	_remove_file(identifier, file)
	return ""


func _process(delta: float) -> void:
	_search(SEARCH_BUDGET_MSEC)
	play_time += delta
	while play_time >= _next_order:
		_new_order()
		_next_order += ORDER_INTERVAL
	for transfer in transfers.duplicate():
		if not _connected(transfer):
			transfers.erase(transfer)
			transfer["broken"] = true
			transfer_ended.emit(transfer)
			continue
		transfer["done"] = minf(transfer["done"] + transfer["rate"] * delta, transfer["size"])
		if transfer["done"] < transfer["size"]:
			continue
		transfers.erase(transfer)
		if transfer.has("process"):
			var index := names(transfer["to"]).find(transfer["file"])
			_files(transfer["to"])["steps"][index] += transfer["process"]
			_dirty[transfer["to"]] = true
		elif transfer.get("transmit", false):
			transmitted.get_or_add(transfer["file"], []).append(steps_of(transfer["from"], transfer["file"]))
			_check_orders()
		else:
			_add_file(transfer["to"], transfer.get("output", transfer["file"]), transfer["size"], "" if transfer.has("output") else transfer["steps"])
			if transfer["move"]:
				_remove_file(transfer["from"], transfer["file"])
		transfer_ended.emit(transfer)


static func format_size(bytes: int) -> String:
	return "%d KB" % ceili(bytes / float(KB)) if bytes < 10 * MB else "%d MB" % roundi(bytes / float(MB))


static func format_duration(seconds: float) -> String:
	var whole := ceili(seconds)
	return "%02d:%02d:%02d" % [whole / 3600, (whole / 60) % 60, whole % 60]


## Gives a terminal the archive's commands. LOCATE is at the base terminal (which names the area,
## and the hall in the storage set) and the index terminal (which names the terminal); both need
## the index room powered.
func attach_terminal(terminal: Node, identifier: String) -> void:
	var interpreter: RefCounted = terminal.interpreter
	for previous: String in _interpreters.keys():
		if _interpreters[previous] == interpreter:
			_interpreters.erase(previous)
	_interpreters[identifier] = interpreter
	var say := func(text: String) -> void: interpreter.say(text)
	interpreter.register("DIR", func(a: Array[String]) -> String: return _dir(say, identifier, a), "DIR [TERMINAL] [SERIES OR PATTERN]",
		"LIST THE SERIES ON THIS OR ANOTHER TERMINAL, THE FILES OF ONE SERIES, OR THE FILES MATCHING A PATTERN")
	interpreter.register("COPY", func(a: Array[String]) -> String: return _transfer_command(a, false), "COPY FILE SOURCE DESTINATION",
		"COPY A FILE BETWEEN TERMINALS, BY A PATCHED LINE OR THE NETWORK")
	interpreter.register("MOVE", func(a: Array[String]) -> String: return _transfer_command(a, true), "MOVE FILE SOURCE DESTINATION",
		"MOVE A FILE BETWEEN TERMINALS, BY A PATCHED LINE OR THE NETWORK")
	interpreter.register("DELETE", func(a: Array[String]) -> String: return _delete_command(a, identifier), "DELETE FILE [TERMINAL]",
		"DELETE A FILE FROM THIS OR ANOTHER TERMINAL")
	interpreter.register("TYPE", func(a: Array[String]) -> String: return _type_command(say, a, identifier), "TYPE FILE",
		"DISPLAY A TEXT FILE HELD ON THIS TERMINAL")
	interpreter.register("TRANSFERS", func(_a: Array[String]) -> String: return _transfers_command(say), "TRANSFERS",
		"LIST THE TRANSFERS IN PROGRESS")
	interpreter.register("ROUTE", func(a: Array[String]) -> String: return _route_command(say, a), "ROUTE TERMINAL TERMINAL",
		"TRACE THE LINE BETWEEN TWO TERMINALS: ITS FRAMES, ITS JUMPERS AND THE POWER ALONG ITS ROUTE")
	# The kind's prefix: without the number, and without the sector's letter before it.
	var prefix := identifier.rstrip("0123456789")
	if not TERMINAL_PREFIX.values().has(prefix) and prefix != "APPL":
		prefix = prefix.left(-1)
	if prefix in ["BASE", "INDEX"]:
		interpreter.register("LOCATE", func(a: Array[String]) -> String: return _locate_command(say, a, prefix == "INDEX"), "LOCATE PATTERN",
			"FIND WHERE FILES ARE HELD; * AND ? MATCH ANY CHARACTERS")
	interpreter.register("MOUNT", func(_a: Array[String]) -> String: return mount(identifier), "MOUNT",
		"MOUNT A CARRIED DISK PACK ON THIS TERMINAL")
	interpreter.register("UNMOUNT", func(_a: Array[String]) -> String: return unmount(identifier), "UNMOUNT",
		"UNMOUNT THE DISK PACK FROM THIS TERMINAL AND CARRY IT")
	if prefix == "DUPL":
		interpreter.register("DECRYPT", func(a: Array[String]) -> String: return _decrypt_command(a, identifier), "DECRYPT FILE",
			"DECRYPT A LOCK FILE HELD ON THIS STATION, WRITING ITS KEY")
	if prefix == "BASE":
		interpreter.register("RELEASE", func(a: Array[String]) -> String: return release(a[0].to_upper(), identifier) if a.size() == 1 else "SYNTAX: RELEASE FILE",
			"RELEASE FILE", "RUN A DECRYPTED KEY HELD ON THIS TERMINAL, RELEASING THE LOCK WITH ITS SERIAL")
	if prefix == "APPL":
		var program: String = programs[identifier]
		terminal.reassign(identifier, ["APPLICATION TERMINAL " + identifier, "PROGRAM " + program, "", "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""])
		interpreter.register(program, func(a: Array[String]) -> String: return _program_command(a, identifier), program + " FILE",
			"RUN A FILE HELD ON THIS TERMINAL THROUGH %s; IT IS MARKED %s" % [program, PROGRAMS[program]["word"]])
	if prefix == "TRANS":
		interpreter.register("TRANSMIT", func(a: Array[String]) -> String: return _transmit_command(a, identifier), "TRANSMIT FILE",
			"SEND A FILE HELD ON THIS TERMINAL OUT OF THE BUILDING, AT 960 BYTES PER SECOND")
	if prefix == "BASE":
		interpreter.register("ORDERS", func(_a: Array[String]) -> String: return _orders_command(say), "ORDERS", "LIST OUTSTANDING WORK ORDERS")
	else:
		interpreter.register("ORDERS", func(_a: Array[String]) -> String: return "WORK ORDERS ARE ISSUED AT THE BASE TERMINAL.", "ORDERS", "LIST OUTSTANDING WORK ORDERS")
	if prefix in ["BASE", "INDEX"]:
		interpreter.register("APPLICATIONS", func(_a: Array[String]) -> String: return _applications_command(say), "APPLICATIONS",
			"LIST THE APPLICATION TERMINALS, THEIR PROGRAMS AND WHERE THEY ARE")
	interpreter.register("STATUS", func(_a: Array[String]) -> String: return _status_command(say, interpreter), "STATUS", "REPORT TERMINAL STATUS")


## Without a pattern, lists the terminal's series (a file's series is its name without the last
## qualifier, the part number) with their files and sizes; given a series, its files; given a
## pattern with * or ?, every matching file.
func _dir(say: Callable, here: String, arguments: Array[String]) -> String:
	var target := here
	var pattern := ""
	for argument in arguments:
		if terminals.has(argument.to_upper()):
			target = argument.to_upper()
		else:
			pattern = argument.to_upper()
	if host(target) != here and unreachable(target) != "":
		return unreachable(target)
	var listed := names(target)
	var sizes: PackedInt64Array = _files(target)["sizes"]
	var capacity: int = terminals[target]["capacity"]
	var footer := "%s USED OF %s, %s FREE." % [format_size(used(target)), format_size(capacity), format_size(capacity - used(target))]
	if pattern == "":
		var order: Array[String] = []
		var counts := {}
		var totals := {}
		for i in listed.size():
			var series := series_of(listed[i])
			if not counts.has(series):
				order.append(series)
				counts[series] = 0
				totals[series] = 0
			counts[series] += 1
			totals[series] += sizes[i]
		say.call("SERIES ON %s" % target)
		for series in order:
			say.call("%-38s %4d FILES %8s" % [series, counts[series], format_size(totals[series])])
		say.call("%d SERIES, %d FILES. %s" % [order.size(), listed.size(), footer])
		return ""
	var wildcard := pattern.contains("*") or pattern.contains("?")
	var count := 0
	say.call("FILES ON %s" % target)
	for i in listed.size():
		if listed[i].match(pattern) if wildcard else series_of(listed[i]) == pattern:
			say.call("%-44s %8s %s" % [listed[i], format_size(sizes[i]), _files(target)["steps"][i]])
			count += 1
	if count == 0:
		return "NO SERIES OR FILES MATCH %s ON %s." % [pattern, target]
	say.call("%d FILES. %s" % [count, footer])
	return ""


## A file's series: its name without the last qualifier.
static func series_of(file: String) -> String:
	return file.left(file.rfind("."))


func _transfer_command(arguments: Array[String], move: bool) -> String:
	if arguments.size() != 3:
		return "SYNTAX: %s FILE SOURCE DESTINATION" % ("MOVE" if move else "COPY")
	var file := arguments[0].to_upper()
	var error := start_transfer(file, arguments[1].to_upper(), arguments[2].to_upper(), move)
	if error != "":
		return error
	var transfer: Dictionary = transfers.back()
	return "TRANSFER %d STARTED: %s, ESTIMATED %s." % [transfer["number"], format_size(transfer["size"]), format_duration(transfer["size"] / float(transfer["rate"]))]


func _delete_command(arguments: Array[String], here: String) -> String:
	if arguments.is_empty() or arguments.size() > 2:
		return "SYNTAX: DELETE FILE [TERMINAL]"
	var target := arguments[1].to_upper() if arguments.size() == 2 else here
	var error := delete(target, arguments[0].to_upper(), target == here)
	return error if error != "" else "DELETED %s FROM %s." % [arguments[0].to_upper(), target]


func _type_command(say: Callable, arguments: Array[String], here: String) -> String:
	if arguments.size() != 1:
		return "SYNTAX: TYPE FILE"
	var file := arguments[0].to_upper()
	if not names(here).has(file):
		return "FILE NOT FOUND ON %s: %s." % [here, file]
	if not TEXT_FILES.has(file):
		return "FILE IS NOT IN DISPLAY CODE."
	for line: String in TEXT_FILES[file]:
		say.call(line)
	return ""


func _transfers_command(say: Callable) -> String:
	if transfers.is_empty():
		return "NO TRANSFERS IN PROGRESS."
	for transfer in transfers:
		if transfer.has("process"):
			say.call("%d JOB %s ON %s, MARKING %s" % [transfer["number"], transfer["file"], transfer["from"], transfer["process"]])
		elif transfer.get("transmit", false):
			say.call("%d TRANSMIT %s FROM %s" % [transfer["number"], transfer["file"], transfer["from"]])
		elif transfer.get("decrypt", false):
			say.call("%d DECRYPT %s ON %s" % [transfer["number"], transfer["file"], transfer["from"]])
		else:
			say.call("%d %s %s %s TO %s %s" % [transfer["number"], "MOVE" if transfer["move"] else "COPY", transfer["file"], transfer["from"], transfer["to"],
				"BY LINE" if transfer.get("line", false) else ("LOCAL" if transfer.get("local", false) else "BY NETWORK")])
		say.call("  %d%% OF %s, %s REMAINING" % [floori(100.0 * transfer["done"] / transfer["size"]), format_size(transfer["size"]),
			format_duration((transfer["size"] - transfer["done"]) / transfer["rate"])])
	return ""


## The line between two terminals: each frame on the way with the jumpers it needs, and whether
## they are in; whether it is patched end to end; and every area of its route with its power.
func _route_command(say: Callable, arguments: Array[String]) -> String:
	if arguments.size() != 2:
		return "SYNTAX: ROUTE TERMINAL TERMINAL"
	var a := arguments[0].to_upper()
	var b := arguments[1].to_upper()
	for identifier in [a, b]:
		if not lines.home.has(identifier):
			return "NO LINE TO %s." % identifier
	if a == b:
		return "SOURCE AND DESTINATION ARE THE SAME TERMINAL."
	var chain := lines.frames_between(a, b)
	if chain.is_empty():
		return "NO TIE JOINS THE FRAMES OF %s AND %s." % [a, b]
	say.call("LINE %s TO %s" % [a, b])
	for i in chain.size():
		var vault: int = chain[i]
		var from := a if i == 0 else lines.tie_block(vault, chain[i - 1])
		var to := b if i == chain.size() - 1 else lines.tie_block(vault, chain[i + 1])
		var patched: bool = lines.jumpers[vault].get(from, "") == to
		say.call("FRAME %-4s %s TO %s  %s" % [lines.frame_name(vault), from, to, "PATCHED" if patched else "NOT PATCHED"])
	say.call("PATCHED END TO END. TRANSFERS RUN BY LINE." if lines.connected(a, b) else "NOT PATCHED END TO END. TRANSFERS RUN BY NETWORK.")
	say.call("")
	say.call("ROUTE")
	for id: int in lines.route(a, b):
		say.call("  %-26s %s" % [str(plan.areas[id]["designation"]).left(26), "LIVE" if power.live(id) else "NO POWER"])
	return ""


func _locate_command(say: Callable, arguments: Array[String], exact: bool) -> String:
	if arguments.size() != 1:
		return "SYNTAX: LOCATE PATTERN"
	var index_rooms := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "index_room")
	if not index_rooms.any(func(a: Dictionary) -> bool: return _working(a["id"])):
		return "INDEX UNAVAILABLE."
	say.call("SEARCHING INDEX FOR %s" % arguments[0].to_upper())
	_searches.append({"pattern": arguments[0].to_upper(), "exact": exact, "say": say, "left": terminals.keys().filter(func(id: String) -> bool: return not is_pack(id)), "found": 0})
	return ""


## Searches the index a little each frame, within a time budget, reporting matches as found: the
## whole catalogue is far too large to search at once.
func _search(budget_msec: int) -> void:
	var deadline := Time.get_ticks_msec() + budget_msec
	while not _searches.is_empty() and Time.get_ticks_msec() < deadline:
		var search: Dictionary = _searches[0]
		var say: Callable = search["say"]
		if search["left"].is_empty() or search["found"] >= LOCATE_LIMIT:
			say.call("NO FILES MATCH." if search["found"] == 0 else ("FIRST %d SHOWN. NARROW THE PATTERN." % LOCATE_LIMIT if search["found"] >= LOCATE_LIMIT else "%d FOUND." % search["found"]))
			_searches.pop_front()
			continue
		var identifier: String = search["left"].pop_front()
		var where: Dictionary = terminals[identifier]
		var place: String = identifier if search["exact"] else plan.areas[where["area"]]["designation"] + (", HALL %d" % where["hall"] if where["storage"] else "")
		for file in names(identifier):
			if file.match(search["pattern"]) and search["found"] < LOCATE_LIMIT:
				say.call("%-44s %s" % [file, place])
				search["found"] += 1


## Reports the end of a transfer on every terminal built at present.
func _report(transfer: Dictionary) -> void:
	var text := "TRANSFER %d %s: %s." % [transfer["number"], "BROKEN, RESTART IT" if transfer.get("broken", false) else "COMPLETE", transfer["file"]]
	for identifier: String in _interpreters.keys():
		var interpreter: RefCounted = _interpreters[identifier]
		if is_instance_valid(interpreter.console):
			interpreter.say(text)
		else:
			_interpreters.erase(identifier)


func _decrypt_command(arguments: Array[String], here: String) -> String:
	if arguments.size() != 1:
		return "SYNTAX: DECRYPT FILE"
	var error := start_decryption(arguments[0].to_upper(), here)
	if error != "":
		return error
	var transfer: Dictionary = transfers.back()
	return "DECRYPTION %d STARTED: %s, ESTIMATED %s." % [transfer["number"], format_size(transfer["size"]), format_duration(transfer["size"] / float(DECRYPT_RATE))]


# --- Application terminals, transmission and work orders -------------------------------------

## Every office corridor area's application terminals, numbered across the building; their programs
## dealt out in a seeded order, so that each program runs somewhere where there are terminals enough.
func _add_application_terminals() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, "applications"])
	var identifiers: Array[String] = []
	for area in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "office_corridors"):
		application_terminals[area["id"]] = []
		for prop in AreaLayout.for_area(plan, area, area["level"]).props:
			if prop.get("designation") == "APPLICATION TERMINAL":
				var identifier := "APPL%d" % (identifiers.size() + 1)
				identifiers.append(identifier)
				application_terminals[area["id"]].append(identifier)
				terminals[identifier] = {"area": area["id"], "capacity": OTHER_CAPACITY, "storage": false, "serial": 1200 + identifiers.size()}
	var shuffled := identifiers.duplicate()
	for i in range(shuffled.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: String = shuffled[i]
		shuffled[i] = shuffled[j]
		shuffled[j] = swap
	var names_of_programs := PROGRAMS.keys()
	for i in shuffled.size():
		programs[shuffled[i]] = names_of_programs[i % names_of_programs.size()]


## Runs a file held on an application terminal through its program, in place, at its rate.
func start_processing(file: String, here: String) -> String:
	var program: Dictionary = PROGRAMS[programs[here]]
	if size_of(here, file) < 0:
		return "FILE NOT FOUND ON %s: %s. COPY IT HERE FIRST." % [here, file]
	if transfers.any(func(t: Dictionary) -> bool: return t["file"] == file and (t["from"] == here or t["to"] == here)):
		return "FILE IN USE: %s." % file
	if steps_of(here, file).contains(program["code"]):
		return "ALREADY %s: %s." % [program["word"], file]
	_begin({"file": file, "size": size_of(here, file), "from": here, "to": here, "move": false, "local": true,
		"rate": program["rate"], "host": here, "process": program["code"], "in_place": true})
	return ""


## Sends a file held on a transmission terminal out of the building over its outgoing line.
func start_transmission(file: String, here: String) -> String:
	if size_of(here, file) < 0:
		return "FILE NOT FOUND ON %s: %s. COPY IT HERE FIRST." % [here, file]
	if transfers.any(func(t: Dictionary) -> bool: return t["file"] == file and (t["from"] == here or t["to"] == here)):
		return "FILE IN USE: %s." % file
	_begin({"file": file, "size": size_of(here, file), "from": here, "to": here, "move": false, "local": true,
		"rate": OUTGOING_RATE, "host": here, "transmit": true, "in_place": true})
	return ""


## A new work order: a run of consecutive parts of a series on some storage terminal, of a size the
## outgoing line can carry, to be transmitted after none to three programs, in a given order.
func _new_order() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, "order", orders.size()])
	var storage := terminals.keys().filter(func(id: String) -> bool: return terminals[id]["storage"])
	var chosen := ""
	var files: Array[String] = []
	# ponytail: gives up after 200 tries and the order is lost; never seen, as almost any series has a run.
	for attempt in 200:
		var identifier: String = storage[rng.randi_range(0, storage.size() - 1)]
		var held := names(identifier)
		var start := rng.randi_range(0, held.size() - 1)
		var series := series_of(held[start])
		var run: Array[String] = []
		var total := 0
		for i in range(start, held.size()):
			if series_of(held[i]) != series or total + size_of(identifier, held[i]) > ORDER_SIZE.y:
				break
			run.append(held[i])
			total += size_of(identifier, held[i])
			if total >= ORDER_SIZE.x and rng.randf() < 0.3:
				break
		if total >= ORDER_SIZE.x:
			chosen = series
			files = run
			break
	if chosen == "":
		return
	var codes := ["C", "S", "V", "R"]
	var roll := rng.randf()
	var count := 0 if roll < 0.3 else (1 if roll < 0.65 else (2 if roll < 0.9 else 3))
	var steps := ""
	for i in count:
		steps += codes.pop_at(rng.randi_range(0, codes.size() - 1))
	orders.append({"number": orders.size() + 1, "arrived": _next_order, "series": chosen, "files": files, "steps": steps, "done": false})


## An order is complete when every file of its series has been transmitted with exactly the
## processing it asks for, in its order.
func _check_orders() -> void:
	for order in orders:
		if order["done"]:
			continue
		if order["files"].all(func(file: String) -> bool: return transmitted.get(file, []).has(order["steps"])):
			order["done"] = true
			completed_orders += 1
			for identifier: String in _interpreters.keys():
				if is_instance_valid(_interpreters[identifier].console):
					_interpreters[identifier].say("WORK ORDER %04d COMPLETE." % order["number"])


func _program_command(arguments: Array[String], here: String) -> String:
	if arguments.size() != 1:
		return "SYNTAX: %s FILE" % programs[here]
	var error := start_processing(arguments[0].to_upper(), here)
	if error != "":
		return error
	var transfer: Dictionary = transfers.back()
	return "JOB %d STARTED: %s, ESTIMATED %s." % [transfer["number"], format_size(transfer["size"]), format_duration(transfer["size"] / float(transfer["rate"]))]


func _transmit_command(arguments: Array[String], here: String) -> String:
	if arguments.size() != 1:
		return "SYNTAX: TRANSMIT FILE"
	var error := start_transmission(arguments[0].to_upper(), here)
	if error != "":
		return error
	var transfer: Dictionary = transfers.back()
	return "TRANSMISSION %d STARTED: %s, ESTIMATED %s." % [transfer["number"], format_size(transfer["size"]), format_duration(transfer["size"] / float(OUTGOING_RATE))]


## The outstanding orders, oldest first, each with its time of arrival, what it asks for and how many
## of its files have gone out as asked.
func _orders_command(say: Callable) -> String:
	var outstanding := orders.filter(func(o: Dictionary) -> bool: return not o["done"])
	if outstanding.is_empty():
		return "NO WORK ORDERS OUTSTANDING."
	for order: Dictionary in outstanding:
		var sent: int = order["files"].filter(func(file: String) -> bool: return transmitted.get(file, []).has(order["steps"])).size()
		var size := 0
		for file: String in order["files"]:
			size += _order_file_size(file)
		say.call("ORDER %04d  ARRIVED %s" % [order["number"], format_duration(order["arrived"])])
		say.call("  TRANSMIT SERIES " + order["series"])
		say.call("  PARTS %s TO %s" % [order["files"].front().get_slice(".", order["files"].front().get_slice_count(".") - 1), order["files"].back().get_slice(".", order["files"].back().get_slice_count(".") - 1)])
		say.call("  " + (_steps_words(order["steps"]) if order["steps"] != "" else "AS HELD"))
		say.call("  %d OF %d FILES SENT, %s IN ALL" % [sent, order["files"].size(), format_size(size)])
	say.call("%d OUTSTANDING. TIME NOW %s." % [outstanding.size(), format_duration(play_time)])
	return ""


func _order_file_size(file: String) -> int:
	for identifier: String in _contents:
		var size := size_of(identifier, file)
		if size >= 0:
			return size
	return 0


## "SORTED, THEN VERIFIED" from "SV".
func _steps_words(steps: String) -> String:
	var words: Array[String] = []
	for code in steps:
		for program: String in PROGRAMS:
			if PROGRAMS[program]["code"] == code:
				words.append(PROGRAMS[program]["word"])
	return ", THEN ".join(words)


func _status_command(say: Callable, interpreter: RefCounted) -> String:
	say.call("TERMINAL           " + interpreter.console.designation)
	say.call("TIME ONLINE        " + format_duration(interpreter.console.elapsed_seconds))
	say.call("ORDERS COMPLETED   %d" % completed_orders)
	say.call("ORDERS OUTSTANDING %d" % orders.filter(func(o: Dictionary) -> bool: return not o["done"]).size())
	return ""


func _applications_command(say: Callable) -> String:
	for identifier: String in programs:
		say.call("%-6s %-8s %s" % [identifier, programs[identifier], plan.areas[terminals[identifier]["area"]]["designation"]])
	return ""


# --- The saved session ------------------------------------------------------------------------

## What has changed since generation: the files of every terminal changed, transfers and jobs in
## progress, work, released locks and where the disk packs are.
func to_save() -> Dictionary:
	var changed := {}
	for identifier: String in _dirty:
		changed[identifier] = _contents[identifier]
	var released := locks.keys().filter(func(serial: int) -> bool: return locks[serial]["released"])
	var where := {}
	var dropped := {}
	for pack: String in packs:
		where[pack] = packs[pack]["location"]
		if packs[pack].has("level"):
			dropped[pack] = [packs[pack]["area"], packs[pack]["level"], packs[pack]["position"]]
	return {"files": changed, "transfers": transfers.duplicate(true), "transfer_count": _transfer_count,
		"play_time": play_time, "orders": orders.duplicate(true), "completed": completed_orders, "next_order": _next_order,
		"transmitted": transmitted.duplicate(true), "released": released, "packs": where, "dropped": dropped,
		"inventory": inventory.items.duplicate() if inventory != null else [], "jumpers": lines.to_save()}


func from_save(data: Dictionary) -> void:
	lines.from_save(data.get("jumpers", {}))
	for identifier: String in data["files"]:
		if terminals.has(identifier):
			_contents[identifier] = data["files"][identifier]
			_dirty[identifier] = true
	transfers.assign(data["transfers"])
	_transfer_count = data["transfer_count"]
	play_time = data["play_time"]
	orders.assign(data["orders"])
	completed_orders = data["completed"]
	_next_order = data["next_order"]
	transmitted = data["transmitted"]
	for serial: int in data["released"]:
		if locks.has(serial) and not locks[serial]["released"]:
			locks[serial]["released"] = true
			lock_released.emit(locks[serial])
	for pack: String in data["packs"]:
		if packs.has(pack):
			packs[pack]["location"] = data["packs"][pack]
	for pack: String in data.get("dropped", {}):
		if packs.has(pack):
			var at: Array = data["dropped"][pack]
			packs[pack].merge({"area": at[0], "level": at[1], "position": at[2]}, true)
	if inventory != null:
		for item: String in data["inventory"]:
			if item != "":
				inventory.add(item)
