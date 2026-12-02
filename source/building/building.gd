class_name Building
extends Node3D
## The whole building at run time, streamed around the player (design specification
## section 3.3.2). The plan is generated once; each area's interior is generated and built
## when the player comes within range and freed when the player is far away. Every area's
## state is kept here, never only in the scene, so freeing an area loses nothing.
##
## An area occupying several levels is built once per level it has a floor on: a core on
## every level it spans, any other area on its lowest level only.

## Areas whose footprint lies within this distance of the player are built; beyond the
## second distance they are freed. The gap keeps an area at the edge from being rebuilt
## over and over.
const BUILD_DISTANCE := 35.0
const FREE_DISTANCE := 50.0
const UPDATE_INTERVAL := 0.25

var plan: BuildingPlan
var player: Node3D
## Breakers, chains, load and generation (design specification section 2.3).
var power: PowerSystem
## The archive's files and the transfers between terminals (design specification section 2.2).
var archive: Archive
## Temperatures, air handling and chillers (docs/area_design.md section 9.1.1).
var climate: ClimateSystem
## The hazards and when they happen (design specification sections 2.4 and 2.5).
var storyteller: Storyteller
## Floor strips: "id:level" -> segments to paint (see FloorStrips).
var strips := {}
## "id:level" -> Area node, for the areas built at present.
var built := {}
## Doorway index -> SlidingDoor, for doorways with an area built on either side.
var doors := {}
## Doorway index -> the door within an area interlocked with that doorway's door (the media
## handling anteroom), while that area is built.
var inner_doors := {}
## The lifts of every core, and the goods lifts.
var lifts: Array[Lift] = []
## The view a volume of the index ledgers opens in (set by main).
var ledger: LedgerView
## Index rooms built whose ledger board waits for the ledgers to be printed.
var _unlettered: Array[Area] = []

var _since_update := 0.0
var _since_climate := 0.0
## Layouts being generated on worker threads while the player walks: "id:level" ->
## {"task": WorkerThreadPool task, "area", "level", "result": {"layout"}}. The layout is plain data,
## safe to make off the main thread; the nodes are built on the main thread, one area a frame.
var _pending := {}


func _init(building_plan: BuildingPlan) -> void:
	plan = building_plan
	name = "Building"
	power = PowerSystem.new(plan)
	add_child(power)
	power.changed.connect(_refresh_power)
	archive = Archive.new(plan, power)
	add_child(archive)
	archive.lock_released.connect(_on_lock_released)
	climate = ClimateSystem.new(plan, power)
	add_child(climate)
	archive.overheated = func(id: int) -> bool: return climate.tripped.has(id)
	climate.changed.connect(_show_climate)
	climate.warned.connect(_warn)
	storyteller = Storyteller.new(plan, power, climate, archive)
	add_child(storyteller)
	storyteller.warning.connect(_on_hazard_warning)
	storyteller.started.connect(func(_h: Dictionary) -> void: _show_hazards())
	storyteller.ended.connect(func(_h: Dictionary) -> void: _show_hazards())
	strips = FloorStrips.compute(plan)
	AreaBuilder.prepare()


## The lifts stand from the start, whether or not their core is built: each holds its own state.
func _ready() -> void:
	if player != null:
		storyteller.where = func() -> Vector3: return player.global_position
	var cell_size := AreaLayout.CELL_SIZE
	for core in plan.areas:
		var placements: Array = []
		if core["kind"] == "stair_core":
			placements = AreaLayout.core_placements(plan, core)["lifts"]
		elif core["kind"] == "goods_lift":
			placements = [AreaLayout.goods_shaft(plan, core)]
		for placement: Dictionary in placements:
			var lift: Lift = GoodsLift.new(placement["stops"]) if core["kind"] == "goods_lift" else Lift.new(placement["stops"])
			var centre := Vector2(placement["cells"].get_center()) * cell_size
			lift.position = area_origin(core, 0) + Vector3(centre.x, 0.0, centre.y)
			lift.rotation.y = atan2(placement["front"].x, placement["front"].y)
			lift.player = player
			lift.set_meta("core", core["id"])
			# A lift has power while the level it stands at has (a goods lift, while its plant room has).
			var core_id: int = core["id"]
			lift.supply = func(level: int) -> bool: return power.live(power.circuit(core_id, level))
			add_child(lift)
			lift.check_supply()
			lifts.append(lift)


