extends SceneTree
## Verifies the archive: the same files for the same seed, storage terminals 90 to 99 % full,
## every name a valid data set name and unique, transfers that take as long as the network rate
## says, move and copy, a full destination refused, and a transfer broken by a power loss.
## Run: godot --headless --path . -s res://tests/archive_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	for seed_value in range(3):
		_verify_seed(seed_value)
	await _verify_ledger()
	print("ARCHIVE TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


## The index ledgers: every series held at the start, on its one terminal with its count, the lock
## files among them, in order; as printed, not as moved since; split into the volumes, each read
## from a contents page.
func _verify_ledger() -> void:
	var plan := BuildingPlan.generate(0)
	var archive := Archive.new(plan, PowerSystem.new(plan))
	var storage: String = archive.terminals.keys().filter(func(id: String) -> bool: return archive.terminals[id]["storage"])[0]
	var first: String = archive.names(storage)[0]
	var series := first.substr(0, first.rfind("."))
	var count := Array(archive.names(storage)).filter(func(n: String) -> bool: return n.begins_with(series + ".")).size()
	# Moved before the ledger is printed: it is still printed where it began.
	var elsewhere: String = archive.terminals.keys().filter(func(id: String) -> bool: return archive.terminals[id]["storage"])[1]
	archive._remove_file(storage, first)
	archive._add_file(elsewhere, first, 1024, "")
	archive.print_ledger()
	while not archive.ledger_ready():
		await process_frame
	var ledger := archive.ledger
	_verify(ledger.any(func(l: Array) -> bool: return l == [series, storage, count]), "ledger lists %s on %s, %d files, as at the start" % [series, storage, count])
	var sorted := true
	for i in range(1, ledger.size()):
		sorted = sorted and ledger[i - 1][0] <= ledger[i][0]
	_verify(sorted, "ledger in alphabetical order")
	_verify(ledger.any(func(l: Array) -> bool: return str(l[0]).contains(".S") and archive.locks.has(str(l[0]).get_slice(".", 1).trim_prefix("S").to_int())), "lock files listed")
	var total := 0
	for volume in Archive.LEDGER_VOLUMES:
		var lines := archive.ledger_volume(volume)
		total += lines.size()
		var pages := LedgerView.pages_of(lines, volume)
		_verify(pages[0][0] == "CONTENTS" and pages.size() - 1 == ceili(lines.size() / float(Archive.LEDGER_LINES)), "volume %d has its contents page and pages" % (volume + 1))
	_verify(total == ledger.size(), "every line in a volume")
	archive.free()


func _verify_seed(seed_value: int) -> void:
	var label := "seed %d" % seed_value
	var plan := BuildingPlan.generate(seed_value)
	var power := PowerSystem.new(plan)
	var archive := Archive.new(plan, power)
	var again := Archive.new(plan, power)
	var started := Time.get_ticks_msec()
	var seen := {}
	var qualifier_rule := RegEx.create_from_string("^[A-Z][A-Z0-9]{0,7}$")
	var file_count := 0
	for identifier: String in archive.terminals:
		var entry: Dictionary = archive.terminals[identifier]
		var fill := archive.used(identifier) / float(entry["capacity"])
		if entry["storage"]:
			_verify(fill >= 0.89 and fill <= 0.99, label + ": %s %d %% full" % [identifier, roundi(fill * 100)])
		else:
			_verify(fill <= 0.3, label + ": %s holds little" % identifier)
		_verify(archive.names(identifier) == again.names(identifier), label + ": %s alike on repetition" % identifier)
		for file in archive.names(identifier):
			file_count += 1
			_verify(not seen.has(file), label + ": %s unique" % file)
			seen[file] = true
			_verify(file.length() <= 44 and file.split(".").size() >= 3, label + ": %s a data set name" % file)
			for qualifier in file.split("."):
				_verify(qualifier_rule.search(qualifier) != null, label + ": qualifier %s of %s" % [qualifier, file])
	print("%s: %d terminals, %d files, generated in %d ms" % [label, archive.terminals.size(), file_count, Time.get_ticks_msec() - started])

	# Power everything, then copy and move a file from a storage terminal to the base terminal.
	for unit in power.units:
		power.bring_on_line(unit["number"])
	for id: int in power.closed:
		power.closed[id] = true
	var source := "S0001"
	var file := archive.names(source)[0]
	var size := archive.size_of(source, file)
	_verify(archive.start_transfer(file, source, "BASE", false) == "", label + ": copy starts")
	archive._process(size / float(Archive.NETWORK_RATE) * 0.5)
	_verify(not archive.names("BASE").has(file), label + ": not there at half time")
	archive._process(size / float(Archive.NETWORK_RATE) * 0.5 + 0.01)
	_verify(archive.names("BASE").has(file) and archive.names(source).has(file), label + ": copied, and still at the source")
	_verify(archive.start_transfer(file, source, "BASE", false) != "", label + ": a second copy refused")
	_verify(archive.delete("BASE", file) == "", label + ": deleted from the base terminal")
	_verify(archive.start_transfer(file, source, "BASE", true) == "", label + ": move starts")
	archive._process(size / float(Archive.NETWORK_RATE) + 0.01)
	_verify(archive.names("BASE").has(file) and not archive.names(source).has(file), label + ": moved")

	# LOCATE at the index terminal finds a file's exact terminal, a little each frame.
	var lines: Array[String] = []
	var say := func(text: String) -> void: lines.append(text)
	var wanted := archive.names("S0005")[3]
	_verify(archive._locate_command(say, [wanted], true) == "", label + ": search starts")
	for i in 2000:
		archive._search(50)
		if archive._searches.is_empty():
			break
	_verify(lines.any(func(l: String) -> bool: return l.begins_with(wanted) and l.ends_with("S0005")), label + ": LOCATE finds %s on S0005" % wanted)

	# Every locked door and stopped unit has a serial and an encrypted file carrying it. Copy one to
	# the duplication station, decrypt it (slowly), copy the key to the base terminal and run it.
	var duplication: String = archive.terminals.keys().filter(func(id: String) -> bool: return id.begins_with("DUPL"))[0]
	# Every locked gate has a lock, and every lock file lies where it can be reached without passing
	# the lock: in its own sector or one before it; the duplication station in the first sector.
	for gate in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "sector_gate" and a["locked"]):
		_verify(archive.gate_serials.has(gate["id"]), label + ": %s has a lock" % gate["designation"])
	for identifier: String in archive._planted:
		for planted: Array in archive._planted[identifier]:
			if planted[0].ends_with(".ENC"):
				var lock: Dictionary = archive.locks[planted[0].get_slice(".", 1).trim_prefix("S").to_int()]
				_verify(plan.areas[archive.terminals[identifier]["area"]]["sector"] <= archive._lock_sector(lock), label + ": %s reachable before its lock" % planted[0])
	_verify(plan.areas[archive.terminals[duplication]["area"]]["sector"] == 0, label + ": a duplication station in the first sector")
	var serial: int = archive.locks.keys().filter(func(s: int) -> bool: return not archive.locks[s]["released"])[0]
	var holder := ""
	var encrypted := ""
	for identifier: String in archive._planted:
		for planted: Array in archive._planted[identifier]:
			if planted[0].contains("S%05d" % serial):
				holder = identifier
				encrypted = planted[0]
	_verify(archive.names(holder).has(encrypted), label + ": lock file %s on %s" % [encrypted, holder])
	var key_size := archive.size_of(holder, encrypted)
	_verify(archive.start_transfer(encrypted, holder, duplication, false) == "", label + ": lock file copied to the duplication station")
	archive._process(key_size / float(Archive.NETWORK_RATE) + 0.01)
	_verify(archive.start_decryption(encrypted, duplication) == "", label + ": decryption starts")
	archive._process(key_size / float(Archive.DECRYPT_RATE) * 0.9)
	var key := encrypted.trim_suffix(".ENC") + ".KEY"
	_verify(not archive.names(duplication).has(key), label + ": decryption slow")
	archive._process(key_size / float(Archive.DECRYPT_RATE) * 0.1 + 0.01)
	_verify(archive.names(duplication).has(key), label + ": key written")
	_verify(archive.start_transfer(key, duplication, "BASE", false) == "", label + ": key copied to the base terminal")
	archive._process(key_size / float(Archive.NETWORK_RATE) + 0.01)
	var released := []
	archive.lock_released.connect(func(lock: Dictionary) -> void: released.append(lock))
	_verify(archive.release(key, "BASE").begins_with("SERIAL"), label + ": key run at the base terminal")
	_verify(archive.locks[serial]["released"] and released.size() == 1, label + ": lock released")
	if archive.locks[serial]["kind"] == "unit":
		_verify(power.unit(archive.locks[serial]["number"])["released"], label + ": unit released for service")

	# A disk pack: taken, mounted at the base terminal, written at the drive's rate, unmounted.
	var inventory := Inventory.new()
	archive.inventory = inventory
	var pack: String = archive.packs.keys()[0]
	_verify(archive.pick_up(pack) and inventory.items.has(pack), label + ": pack taken")
	_verify(archive.mount("BASE").begins_with("PACK"), label + ": pack mounted")
	var on_base := archive.names("BASE")[0]
	var base_size := archive.size_of("BASE", on_base)
	_verify(archive.start_transfer(on_base, "BASE", pack, false) == "", label + ": copy to the pack starts")
	archive._process(base_size / float(Archive.DISK_RATE) + 0.01)
	_verify(archive.names(pack).has(on_base), label + ": copied at the drive's rate")
	_verify(archive.unmount("BASE").begins_with("PACK") and inventory.items.has(pack), label + ": pack unmounted and carried")
	inventory.free()

	# Work orders: the first arrives at once and the next 40 minutes on. Complete the first: each
	# ordered through the programs it asks for, in order, then out over a transmission terminal.
	archive._process(0.0)
	_verify(archive.orders.size() == 1, label + ": the first order arrives at the start")
	var order: Dictionary = archive.orders[0]
	_verify(not order["files"].is_empty() and order["arrived"] == 0.0, label + ": the order names a series, arriving at the start")
	var transmission: String = archive.terminals.keys().filter(func(id: String) -> bool: return id.begins_with("TRANS"))[0]
	for ordered: String in order["files"]:
		var at: String = archive.terminals.keys().filter(func(id: String) -> bool: return archive.names(id).has(ordered))[0]
		var route: Array[String] = []
		for code in order["steps"]:
			route.append(archive.programs.keys().filter(func(id: String) -> bool: return Archive.PROGRAMS[archive.programs[id]]["code"] == code)[0])
		route.append(transmission)
		for stop in route:
			if stop != at:
				_verify(archive.start_transfer(ordered, at, stop, false) == "", label + ": %s to %s" % [ordered, stop])
				_settle(archive)
				at = stop
			if stop == transmission:
				_verify(archive.start_transmission(ordered, stop) == "", label + ": %s transmitted" % ordered)
			else:
				_verify(archive.start_processing(ordered, stop) == "", label + ": %s through %s" % [ordered, archive.programs[stop]])
			_settle(archive)
		_verify(archive.steps_of(transmission, ordered) == order["steps"], label + ": %s marked %s" % [ordered, order["steps"]])
	_verify(order["done"] and archive.completed_orders == 1, label + ": order complete and counted")
	archive._process(Archive.ORDER_INTERVAL)
	_verify(archive.orders.size() > 1, label + ": more orders arrive as time passes (%d)" % archive.orders.size())

	# A full storage terminal refuses a file bigger than its free space.
	var big := ""
	for name in archive.names("S0002"):
		if archive.size_of("S0002", name) > archive.terminals["S0003"]["capacity"] - archive.used("S0003"):
			big = name
			break
	if big != "":
		_verify(archive.start_transfer(big, "S0002", "S0003", false).begins_with("INSUFFICIENT SPACE"), label + ": full destination refused")

	# Cutting power to the destination's area breaks the transfer, and nothing arrives.
	var second := archive.names("S0002")[0]
	_verify(archive.start_transfer(second, "S0002", "BASE", false) == "", label + ": second copy starts")
	power.closed[plan.areas[0]["id"]] = false
	archive._process(1.0)
	_verify(archive.transfers.is_empty() and not archive.names("BASE").has(second), label + ": broken by a power loss")

	# DIR lists series, then one series' files, then files by pattern.
	var shown: Array[String] = []
	var show := func(text: String) -> void: shown.append(text)
	var series := Archive.series_of(archive.names("S0006")[0])
	var in_series := Array(archive.names("S0006")).filter(func(n: String) -> bool: return Archive.series_of(n) == series).size()
	archive._dir(show, "S0006", [])
	_verify(shown[0] == "SERIES ON S0006" and shown.any(func(l: String) -> bool: return l.begins_with(series + " ")), label + ": DIR lists series")
	_verify(shown.size() < archive.names("S0006").size(), label + ": DIR shorter than the file list")
	shown.clear()
	archive._dir(show, "S0006", [series])
	_verify(shown.size() == in_series + 2, label + ": DIR SERIES lists its %d files" % in_series)
	shown.clear()
	_verify(archive._dir(show, "S0006", ["NOSUCH.SERIES"]).begins_with("NO SERIES OR FILES MATCH"), label + ": unknown series refused")

	# With the hall powered but its transmission room not, the terminal still lists and deletes its
	# own files; over the network it is unreachable, and the reason names the room.
	power.closed[plan.areas[0]["id"]] = true
	var room: int = archive._serving[archive.terminals["S0004"]["area"]]
	power.closed[room] = false
	var listed: Array[String] = []
	var collect := func(text: String) -> void: listed.append(text)
	_verify(archive._dir(collect, "S0004", []) == "" and listed.size() > 2, label + ": DIR at the terminal itself without the network")
	_verify(archive._dir(collect, "BASE", ["S0004"]).begins_with("NO NETWORK TO S0004: " + plan.areas[room]["designation"]), label + ": the missing transmission room named")
	_verify(archive._delete_command([archive.names("S0004")[0]], "S0004").begins_with("DELETED"), label + ": DELETE at the terminal itself without the network")

	# Each text file is on exactly one storage terminal, and TYPE shows it there; other files are not text.
	for text_file: String in Archive.TEXT_FILES:
		var holders := archive.terminals.keys().filter(func(id: String) -> bool: return archive.names(id).has(text_file))
		_verify(holders.size() == 1 and archive.terminals[holders[0]]["storage"], label + ": %s on one storage terminal" % text_file)
		var typed: Array[String] = []
		var show_line := func(text: String) -> void: typed.append(text)
		_verify(archive._type_command(show_line, [text_file.to_lower()], holders[0]) == "" and typed == Archive.TEXT_FILES[text_file], label + ": TYPE shows %s" % text_file)
		_verify(archive._type_command(show_line, [text_file], "BASE").begins_with("FILE NOT FOUND"), label + ": TYPE only where it is held")
	_verify(archive._type_command(show, [archive.names("S0006")[0]], "S0006") == "FILE IS NOT IN DISPLAY CODE.", label + ": records are not text")
	archive.free()
	again.free()
	power.free()


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		if failures < 30:
			print("FAILED: " + description)


## Runs the archive until every transfer and job has finished.
func _settle(archive: Archive) -> void:
	for i in 100:
		if archive.transfers.is_empty():
			return
		archive._process(600.0)
