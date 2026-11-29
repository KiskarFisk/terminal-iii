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
## Kinds of area with a terminal of their own, and the identifier the terminal answers to.
const TERMINAL_PREFIX := {"control_room": "BASE", "plant_room": "POWER", "climate_plant": "ENVIRON",
	"transmission_room": "TRANS", "index_room": "INDEX", "media_vault": "MEDIA", "media_handling": "DUPL"}
const LOCATE_LIMIT := 20

signal transfer_ended(transfer: Dictionary)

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
		_contents[identifier] = ArchiveNames.fill(hash([plan.seed_value, identifier]), terminals[identifier]["capacity"],
			STORAGE_FILL if terminals[identifier]["storage"] else OTHER_FILL, terminals[identifier]["serial"])
	return _contents[identifier]


## Whether the network reaches a terminal: its area and the transmission room serving it are live.
func reachable(identifier: String) -> bool:
	var area: int = terminals[identifier]["area"]
	return power.live(area) and power.live(_serving[area])


## Why the network does not reach a terminal, or "" if it does: the terminal itself is dead, or the
## transmission room serving it has no power.
func unreachable(identifier: String) -> String:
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
	for identifier in [from, to]:
		var error := unreachable(identifier)
		if error != "":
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
	_transfer_count += 1
	transfers.append({"file": file, "size": size, "from": from, "to": to, "move": move, "done": 0.0, "number": _transfer_count})
	return ""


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
		if not reachable(transfer["from"]) or not reachable(transfer["to"]):
			transfers.erase(transfer)
			transfer["broken"] = true
			transfer_ended.emit(transfer)
			continue
		transfer["done"] = minf(transfer["done"] + NETWORK_RATE * delta, transfer["size"])
		if transfer["done"] < transfer["size"]:
			continue
		transfers.erase(transfer)
		_files(transfer["to"])["names"].append(transfer["file"])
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
	if target != here and unreachable(target) != "":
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
	return "TRANSFER %d STARTED: %s, ESTIMATED %s." % [transfer["number"], format_size(transfer["size"]), format_duration(transfer["size"] / float(NETWORK_RATE))]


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
		say.call("%d %s %s %s TO %s" % [transfer["number"], "MOVE" if transfer["move"] else "COPY", transfer["file"], transfer["from"], transfer["to"]])
		say.call("  %d%% OF %s, %s REMAINING" % [floori(100.0 * transfer["done"] / transfer["size"]), format_size(transfer["size"]),
			format_duration((transfer["size"] - transfer["done"]) / NETWORK_RATE)])
	return ""


func _locate_command(say: Callable, arguments: Array[String], exact: bool) -> String:
	if arguments.size() != 1:
		return "SYNTAX: LOCATE PATTERN"
	var index_rooms := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "index_room")
	if not index_rooms.any(func(a: Dictionary) -> bool: return power.live(a["id"])):
		return "INDEX UNAVAILABLE."
	say.call("SEARCHING INDEX FOR %s" % arguments[0].to_upper())
	_searches.append({"pattern": arguments[0].to_upper(), "exact": exact, "say": say, "left": terminals.keys(), "found": 0})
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