## The area that holds the base terminal, as built, or null.
func control_area() -> Area:
	return built.get(_key(plan.areas[0], 0))


func area_origin(area: Dictionary, level: int) -> Vector3:
	var cell: Vector2i = area["footprint"].position
	return Vector3(cell.x, 0.0, cell.y) * AreaLayout.CELL_SIZE + Vector3.UP * level * BuildingPlan.STOREY_HEIGHT


## Builds what is near the player now, rather than at the next interval.
func update_now() -> void:
	_update(false)


## Frees what is far, and builds what is near: at once, or (streaming) by starting its layout on a
## worker thread, to be built in a later frame.
func _update(streaming: bool) -> void:
	_since_update = 0.0
	if player == null:
		return
	var position := player.global_position
	var player_level := clampi(floori((position.y + 0.5) / BuildingPlan.STOREY_HEIGHT), BuildingPlan.PLANT_LEVEL, plan.level_count - 1)
	for area in plan.areas:
		for level in _floor_levels(area):
			var key := _key(area, level)
			var distance := _distance_to(area, position)
			var near_level := absi(level - player_level) <= 1
			if not built.has(key) and near_level and distance < BUILD_DISTANCE:
				if not streaming:
					_build(area, level, _take_layout(key))
				elif not _pending.has(key):
					var result := {}
					var task := WorkerThreadPool.add_task(func() -> void:
						result["layout"] = AreaLayout.for_area(plan, area, level)
						result["surfaces"] = AreaBuilder.mesh_surfaces(result["layout"]))
					_pending[key] = {"task": task, "area": area, "level": level, "result": result}
			elif built.has(key) and (not near_level or distance > FREE_DISTANCE):
				_free(key)
	_update_doors()
	_show_lifts()


## A lift is shown while any level of its core is built.
func _show_lifts() -> void:
	for lift in lifts:
		var core: Dictionary = plan.areas[lift.get_meta("core")]
		lift.visible = _floor_levels(core).any(func(level: int) -> bool: return built.has(_key(core, level)))


func _process(delta: float) -> void:
	_since_update += delta
	_since_climate += delta
	if _since_climate >= 1.0:
		_since_climate = 0.0
		_show_climate()
	if not _unlettered.is_empty() and archive.ledger_ready():
		for node in _unlettered:
			if is_instance_valid(node):
				_letter_board(node)
		_unlettered.clear()
	if _since_update >= UPDATE_INTERVAL:
		_update(true)
	# One area a frame, so areas coming into range together do not stall a single frame.
	for key: String in _pending:
		if WorkerThreadPool.is_task_completed(_pending[key]["task"]):
			var job: Dictionary = _pending[key]
			var layout := _take_layout(key)
			# The player may have walked away while it was laid out.
			if not built.has(key) and player != null and _distance_to(job["area"], player.global_position) < FREE_DISTANCE:
				_build(job["area"], job["level"], layout, job["result"]["surfaces"])
				_update_doors()
				_show_lifts()
			break


## The layout whose generation was started for the area, waited for; null if none was started.
func _take_layout(key: String) -> AreaLayout:
	if not _pending.has(key):
		return null
	var job: Dictionary = _pending[key]
	_pending.erase(key)
	WorkerThreadPool.wait_for_task_completion(job["task"])
	return job["result"].get("layout")


func _exit_tree() -> void:
	for key: String in _pending.keys():
		_take_layout(key)


