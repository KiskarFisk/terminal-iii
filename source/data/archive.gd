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
const STORAGE_FILL := Vector2(0.90, 0.99)
const OTHER_FILL := Vector2(0.0, 0.3)
## Effective rates, bytes per second: the network is the bottleneck of every network transfer.
const NETWORK_RATE := 5 * KB
## A transfer between a terminal and a disk pack mounted at it runs at the drive's rate.
const DISK_RATE := 500 * KB
const PACK_CAPACITY := 100 * MB
## Decryption at the duplication station is slow: bytes per second.
const DECRYPT_RATE := 250
const KEY_SIZE := Vector2i(24 * KB, 96 * KB)
## Kinds of area with a terminal of their own, and the identifier the terminal answers to.
const TERMINAL_PREFIX := {"control_room": "BASE", "plant_room": "POWER", "climate_plant": "ENVIRON",
	"transmission_room": "TRANS", "index_room": "INDEX", "media_vault": "MEDIA", "media_handling": "DUPL"}
const LOCATE_LIMIT := 20

signal transfer_ended(transfer: Dictionary)
## A lock was released at the base terminal: {"kind": "door", "doorway": index} or {"kind": "unit", "number"}.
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
## Locks (design specification section 2.2): serial -> {"kind": "door", "doorway": index} or
## {"kind": "unit", "number": n}, with "released" once run at the base terminal. Every locked door
## and every generating unit has a serial on a plate; each locked door and stopped unit has a file,
## encrypted, on some storage terminal, its name partly scrambled but carrying the serial.
var locks := {}
var door_serials := {}
var unit_serials := {}
## Identifier -> [[name, size], ...]: lock files added to a terminal's generated files.
var _planted := {}
## Disk packs: identifier -> {"area": home area id, "position": Vector3 in that area, "location":
## "HOME", "CARRIED" or the identifier of the terminal it is mounted at}.
var packs := {}
## The player's inventory (an object with add(item) -> bool, remove(item) and items), set by main.
var inventory: Object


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
	_add_packs()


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
		var where: String = storage[rng.randi_range(0, storage.size() - 1)]
		_planted.get_or_add(where, []).append(["%s.S%05d.ENC" % [scrambled, serial], rng.randi_range(KEY_SIZE.x, KEY_SIZE.y)])


func _add_packs() -> void:
	for area in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "media_handling"):
		for prop in AreaLayout.for_area(plan, area, area["level"]).props:
			if prop["kind"] == "disk_pack":
				var identifier := "P%02d" % (packs.size() + 1)
				packs[identifier] = {"area": area["id"], "position": prop["position"], "location": "HOME"}
				terminals[identifier] = {"area": -1, "capacity": PACK_CAPACITY, "storage": false, "pack": true, "serial": 1500 + packs.size()}


## The identifier of the terminal in an area of one of the kinds with a terminal: its prefix, and
## the area's number where there are several of its kind.
static func identifier_for(area: Dictionary) -> String:
	var number: String = area["designation"].get_slice(" ", area["designation"].get_slice_count(" ") - 1)
	return TERMINAL_PREFIX[area["kind"]] + (number if number.is_valid_int() else "")


func names(identifier: String) -> PackedStringArray:
	return _files(identifier)["names"]


func used(identifier: String) -> int:
	var sum := 0
	for size in _files(identifier)["sizes"]:
		sum += size
	for transfer in transfers:
		if transfer["to"] == identifier:
			sum += transfer["size"]
	return sum


func size_of(identifier: String, file: String) -> int:
	var index := names(identifier).find(file)
	return _files(identifier)["sizes"][index] if index >= 0 else -1


