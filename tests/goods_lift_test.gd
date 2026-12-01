extends Node
## Rides the first plant room's goods lift: calls it to the ground floor, opens the gates by hand,
## checks it will not move with them open, shuts them, rides down to the plant level and walks out.
## Then stops the plant room's units and checks the lift no longer answers.
## Physics runs, so this is a scene: godot --headless --path . res://tests/goods_lift_test.tscn

const TOLERANCE := 0.15

var failures := 0


func _ready() -> void:
	Engine.set_meta("building_seed", 0)
	var main: Node3D = load("res://source/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var building: Building = main.building
	var plan := building.plan
	var first := plan.plant_serving(plan.areas[0]["id"])
	var lift: GoodsLift = building.lifts.filter(func(l: Lift) -> bool:
		return l is GoodsLift and plan.areas[l.get_meta("core")]["plant"] == first)[0]
	var height := BuildingPlan.STOREY_HEIGHT
	var player: Player = main.player
	_verify(lift.powered, "the first plant room's goods lift has power at the start")
	_verify(lift.stops.front() == BuildingPlan.PLANT_LEVEL and lift.stops.has(0), "stops at the plant level and the ground floor (%s)" % [lift.stops])

	# At the ground floor, call the car; it arrives with its gates shut.
	_place(main, player, lift.to_global(Vector3(0.0, 0.05, 3.6)), lift)
	lift.request(0)
	await _until(func() -> bool: return lift._at_level() == 0 and lift._state == "IDLE", 3000)
	_verify(lift._at_level() == 0 and lift._gate == 0.0, "car at the ground floor, gates shut")
	lift.operate_gate(0)
	await _until(func() -> bool: return lift._gate == 1.0, 400)
	_verify(lift._gate == 1.0, "gates opened by hand")

	# In the car, with the gates open, it does not move.
	_place(main, player, lift.to_global(Vector3(0.0, 0.05, 0.0)), lift)
	lift.request(BuildingPlan.PLANT_LEVEL)
	await _until(func() -> bool: return false, 120)
	_verify(lift._at_level() == 0, "will not move with its gates open")
	lift.operate_gate(0)
	await _until(func() -> bool: return lift._at_level() == BuildingPlan.PLANT_LEVEL and lift._state == "IDLE", 3000)
	_verify(absf(player.global_position.y - BuildingPlan.PLANT_LEVEL * height) < TOLERANCE, "rode down to the plant level (at %.2f m)" % player.global_position.y)

	# Open up and walk out into the lobby.
	lift.operate_gate(BuildingPlan.PLANT_LEVEL)
	await _until(func() -> bool: return lift._gate == 1.0, 400)
	player.rotation.y = lift.rotation.y + PI
	_press(KEY_W, true)
	await _until(func() -> bool: return false, 120)
	_press(KEY_W, false)
	var out := lift.to_local(player.global_position)
	_verify(out.z > GoodsLift.SHAFT_FACE, "walked out onto the plant level landing (at %s)" % out)

	# With every unit of its plant room stopped, it no longer answers.
	for unit in building.power.units:
		if unit["plant"] == first:
			unit["state"] = "STOPPED"
	building.power.changed.emit()
	_verify(not lift.powered, "no power once its plant room's units are stopped")
	lift.request(0)
	_verify(lift._requests.is_empty(), "a call without power goes unanswered")

	print("GOODS LIFT TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(failures)


func _place(main: Node3D, player: Player, at: Vector3, lift: Lift) -> void:
	player.global_position = at
	player.velocity = Vector3.ZERO
	player.rotation.y = lift.rotation.y
	main.building.update_now()


func _until(condition: Callable, frames: int) -> void:
	for i in frames:
		if condition.call():
			return
		await get_tree().physics_frame


func _press(code: Key, down: bool) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.keycode = code
	key.pressed = down
	Input.parse_input_event(key)


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
