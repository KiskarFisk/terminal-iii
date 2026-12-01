extends SceneTree
## Verifies the physical lines: every terminal's line on a frame of its own sector, with room on the
## frames for every block; ties within each sector and across each gate; one jumper joining two
## terminals of a frame, two jumpers and a tie joining two frames; a transfer between patched
## terminals running by line at the line's rate, broken when an area of its route loses power;
## ROUTE reporting it; the jumpers kept in the save.
## Run: godot --headless --path . -s res://tests/lines_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	for seed_value in range(3):
		_verify_seed(seed_value)
	print("LINES TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify_seed(seed_value: int) -> void:
	var label := "seed %d" % seed_value
	var plan := BuildingPlan.generate(seed_value)
	var power := PowerSystem.new(plan)
	var archive := Archive.new(plan, power)
	var lines := archive.lines
	for identifier: String in archive.terminals:
		if archive.terminals[identifier]["area"] < 0:
			continue
		_verify(lines.home.has(identifier) and plan.areas[lines.home[identifier]]["sector"] == plan.areas[archive.terminals[identifier]["area"]]["sector"],
			label + ": %s on a frame of its sector" % identifier)
	for vault: int in lines.blocks:
		var slots := AreaLayout.for_area(plan, plan.areas[vault], plan.areas[vault]["level"]).frame_slots.size()
		_verify(slots >= lines.blocks[vault].size(), label + ": frame %s has room for its %d blocks (%d)" % [lines.frame_name(vault), lines.blocks[vault].size(), slots])
	for gate in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "sector_gate"):
		_verify(lines.ties.any(func(t: Array) -> bool: return plan.areas[t[0]]["sector"] != plan.areas[t[1]]["sector"]), label + ": a tie through %s" % gate["designation"])

	# Every breaker closed, whatever the supply, so routes are live.
	power.unlimited = true
	for id: int in power.closed:
		power.closed[id] = true
	var by_frame := {}
	for identifier: String in lines.home:
		if archive.terminals[identifier]["storage"]:
			by_frame.get_or_add(lines.home[identifier], []).append(identifier)
	var vault: int = by_frame.keys()[0]
	var a: String = by_frame[vault][0]
	var b: String = by_frame[vault][1]
	_verify(not lines.connected(a, b), label + ": unpatched, not connected")
	_verify(lines.patch(vault, a, b) == "" and lines.connected(a, b) and lines.connected(b, a), label + ": one jumper joins %s and %s" % [a, b])
	var file: String = archive.names(a)[0]
	_verify(archive.start_transfer(file, a, b, false) == "", label + ": copy started")
	var transfer: Dictionary = archive.transfers.back()
	_verify(transfer.get("line", false) and transfer["rate"] == Archive.LINE_RATE, label + ": the copy runs by line")
	var said := []
	archive._route_command(func(t: String) -> void: said.append(t), [a, b] as Array[String])
	_verify(said.any(func(t: String) -> bool: return t.begins_with("PATCHED END TO END")), label + ": ROUTE reports the line patched")
	# A route area cut: the transfer breaks.
	var route := lines.route(a, b)
	_verify(not route.is_empty(), label + ": the line has a route")
	var cut: int = route.filter(func(id: int) -> bool: return power.closed.has(id))[0]
	power.closed[cut] = false
	archive._process(0.1)
	_verify(not archive.transfers.has(transfer) and transfer.get("broken", false), label + ": a route area without power breaks the transfer")
	power.closed[cut] = true
	lines.unpatch(vault, a)
	_verify(not lines.connected(a, b) and lines.jumpers[vault].is_empty(), label + ": the jumper taken out")

	# From a terminal of the first sector to one of the second: a jumper at every frame on the way,
	# joining each tie to the next.
	var here: String = lines.home.keys().filter(func(id: String) -> bool: return plan.areas[archive.terminals[id]["area"]]["sector"] == 0)[0]
	var there: String = lines.home.keys().filter(func(id: String) -> bool: return plan.areas[archive.terminals[id]["area"]]["sector"] == 1)[0]
	var chain := lines.frames_between(here, there)
	_verify(chain.size() >= 2, label + ": a chain of frames from %s to %s" % [here, there])
	for i in chain.size():
		var from := here if i == 0 else lines.tie_block(chain[i], chain[i - 1])
		var to := there if i == chain.size() - 1 else lines.tie_block(chain[i], chain[i + 1])
		_verify(not lines.connected(here, there), label + ": not connected before the last jumper")
		lines.patch(chain[i], from, to)
	_verify(lines.connected(here, there) and lines.connected(there, here), label + ": jumpers and ties join %s and %s" % [here, there])
	var again := Archive.new(plan, power)
	again.from_save(archive.to_save())
	_verify(again.lines.connected(here, there), label + ": the jumpers come back from the save")
	again.free()
	archive.free()
	power.free()


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