func _files(identifier: String) -> Dictionary:
	if not _contents.has(identifier):
		var entry: Dictionary = terminals[identifier]
		var fill := Vector2.ZERO if entry.get("pack", false) else (STORAGE_FILL if entry["storage"] else OTHER_FILL)
		_contents[identifier] = ArchiveNames.fill(hash([plan.seed_value, identifier]), entry["capacity"], fill, entry["serial"])
		for planted: Array in _planted.get(identifier, []):
			_contents[identifier]["names"].append(planted[0])
			_contents[identifier]["sizes"].append(planted[1])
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
	if not power.live(area):
		return "TERMINAL %s NOT RESPONDING." % identifier
	if not power.live(_serving[area]):
		return "NO NETWORK TO %s: %s HAS NO POWER." % [identifier, plan.areas[_serving[area]]["designation"]]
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
	for identifier in [from, to]:
		var error := unreachable(identifier)
		if local and is_pack(identifier):
			continue
		if local and not power.live(terminals[identifier]["area"]):
			return "TERMINAL %s NOT RESPONDING." % identifier
		if not local and error != "":
			return error
	var size := size_of(from, file)
	if size < 0:
		return "FILE NOT FOUND ON %s: %s." % [from, file]
	if transfers.any(func(t: Dictionary) -> bool: return t["file"] == file and t["from"] == from):
		return "FILE IN USE: %s." % file
	if names(to).has(file):
		return "FILE ALREADY EXISTS ON %s: %s." % [to, file]
	if used(to) + size > terminals[to]["capacity"]:
		return "INSUFFICIENT SPACE ON %s: %s NEEDED, %s FREE." % [to, format_size(size), format_size(terminals[to]["capacity"] - used(to))]
	_begin({"file": file, "size": size, "from": from, "to": to, "move": move, "local": local,
		"rate": DISK_RATE if local else NETWORK_RATE, "host": host(from) if local else ""})
	return ""


func _begin(transfer: Dictionary) -> void:
	_transfer_count += 1
	transfer["number"] = _transfer_count
	transfer["done"] = 0.0
	transfers.append(transfer)


## Whether a running transfer still has what it needs: a local one, its terminal's power and its
## pack still mounted there; a network one, both ends reachable.
func _connected(transfer: Dictionary) -> bool:
	if transfer["local"]:
		var at: String = transfer["host"]
		return power.live(terminals[at]["area"]) and host(transfer["from"]) == at and host(transfer["to"]) == at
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
	return "SERIAL %05d RELEASED: %s." % [serial, "UNIT %d RELEASED FOR SERVICE" % lock["number"] if lock["kind"] == "unit" else "DOOR UNLOCKED"]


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
	_files(identifier)["names"].remove_at(index)
	_files(identifier)["sizes"].remove_at(index)
	return ""


func _process(delta: float) -> void:
	_search(SEARCH_BUDGET_MSEC)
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
		_files(transfer["to"])["names"].append(transfer.get("output", transfer["file"]))
		_files(transfer["to"])["sizes"].append(transfer["size"])
		if transfer["move"]:
			var index := names(transfer["from"]).find(transfer["file"])
			_files(transfer["from"])["names"].remove_at(index)
			_files(transfer["from"])["sizes"].remove_at(index)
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
		"COPY A FILE BETWEEN TERMINALS OVER THE NETWORK")
	interpreter.register("MOVE", func(a: Array[String]) -> String: return _transfer_command(a, true), "MOVE FILE SOURCE DESTINATION",
		"MOVE A FILE BETWEEN TERMINALS OVER THE NETWORK")
	interpreter.register("DELETE", func(a: Array[String]) -> String: return _delete_command(a, identifier), "DELETE FILE [TERMINAL]",
		"DELETE A FILE FROM THIS OR ANOTHER TERMINAL")
	interpreter.register("TRANSFERS", func(_a: Array[String]) -> String: return _transfers_command(say), "TRANSFERS",
		"LIST THE TRANSFERS IN PROGRESS")
	var prefix := identifier.rstrip("0123456789")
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
			say.call("%-44s %8s" % [listed[i], format_size(sizes[i])])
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


func _transfers_command(say: Callable) -> String:
	if transfers.is_empty():
		return "NO TRANSFERS IN PROGRESS."
	for transfer in transfers:
		if transfer.get("decrypt", false):
			say.call("%d DECRYPT %s ON %s" % [transfer["number"], transfer["file"], transfer["from"]])
		else:
			say.call("%d %s %s %s TO %s" % [transfer["number"], "MOVE" if transfer["move"] else "COPY", transfer["file"], transfer["from"], transfer["to"]])
		say.call("  %d%% OF %s, %s REMAINING" % [floori(100.0 * transfer["done"] / transfer["size"]), format_size(transfer["size"]),
			format_duration((transfer["size"] - transfer["done"]) / transfer["rate"])])
	return ""


func _locate_command(say: Callable, arguments: Array[String], exact: bool) -> String:
	if arguments.size() != 1:
		return "SYNTAX: LOCATE PATTERN"
	var index_rooms := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "index_room")
	if not index_rooms.any(func(a: Dictionary) -> bool: return power.live(a["id"])):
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