func _key(area: Dictionary, level: int) -> String:
	return "%d:%d" % [area["id"], level]


func _floor_levels(area: Dictionary) -> Array:
	if BuildingPlan.CORE_KINDS.has(area["kind"]):
		return range(area["level"], area["level"] + area["levels"])
	return [area["level"]]


## Horizontal distance from the point to the area's footprint (zero inside it).
func _distance_to(area: Dictionary, point: Vector3) -> float:
	var cell_size := AreaLayout.CELL_SIZE
	var footprint: Rect2i = area["footprint"]
	var low := Vector2(footprint.position) * cell_size
	var high := Vector2(footprint.end) * cell_size
	var flat := Vector2(point.x, point.z)
	return flat.distance_to(flat.clamp(low, high))


func _build(area: Dictionary, level: int, layout: AreaLayout = null, surfaces: Array = []) -> void:
	if layout == null:
		layout = AreaLayout.for_area(plan, area, level)
	var node := AreaBuilder.build(layout, surfaces)
	node.name = "%s_LEVEL_%d" % [area["designation"].replace(" ", "_"), level]
	node.position = area_origin(area, level)
	if node.gate_door != null:
		node.gate_door.player = player
		node.gate_door.locked = area.get("locked", false)
		node.gate_door.serial = archive.gate_serials.get(area["id"], 0)
		node.gate_door.klaxon_stream = AreaBuilder.klaxon_stream()
		node.gate_door.lockdown = storyteller.gate_state(area["id"])
	for i in node.inner_doors.size():
		var door := node.inner_doors[i]
		door.player = player
		var index: int = layout.inner_doors[i]["interlock"]
		if index >= 0:
			inner_doors[index] = door
			door.interlock = func() -> Variant: return doors.get(index)
	add_child(node)
	var id: int = area["id"]
	# The circuit of this level: the area's own, or for a core, the level's.
	var circuit := power.circuit(id, level)
	node.breaker_operated.connect(func() -> void: _operate_breaker(circuit, node))
	# A storage set's halls, each on its own circuit fed through the set's.
	for hall: int in node.sections:
		var section: Area = node.sections[hall]
		var hall_circuit := PowerSystem.hall_circuit(id, hall)
		section.breaker_operated.connect(func() -> void: _operate_breaker(hall_circuit, section))
		section.label_feeder(power.feeder_name(hall_circuit))
	var applications: Array = archive.application_terminals.get(id, []).duplicate()
	for terminal in node.terminals:
		if Archive.TERMINAL_PREFIX.has(area["kind"]):
			archive.attach_terminal(terminal, Archive.identifier_for(area))
		elif terminal.designation == "APPLICATION TERMINAL" and not applications.is_empty():
			archive.attach_terminal(terminal, applications.pop_front())
		if terminal.designation == "POWER TERMINAL":
			power.attach_terminal(terminal, id)
		if terminal.designation == "ENVIRONMENTAL TERMINAL":
			climate.attach_terminal(terminal, id)
		if terminal.designation == "BASE TERMINAL":
			storyteller.attach_terminal(terminal)
	if node.storage_pool != null:
		node.storage_pool.player = player
		node.storage_pool.archive = archive
	if power.has_breaker(circuit):
		node.label_feeder(power.feeder_name(circuit))
	for pack: String in archive.packs:
		var home: Dictionary = archive.packs[pack]
		if home["area"] == id and home["location"] == "HOME" and home.get("level", area["level"]) == level:
			_add_pickup(node, pack)
	for number: int in archive.unit_serials:
		node.label_unit(number, archive.unit_serials[number])
	if not layout.frame_slots.is_empty():
		var frame := FrameView.new()
		frame.archive = archive
		frame.vault = id
		frame.slots = layout.frame_slots
		frame.rows = layout.frame_rows
		node.add_child(frame)
	if not node.ledger_volumes.is_empty():
		archive.print_ledger()
		for volume in node.ledger_volumes:
			var number: int = volume.get_meta("ledger_volume")
			volume.set_meta("press", func() -> void: ledger.open(number))
		if archive.ledger_ready():
			_letter_board(node)
		else:
			_unlettered.append(node)
	_paint_strips(node, strips.get(_key(area, level), []))
	built[_key(area, level)] = node
	_show_power(circuit, node)
	_show_climate_in(id, node)
	_show_gas_in(id, node)


