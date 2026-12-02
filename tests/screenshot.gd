extends Node
## Runs the main scene, waits for lighting to settle, saves a screenshot and exits.
## Run: godot --path . res://tests/screenshot.tscn -- --seed=N --output=C:/path/image.png [--yaw=DEGREES] [--terminal] [--unpowered] [--breaker] [--noclip]
## --terminal locks the view to the base terminal and enters HELP, or each --command=TEXT given.
## --unpowered switches the area off.
## --breaker stands at the breaker box and presses E.
## --noclip opens the development console, enters NOCLIP ON and rises above the ceiling.
## --doorway stands before the control room's first unlocked doorway and opens the door
## (with --closed, leaves it shut). --stairs stands at the foot of the first core's stair looking
## up (the first core the floor strip climbs); --landing stands on that flight looking at the half landing;
## --stair-sign stands back to read its level sign. --tunnel stands inside the first service
## tunnel on level 0, looking along it.
## --storage stands in the first hall of the storage set, looking down the aisle (with --powered, lit; with --label, close before a desk label). --hand-lamp
## switches the hand lamp on. --plant stands on the plant room's walkway, looking along the
## generating sets; --power-terminal locks the view to the power terminal and enters CIRCUITS. --suppression stands at
## the end of a row of cylinders in the first fire suppression plant. --climate stands at the end
## of the first air handling unit in the climate plant. --kind=NAME stands just inside the first
## doorway of the first area of that kind, looking in (turned by --yaw). --lift stands before the
## first lift as its doors open; --lift-car stands in its car. --storage-terminal powers the
## storage set, presses E at its first terminal and enters DIR (with --text-file, at the terminal
## holding the first text file, and enters TYPE for it). --packs takes the first disk pack in
## media handling and looks at the second. --locked-door stands before the first locked door.
## --application enters HELP at the first application terminal. --notepad raises the notepad and types on it.
## --environmental enters AIR at the first sector's environmental terminal; --hot sets every area to 42 C.
## --frame stands before the first cable vault's frame, two blocks patched and a third in hand.
## --ledger-shelf stands before the index ledgers' shelf; --ledger also opens volume 1 at its second page.
## --lockdown begins a lockdown of the area beyond the nearest door (--sealed: past its warning).
## --gas floods the area stood in (--choking: the player near death).

const SETTLE_FRAMES := 90
## Frames to wait with --command, for slow output to finish.
const COMMAND_FRAMES := 900