func _add_pickup(node: Area, pack: String) -> void:
	var pickup := Pickup.new()
	pickup.position = archive.packs[pack]["position"]
	pickup.take = func() -> bool: return archive.pick_up(pack)
	node.add_child(pickup)


## The player has died: every pack carried is laid down where they fell.
func drop_carried(point: Vector3) -> void:
	var id := plan.area_at(point)
	if id < 0:
		id = plan.areas[0]["id"]
		point = area_origin(plan.areas[0], 0) + AreaLayout.for_area(plan, plan.areas[0], 0).player_position
	var level := clampi(floori((point.y + 0.5) / BuildingPlan.STOREY_HEIGHT), plan.areas[id]["level"], plan.areas[id]["level"] + plan.areas[id]["levels"] - 1)
	var origin := area_origin(plan.areas[id], level)
	var offset := 0
	for pack: String in archive.packs:
		if archive.packs[pack]["location"] != "CARRIED":
			continue
		# Side by side, a little apart, on the floor.
		var at := Vector3(point.x - origin.x + offset * 0.45, 0.0, point.z - origin.z)
		offset += 1
		archive.drop(pack, id, level, at)
		if built.has(_key(plan.areas[id], level)):
			_add_pickup(built[_key(plan.areas[id], level)], pack)


func _free(key: String) -> void:
	built[key].queue_free()
	built.erase(key)


func _operate_breaker(id: int, node: Area) -> void:
	if power.operate(id):
		node.clunk()
	else:
		node.refuse()


## Shows the power system's state in every area built, each level of a core by its own circuit.
func _refresh_power() -> void:
	for key: String in built:
		_show_power(power.circuit(int(key.get_slice(":", 0)), int(key.get_slice(":", 1))), built[key])
	for lift in lifts:
		lift.check_supply()
	_show_climate()


func _show_power(id: int, node: Area) -> void:
	node.set_breaker(power.closed.get(id, true))
	node.set_powered(power.live(id))
	node.set_supply(power.supplied(id))
	if not node.sections.is_empty():
		var halls := {}
		for hall: int in node.sections:
			var hall_circuit := PowerSystem.hall_circuit(id, hall)
			_show_power(hall_circuit, node.sections[hall])
			halls[hall] = power.live(hall_circuit)
		node.storage_pool.show_power(halls, node.overheated)
	for unit in power.units:
		node.show_unit(unit["number"], unit["state"], unit["stage"])


func _update_doors() -> void:
	for index in plan.doorways.size():
		var doorway: Dictionary = plan.doorways[index]
		var level: int = doorway["level"]
		var wanted := built.has(_key(plan.areas[doorway["a"]], level)) or built.has(_key(plan.areas[doorway["b"]], level))
		if wanted and not doors.has(index):
			doors[index] = _make_door(doorway)
		elif not wanted and doors.has(index):
			doors[index].queue_free()
			doors.erase(index)


func _make_door(doorway: Dictionary) -> SlidingDoor:
	var cell_size := AreaLayout.CELL_SIZE
	var side: Vector2i = doorway["side"]
	var cell: Vector2i = doorway["cell"]
	var door := SlidingDoor.new()
	door.locked = doorway["locked"]
	door.klaxon_stream = AreaBuilder.klaxon_stream()
	door.lockdown = storyteller.doorway_state(plan.doorways.find(doorway))
	door.serial = archive.door_serials.get(plan.doorways.find(doorway), 0)
	door.room_names = [plan.areas[doorway["b"]]["designation"], plan.areas[doorway["a"]]["designation"]]
	door.player = player
	var index := plan.doorways.find(doorway)
	if [plan.areas[doorway["a"]]["kind"], plan.areas[doorway["b"]]["kind"]].has("media_handling"):
		door.interlock = func() -> Variant: return inner_doors.get(index)
	# On the shared boundary between the two areas' wall cells, turned to face through the doorway.
	var boundary := Vector2(cell) + Vector2(0.5, 0.5) + Vector2(side) * 0.5
	door.position = Vector3(boundary.x, 0.0, boundary.y) * cell_size + Vector3.UP * doorway["level"] * BuildingPlan.STOREY_HEIGHT
	door.rotation.y = atan2(side.x, side.y)
	add_child(door)
	return door


## A door's lock was released at the base terminal: it is unlocked in the plan, and on the door if
## the door stands at present.
func _on_lock_released(lock: Dictionary) -> void:
	if lock["kind"] == "gate":
		var gate: Dictionary = plan.areas[lock["area"]]
		gate["locked"] = false
		if built.has(_key(gate, gate["level"])):
			built[_key(gate, gate["level"])].gate_door.unlock()
		return
	if lock["kind"] != "door":
		return
	plan.doorways[lock["doorway"]]["locked"] = false
	if doors.has(lock["doorway"]):
		doors[lock["doorway"]].unlock()


## The surface underfoot at a point, for footsteps: steel in a lift car, bare concrete in the stair
## cores and service tunnels, and elsewhere the ordinary floor.
func surface_at(point: Vector3, body: Object) -> String:
	if body is AnimatableBody3D:
		return "metal"
	var cell_size := AreaLayout.CELL_SIZE
	var cell := Vector2i(floori(point.x / cell_size), floori(point.z / cell_size))
	var level := floori((point.y + 0.5) / BuildingPlan.STOREY_HEIGHT)
	for area in plan.areas:
		if area["footprint"].has_point(cell) and level in _floor_levels(area):
			return "stone" if area["kind"] in ["stair_core", "service_tunnel"] else "concrete"
	return "concrete"


## Paints an area's floor strip segments: one batch of thin yellow boxes, flat on the floor.
func _paint_strips(node: Area, segments: Array) -> void:
	if segments.is_empty():
		return
	var mesh := BoxMesh.new()
	var paint := StandardMaterial3D.new()
	paint.albedo_color = FloorStrips.YELLOW
	paint.roughness = 0.8
	mesh.material = paint
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = segments.size()
	for i in segments.size():
		var a: Vector3 = segments[i][0]
		var b: Vector3 = segments[i][1]
		# Floor segments run 5 cm past each end to fill the corners; stair segments (with an up)
		# are exact.
		var exact: bool = segments[i].size() > 2
		var up: Vector3 = segments[i][2] if exact else Vector3.UP
		var length := maxf(a.distance_to(b), 0.01) + (0.0 if exact else 0.1)
		var facing := Basis.looking_at(b - a, up) if a.distance_to(b) > 0.001 else Basis()
		multimesh.set_instance_transform(i, Transform3D(facing * Basis.from_scale(Vector3(0.1, 0.006, length)), (a + b) * 0.5))
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(instance)


## The board above the index ledgers: the edition, and each volume's range.
func _letter_board(node: Area) -> void:
	var lines := ["INDEX LEDGERS - CURRENT EDITION", ""]
	for volume in Archive.LEDGER_VOLUMES:
		lines.append("%d  %s" % [volume + 1, archive.ledger_range(volume)])
	var board := Sign.make("\n".join(lines), 0.035, Color(0.08, 0.08, 0.08), Color(0.86, 0.85, 0.8))
	board.position.z = 0.01
	node.ledger_board.add_child(board)