func _ready() -> void:
	var output := "user://screenshot.png"
	var yaw := 0.0
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output="):
			output = argument.trim_prefix("--output=")
		elif argument.begins_with("--yaw="):
			yaw = float(argument.trim_prefix("--yaw="))
	var main: Node3D = load("res://source/main.tscn").instantiate()
	add_child(main)
	main.player.rotation.y = deg_to_rad(yaw)
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("--kind="):
			continue
		var kind := argument.trim_prefix("--kind=")
		var area: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == kind)[0]
		var layout := AreaLayout.for_area(main.plan, area, area["level"])
		var exit: Dictionary = layout.exits[0]
		var inward := -Vector3(exit["side"].x, 0.0, exit["side"].y)
		main.player.global_position = main.building.area_origin(area, area["level"]) + exit["position"] + inward * 1.2
		main.player.rotation.y = atan2(-inward.x, -inward.z) + deg_to_rad(yaw)
		main.player.camera.rotation.x = -0.05
		main.building.update_now()
	if OS.get_cmdline_user_args().has("--ledger") or OS.get_cmdline_user_args().has("--ledger-shelf"):
		# Before the index ledgers' shelf, looking at it; with --ledger, volume 1 open at its second page.
		var index: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "index_room")[0]
		main.player.global_position = main.building.area_origin(index, 0) + Vector3(5, 0, 5)
		main.building.update_now()
		var room: Area = main.building.built["%d:0" % index["id"]]
		var spine: Node3D = room.ledger_volumes[3]
		var out := spine.global_basis.z
		main.player.global_position = Vector3(spine.global_position.x, 0.0, spine.global_position.z) + out * 1.3
		main.player.rotation.y = atan2(out.x, out.z)
		main.player.camera.rotation.x = 0.05
		while not main.building.archive.ledger_ready():
			await get_tree().process_frame
		if OS.get_cmdline_user_args().has("--ledger"):
			main.ledger.open(0)
			main.ledger.turn(1)
	if OS.get_cmdline_user_args().has("--notepad"):
		# Raise the notepad and type a few lines on it.
		main.notepad.set_up(true)
		main.notepad.type("UNIT 3 RELEASE FILE\nKXQ.S04411.ENC ON 1042\nDECRYPT AT DUPL, RELEASE AT BASE\n")
	if OS.get_cmdline_user_args().has("--noclip"):
		# Open the development console, enter NOCLIP, and rise above the ceiling looking down.
		var key := InputEventKey.new()
		key.physical_keycode = KEY_QUOTELEFT
		key.pressed = true
		Input.parse_input_event(key)
		await get_tree().process_frame
		main.development_console.execute("NOCLIP ON")
		main.player.global_position.y += 6.0
		main.player.camera.rotation.x = -1.2
	if OS.get_cmdline_user_args().has("--doorway"):
		# Stand in the control room before its first unlocked doorway, face it and open the door.
		for index in main.plan.doorways.size():
			var doorway: Dictionary = main.plan.doorways[index]
			if doorway["locked"] or doorway["level"] != 0 or (doorway["a"] != 0 and doorway["b"] != 0):
				continue
			main.building.update_now()
			var door: SlidingDoor = main.building.doors[index]
			var through := Vector3(doorway["side"].x, 0.0, doorway["side"].y) * (1.0 if doorway["a"] == 0 else -1.0)
			main.player.global_position = door.global_position - through * 2.4
			main.player.rotation.y = atan2(-through.x, -through.z)
			main.player.camera.rotation.x = 0.0
			if not OS.get_cmdline_user_args().has("--closed"):
				door.use()
			break
	if OS.get_cmdline_user_args().has("--stairs") or OS.get_cmdline_user_args().has("--stair-sign") or OS.get_cmdline_user_args().has("--landing"):
		# At the foot of the first core's stair, looking up the first flight (or back at its sign).
		# --stairs and --landing take the first core the floor strip climbs, if any; --landing
		# stands on the first flight looking at the half landing.
		var core: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "stair_core")[0]
		var level: int = core["level"]
		if not OS.get_cmdline_user_args().has("--stair-sign"):
			for key: String in main.building.strips:
				if main.building.strips[key].any(func(segment: Array) -> bool: return segment.size() > 2):
					core = main.plan.areas[int(key.get_slice(":", 0))]
					level = int(key.get_slice(":", 1))
					break
		var flight: Dictionary = AreaLayout.for_area(main.plan, core, level).flights[0]
		var direction: Vector3 = flight["direction"]
		var start: Vector3 = main.building.area_origin(core, level) + flight["start"]
		if OS.get_cmdline_user_args().has("--landing"):
			main.player.global_position = start + direction * 2.9 + Vector3.UP * 1.35
			main.player.rotation.y = atan2(-direction.x, -direction.z) + deg_to_rad(yaw)
			main.player.camera.rotation.x = -0.55
		elif OS.get_cmdline_user_args().has("--stairs"):
			main.player.global_position = start - direction * 1.5
			main.player.rotation.y = atan2(-direction.x, -direction.z)
			main.player.camera.rotation.x = 0.25
		else:
			var sign: Dictionary = AreaLayout.for_area(main.plan, core, core["level"]).signs[0]
			var facing := Vector3(sin(sign["yaw"]), 0.0, cos(sign["yaw"]))
			var board: Vector3 = main.building.area_origin(core, core["level"]) + sign["position"]
			main.player.global_position = Vector3(board.x, 0.0, board.z) + facing * 2.2 + direction * 0.8
			main.player.rotation.y = atan2(facing.x, facing.z) - 0.3
			main.player.camera.rotation.x = 0.0
		main.building.update_now()
	if OS.get_cmdline_user_args().has("--tunnel"):
		# Inside the first service tunnel on the lowest level, a few cells in, looking along it.
		for tunnel in main.plan.areas:
			if not main.plan.is_tunnel(tunnel) or tunnel["level"] != 0:
				continue
			var path: Array = tunnel["path"]
			var cell_size: float = AreaLayout.CELL_SIZE
			var here: Vector2i = path[3]
			var ahead: Vector2i = path[4] - path[3]
			main.player.global_position = Vector3(here.x + 0.5, 0.0, here.y + 0.5) * cell_size
			main.player.rotation.y = atan2(-ahead.x, -ahead.y)
			main.player.camera.rotation.x = 0.0
			main.building.update_now()
			break
	if OS.get_cmdline_user_args().has("--storage"):
		# In the first hall of the storage set, beside its first terminal, looking down the aisle.
		var storage: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "storage_set")[0]
		var layout := AreaLayout.for_area(main.plan, storage, storage["level"])
		var terminals := layout.storage_terminals.filter(func(t: Dictionary) -> bool: return t["hall"] == 1)
		var first: Vector3 = terminals[0]["position"]
		var down: Vector3 = (terminals[1]["position"] - first).normalized()
		var across := Vector3(sin(terminals[0]["yaw"]), 0.0, cos(terminals[0]["yaw"]))
		main.player.global_position = main.building.area_origin(storage, storage["level"]) + first + across * 2.5 - down * 1.5
		main.player.rotation.y = atan2(-down.x, -down.z)
		main.player.camera.rotation.x = 0.0
		main.building.update_now()
		if OS.get_cmdline_user_args().has("--powered"):
			# Hall 1 and its chain (with --one-hall, hall 1 alone; otherwise every hall).
			var id: int = PowerSystem.hall_circuit(storage["id"], 1)
			while id >= 0:
				main.building.power.closed[id] = true
				id = main.building.power.feeder[id]
			if not OS.get_cmdline_user_args().has("--one-hall"):
				for circuit: int in main.building.power.closed:
					if PowerSystem.area_of(circuit) == storage["id"]:
						main.building.power.closed[circuit] = true
			main.building.power.changed.emit()
		if OS.get_cmdline_user_args().has("--label"):
			# Close before the first terminal's desk label, looking down at it.
			main.player.global_position = main.building.area_origin(storage, storage["level"]) + first + across * 1.0
			main.player.rotation.y = atan2(across.x, across.z)
			main.player.camera.rotation.x = -0.75
		if OS.get_cmdline_user_args().has("--hall-breaker"):
			# Before hall 1's breaker box, facing it.
			var box: Dictionary = layout.storage_breakers[0]
			var facing: Vector3 = box["outward"]
			main.player.global_position = main.building.area_origin(storage, storage["level"]) + box["position"] - facing * 1.6
			main.player.rotation.y = atan2(-facing.x, -facing.z)
			main.player.camera.rotation.x = -0.1
	if OS.get_cmdline_user_args().has("--plant") or OS.get_cmdline_user_args().has("--power-terminal"):
		var plant: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "plant_room")[0]
		var layout := AreaLayout.for_area(main.plan, plant, plant["level"])
		var units := layout.props.filter(func(p: Dictionary) -> bool: return p["kind"] == "generator")
		var origin: Vector3 = main.building.area_origin(plant, plant["level"])
		var front := Vector3(sin(units[0]["yaw"]), 0.0, cos(units[0]["yaw"]))
		var along: Vector3 = (units[1]["position"] - units[0]["position"]).normalized()
		main.player.global_position = origin + units[0]["position"] + front * (AreaLayout.GENERATOR_FRONT + 1.6) - along * 3.0
		main.player.rotation.y = atan2(-along.x, -along.z) - 0.35
		main.player.camera.rotation.x = 0.15
		main.building.update_now()
		if OS.get_cmdline_user_args().has("--power-terminal"):
			var area: Area = main.building.built["%d:%d" % [plant["id"], plant["level"]]]
			var terminal: Terminal = area.terminals[0]
			main.player.global_position = terminal.global_position + terminal.global_basis.z * 1.0
			main.player.enter_terminal(terminal)
			terminal.console.submit_text("CIRCUITS")
	if OS.get_cmdline_user_args().has("--suppression"):
		# At the end of the first fire suppression plant's first row of cylinders, looking along it.
		var plant: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "fire_suppression")[0]
		var layout := AreaLayout.for_area(main.plan, plant, plant["level"])
		var first: Vector3 = layout.cylinders[0]["position"]
		var along: Vector3 = (layout.cylinders[2]["position"] - first).normalized()
		var valve_wall: Vector3 = (first - layout.cylinders[1]["position"]).normalized()
		main.player.global_position = main.building.area_origin(plant, plant["level"]) + first - along * 2.0 + valve_wall * 1.3
		main.player.rotation.y = atan2(-along.x, -along.z) + 0.5 * signf(along.cross(valve_wall).y)
		main.player.camera.rotation.x = 0.0
		main.building.update_now()
	if OS.get_cmdline_user_args().has("--climate"):
		# In the climate plant, on the walkway before the air handling units, facing them.
		var plant: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "climate_plant")[0]
		var layout := AreaLayout.for_area(main.plan, plant, plant["level"])
		var units := layout.props.filter(func(p: Dictionary) -> bool: return p["kind"] == "air_handling_unit")
		var centre := Vector3.ZERO
		for unit: Dictionary in units:
			centre += unit["position"] / units.size()
		var along := Vector3(sin(units[0]["yaw"]), 0.0, cos(units[0]["yaw"]))
		main.player.global_position = main.building.area_origin(plant, plant["level"]) + centre - along * (AreaLayout.AHU_SIZE.z * 0.5 + 4.5)
		main.player.rotation.y = atan2(along.x, along.z) + PI
		main.player.camera.rotation.x = 0.12
		main.building.update_now()
	if OS.get_cmdline_user_args().has("--environmental"):
		# At the first sector's environmental terminal, entering AIR.
		var plant: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "climate_plant" and a["sector"] == 0)[0]
		main.player.global_position = main.building.area_origin(plant, plant["level"]) + Vector3(3, 0, 3)
		main.building.update_now()
		var area: Area = main.building.built["%d:%d" % [plant["id"], plant["level"]]]
		var terminal: Terminal = area.terminals.filter(func(t: Terminal) -> bool: return t.designation == "ENVIRONMENTAL TERMINAL")[0]
		main.player.global_position = terminal.global_position + terminal.global_basis.z * 1.0
		main.player.enter_terminal(terminal)
		terminal.console.submit_text("AIR")
	if OS.get_cmdline_user_args().has("--frame"):
		# Before the first face of the frames of the cable vault with the most blocks, its first two blocks patched and a
		# third in hand, the vault powered.
		var vaults: Array = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "cable_vault")
		vaults.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return main.building.archive.lines.blocks[a["id"]].size() > main.building.archive.lines.blocks[b["id"]].size())
		var vault: Dictionary = vaults[0]
		main.building.power.unlimited = true
		var id: int = vault["id"]
		while id >= 0:
			main.building.power.closed[id] = true
			id = main.building.power.feeder[id]
		main.player.global_position = main.building.area_origin(vault, vault["level"]) + Vector3(5, 0, 5)
		main.building.update_now()
		var area: Area = main.building.built["%d:%d" % [vault["id"], vault["level"]]]
		var frame: FrameView = area.find_children("*", "FrameView", false, false)[0]
		frame.press(frame._blocks[0])
		frame.press(frame._blocks[9])
		frame.press(frame._blocks[3])
		var slot: Dictionary = frame.slots[4]
		var out := Vector3(sin(slot["yaw"]), 0.0, cos(slot["yaw"]))
		main.player.global_position = area.to_global(slot["position"]) + out * 0.9 - Vector3.UP * slot["position"].y
		main.player.rotation.y = atan2(out.x, out.z)
		main.player.camera.rotation.x = -0.15
	if OS.get_cmdline_user_args().has("--dark-doorway"):
		# In an unpowered area on level 0, 2.5 m from the closed door of a doorway into a lit one, facing it.
		var power: PowerSystem = main.building.power
		var plan: BuildingPlan = main.plan
		var plain := func(a: Dictionary) -> bool: return not plan.is_tunnel(a) and a["kind"] != "stair_core" and a["kind"] != "sector_gate"
		for doorway: Dictionary in plan.doorways:
			var a: Dictionary = plan.areas[doorway["a"]]
			var b: Dictionary = plan.areas[doorway["b"]]
			if doorway["level"] != 0 or not plain.call(a) or not plain.call(b) or power.live(a["id"]) == power.live(b["id"]):
				continue
			var toward := Vector3(doorway["side"].x, 0.0, doorway["side"].y) * (1.0 if not power.live(a["id"]) else -1.0)
			var boundary := (Vector3(doorway["cell"].x, 0.0, doorway["cell"].y) + Vector3(0.5, 0.0, 0.5) + Vector3(doorway["side"].x, 0.0, doorway["side"].y) * 0.5) * AreaLayout.CELL_SIZE
			main.player.global_position = boundary - toward * 2.5
			main.player.rotation.y = atan2(-toward.x, -toward.z)
			main.player.camera.rotation.x = 0.0
			main.building.update_now()
			break
	if OS.get_cmdline_user_args().has("--lockdown"):
		# A lockdown of the area beyond the nearest door: its lamp amber (with --sealed, past the
		# warning, red).
		var here: int = main.plan.area_at(main.player.global_position)
		var nearest := -1
		for index: int in main.building.doors:
			if nearest < 0 or main.building.doors[index].global_position.distance_to(main.player.global_position) < main.building.doors[nearest].global_position.distance_to(main.player.global_position):
				nearest = index
		var doorway: Dictionary = main.plan.doorways[nearest]
		main.building.storyteller.begin({"kind": "lockdown", "target": doorway["b"] if doorway["a"] == here else doorway["a"]})
		if OS.get_cmdline_user_args().has("--sealed"):
			main.building.storyteller.step(Storyteller.KINDS["lockdown"]["warning"] + 0.5)
	if OS.get_cmdline_user_args().has("--gas"):
		# The area stood in flooded with gas: beacons and haze (with --choking, the player near death).
		main.building.climate.gas[main.plan.area_at(main.player.global_position)] = 1.0
		main.building._show_climate()
		if OS.get_cmdline_user_args().has("--choking"):
			main.breathing.exposure = 26.0
	if OS.get_cmdline_user_args().has("--hot"):
		# Every area at 42 C, for the heat shimmer.
		for id: int in main.building.climate.temperature:
			main.building.climate.temperature[id] = 42.0
	if OS.get_cmdline_user_args().has("--lift") or OS.get_cmdline_user_args().has("--lift-car"):
		# Before the first lift at its lowest stop, its core powered, the doors opening on a call
		# (or, with --lift-car, standing in the car looking out).
		var lift: Lift = main.building.lifts[0]
		for stop: int in lift.stops:
			var id: int = main.building.power.circuit(lift.get_meta("core"), stop)
			while id >= 0:
				main.building.power.closed[id] = true
				id = main.building.power.feeder[id]
		main.building.power.changed.emit()
		var floor_y: float = lift.stops[0] * BuildingPlan.STOREY_HEIGHT
		var inside := OS.get_cmdline_user_args().has("--lift-car")
		main.player.global_position = lift.to_global(Vector3(0.3, floor_y, -0.6 if inside else 3.2))
		main.player.rotation.y = lift.rotation.y + (PI + 0.35 if inside else 0.0)
		main.player.camera.rotation.x = 0.05
		main.building.update_now()
		lift.request(lift.stops[0])
	if OS.get_cmdline_user_args().has("--goods-lift") or OS.get_cmdline_user_args().has("--goods-car"):
		# Before the first goods lift at the ground floor, its car there (with --open, the gates open;
		# with --goods-car, standing in the car looking out). --level=N picks the landing.
		var goods: GoodsLift = main.building.lifts.filter(func(l: Lift) -> bool: return l is GoodsLift)[0]
		var level := 0
		for argument in OS.get_cmdline_user_args():
			if argument.begins_with("--level="):
				level = int(argument.get_slice("=", 1))
		goods.car_y = level * BuildingPlan.STOREY_HEIGHT
		goods._apply()
		if OS.get_cmdline_user_args().has("--open"):
			goods.operate_gate(level)
		var in_car := OS.get_cmdline_user_args().has("--goods-car")
		main.player.global_position = goods.to_global(Vector3(0.6, goods.car_y, -1.6 if in_car else 4.4))
		main.player.rotation.y = goods.rotation.y + (PI + 0.2 if in_car else 0.15)
		main.player.camera.rotation.x = 0.05
		main.building.update_now()
	if OS.get_cmdline_user_args().has("--storage-terminal"):
		# Power the storage set, stand at its first terminal, press E there and list its files.
		var storage: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "storage_set")[0]
		var archive: Archive = main.building.archive
		var holder := ""
		if OS.get_cmdline_user_args().has("--text-file"):
			# The terminal holding the first text file instead, which is shown with TYPE.
			holder = archive.terminals.keys().filter(func(t: String) -> bool: return archive.names(t).has(Archive.TEXT_FILES.keys()[0]))[0]
			storage = main.plan.areas[archive.terminals[holder]["area"]]
		var id: int = storage["id"]
		while id >= 0:
			main.building.power.closed[id] = true
			id = main.building.power.feeder[id]
		# Every hall of the set.
		for circuit: int in main.building.power.closed:
			if PowerSystem.area_of(circuit) == storage["id"]:
				main.building.power.closed[circuit] = true
		main.building.power.changed.emit()
		var layout := AreaLayout.for_area(main.plan, storage, storage["level"])
		var first: Dictionary = layout.storage_terminals[0]
		if holder != "":
			first = layout.storage_terminals.filter(func(t: Dictionary) -> bool: return "S%04d" % t["number"] == holder)[0]
		var facing := Vector3(sin(first["yaw"]), 0.0, cos(first["yaw"]))
		main.player.global_position = main.building.area_origin(storage, storage["level"]) + first["position"] + facing * 0.9
		main.player.rotation.y = first["yaw"]
		main.player.camera.rotation.x = -0.6
		main.building.update_now()
		for i in 10:
			await get_tree().physics_frame
		main.player._interact()
		if main.player.terminal != null:
			main.player.terminal.console.submit_text("TYPE " + Archive.TEXT_FILES.keys()[0] if holder != "" else "DIR")
	if OS.get_cmdline_user_args().has("--packs"):
		# In media handling: take the first disk pack with E, then look at the second, highlighted.
		var packs: Dictionary = main.building.archive.packs
		var ids := packs.keys()
		for k in 2:
			var home: Dictionary = packs[ids[k]]
			var area: Dictionary = main.plan.areas[home["area"]]
			var at: Vector3 = main.building.area_origin(area, area["level"]) + home["position"]
			var layout := AreaLayout.for_area(main.plan, area, area["level"])
			var away: Vector3 = (Vector3(layout.size.x, 0.0, layout.size.y) * layout.cell_size * 0.5 + main.building.area_origin(area, area["level"]) - at)
			away.y = 0.0
			away = away.normalized()
			main.player.global_position = Vector3(at.x, at.y - 0.9, at.z) + away * 0.9
			main.player.rotation.y = atan2(away.x, away.z)
			main.player.camera.rotation.x = -0.75
			main.building.update_now()
			for i in 10:
				await get_tree().physics_frame
			if k == 0:
				main.player._interact()
	if OS.get_cmdline_user_args().has("--locked-door"):
		# Before the first locked door, back far enough to read the serial plate above it.
		for index in main.plan.doorways.size():
			var doorway: Dictionary = main.plan.doorways[index]
			if not doorway["locked"]:
				continue
			var area: Dictionary = main.plan.areas[doorway["a"]]
			main.player.global_position = main.building.area_origin(area, doorway["level"])
			main.building.update_now()
			var door: SlidingDoor = main.building.doors[index]
			var through := Vector3(doorway["side"].x, 0.0, doorway["side"].y)
			main.player.global_position = door.global_position - through * 2.2
			main.player.rotation.y = atan2(-through.x, -through.z)
			main.player.camera.rotation.x = 0.25
			main.building.update_now()
			break
	if OS.get_cmdline_user_args().has("--application"):
		# At the first application terminal, powered, entering HELP.
		var archive: Archive = main.building.archive
		var area_id: int = archive.application_terminals.keys().filter(func(id: int) -> bool: return not archive.application_terminals[id].is_empty())[0]
		var area: Dictionary = main.plan.areas[area_id]
		main.building.power.unlimited = true
		main.building.power.closed[area_id] = true
		main.building.power.changed.emit()
		main.player.global_position = main.building.area_origin(area, area["level"]) + Vector3(2.0, 0.0, 2.0)
		main.building.update_now()
		var node: Area = main.building.built["%d:%d" % [area_id, area["level"]]]
		var terminal: Terminal = node.terminals.filter(func(t: Terminal) -> bool: return t.designation.begins_with("APPL"))[0]
		main.player.global_position = terminal.global_position + terminal.global_basis.z * 1.0
		main.player.enter_terminal(terminal)
		terminal.console.submit_text("HELP")
	if OS.get_cmdline_user_args().has("--hand-lamp"):
		main.player.hand_lamp.visible = true
	if OS.get_cmdline_user_args().has("--unpowered"):
		main.area.set_powered(false)
	if OS.get_cmdline_user_args().has("--breaker"):
		# Stand in front of the breaker box, face it and press E, as a player would.
		var breaker: Node3D = main.area.get_node("BreakerBox")
		var into_area := -breaker.global_basis.z
		main.player.global_position = Vector3(breaker.global_position.x, 0.0, breaker.global_position.z) + into_area * 0.9
		main.player.rotation.y = atan2(into_area.x, into_area.z)
		main.player.camera.rotation.x = -0.25
		# Let the lit area settle first, so global illumination has built up before the switch.
		for i in SETTLE_FRAMES:
			await get_tree().physics_frame
		main.player._interact()
		print("AREA POWERED AFTER E: %s" % main.area.powered)
	if OS.get_cmdline_user_args().has("--terminal"):
		main.player.enter_terminal(main.base_terminal)
		var typed := false
		for argument in OS.get_cmdline_user_args():
			if argument.begins_with("--command="):
				main.base_terminal.console.submit_text(argument.trim_prefix("--command="))
				typed = true
		if not typed:
			main.base_terminal.console.submit_text("HELP")
	var waiting := COMMAND_FRAMES if Array(OS.get_cmdline_user_args()).any(func(a: String) -> bool: return a.begins_with("--command=")) else SETTLE_FRAMES
	for i in waiting:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(output)
	print("SCREENSHOT SAVED: " + output)
	get_tree().quit()