## Shows the climate in every area built: its dial, its equipment tripped or working, and in a
## climate plant, which units' fans turn; and the gas alarms.
func _show_climate() -> void:
	for key: String in built:
		_show_climate_in(int(key.get_slice(":", 0)), built[key])
		_show_gas_in(int(key.get_slice(":", 0)), built[key])


## A hazard's warning: lights flicker before a trip, fans wind down before a fault; doors and gas
## alarms show their state.
func _on_hazard_warning(hazard: Dictionary) -> void:
	var seconds: float = hazard["remaining"]
	for key: String in built:
		var id := int(key.get_slice(":", 0))
		var circuit := power.circuit(id, int(key.get_slice(":", 1)))
		match hazard["kind"]:
			"breaker":
				if circuit == hazard["target"]:
					built[key].flicker(seconds)
				# A hall flickers with its own breaker, or with the set's, which feeds it.
				for hall: int in built[key].sections:
					if hazard["target"] in [circuit, PowerSystem.hall_circuit(id, hall)]:
						built[key].sections[hall].flicker(seconds)
			"unit_trip":
				if power.has_breaker(circuit) and power._head(circuit) == hazard["target"]:
					built[key].flicker(seconds)
					for section: Area in built[key].sections.values():
						section.flicker(seconds)
			"climate":
				if id == hazard["target"]:
					built[key].wind_down(climate.units[id][hazard["unit"]]["number"], seconds)
	_show_hazards()


## Every door, gate and gas alarm standing, as the hazards now have them.
func _show_hazards() -> void:
	for index: int in doors:
		doors[index].set_lockdown(storyteller.doorway_state(index))
	for key: String in built:
		var node: Area = built[key]
		if node.gate_door != null:
			node.gate_door.set_lockdown(storyteller.gate_state(int(key.get_slice(":", 0))))
		_show_gas_in(int(key.get_slice(":", 0)), node)


## The gas alarm of an area: sounding from the pre-discharge warning until the discharge is over, its
## beacons turning while there is gas.
func _show_gas_in(id: int, node: Area) -> void:
	var warned := storyteller.hazards.any(func(h: Dictionary) -> bool: return h["kind"] == "gas" and h["target"] == id and h["phase"] == "WARNING")
	var gas: float = climate.gas.get(id, 0.0)
	var alarm: GasAlarm = node.get_node_or_null("GasAlarm")
	if alarm == null:
		if not warned and gas <= 0.0:
			return
		alarm = GasAlarm.new()
		alarm.name = "GasAlarm"
		var footprint: Rect2i = plan.areas[id]["footprint"]
		alarm.size = Vector2(footprint.size) * AreaLayout.CELL_SIZE
		alarm.position = Vector3(alarm.size.x, 0.0, alarm.size.y) * 0.5
		alarm.sounder_stream = AreaBuilder.sounder_stream()
		node.add_child(alarm)
	alarm.show_state(warned or climate.discharging.has(id), gas)
	if not warned and gas <= 0.0:
		alarm.name = "GasAlarmSilenced"
		alarm.queue_free()


func _show_climate_in(id: int, node: Area) -> void:
	node.show_temperature(climate.temperature.get(id, ClimateSystem.AMBIENT))
	node.set_overheated(climate.tripped.has(id))
	for section: Area in node.sections.values():
		section.show_temperature(climate.temperature.get(id, ClimateSystem.AMBIENT))
	if not node.sections.is_empty():
		node.storage_pool.show_power(node.storage_pool.hall_powered, node.overheated)
	if climate.units.has(id):
		var running := {}
		for i in climate.units[id].size():
			running[climate.units[id][i]["number"]] = climate.fans_running(id, i)
		node.show_air_units(running)


## An area grown hot: each of its terminals prints the warning.
func _warn(id: int, celsius: float) -> void:
	for key: String in built:
		if int(key.get_slice(":", 0)) == id:
			for terminal in built[key].terminals:
				if terminal.powered:
					terminal.console.print_line("THERMAL WARNING: ROOM AT %d C." % roundi(celsius))
