extends Node
## Rides the first lift of the first seed that has one: calls it at its lowest stop, walks in,
## sends it to its highest stop, and walks out onto that landing, checking the heights reached.
## Physics runs, so this is a scene: godot --headless --path . res://tests/lift_ride_test.tscn

const TOLERANCE := 0.15

var failures := 0


func _ready() -> void:
	var seed_value := 0
	while _lifts_of(seed_value) == 0:
		seed_value += 1
	Engine.set_meta("building_seed", seed_value)
	var main: Node3D = load("res://source/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var lift: Lift = main.building.lifts[0]
	var power: PowerSystem = main.building.power
	# Power the core's levels and their chains, whatever the supply.
	for level: int in lift.stops:
		var id: int = power.circuit(lift.get_meta("core"), level)
		while id >= 0:
			power.closed[id] = true
			id = power.feeder[id]
	power.changed.emit()
	var height := BuildingPlan.STOREY_HEIGHT
	var bottom: int = lift.stops.front()
	var top: int = lift.stops.back()
	var player: Player = main.player

	# At the lowest landing, call the car, which waits there, and walk in once the doors open.
	_place(main, player, lift.to_global(Vector3(0.0, bottom * height + 0.05, 2.2)), lift)
	lift.request(bottom)
	await _until(func() -> bool: return lift._state == "OPEN", 400)
	_verify(lift._state == "OPEN", "doors open at the lowest stop")
	_place(main, player, lift.to_global(Vector3(0.0, bottom * height + 0.05, 0.0)), lift)
	lift.request(top)
	await _until(func() -> bool: return lift._state == "OPEN" and lift._at_level() == top, 3000)
	var inside := lift.to_local(player.global_position)
	_verify(lift._at_level() == top, "car reached level %d" % top)
	_verify(absf(player.global_position.y - top * height) < TOLERANCE, "rode up to %.2f m (at %.2f m)" % [top * height, player.global_position.y])
	_verify(absf(inside.x) < 1.0 and inside.z > -1.1 and inside.z < 1.2, "still standing in the car")

	# Walk out through the doors onto the landing.
	player.rotation.y = lift.rotation.y + PI
	_press(KEY_W, true)
	await _until(func() -> bool: return false, 150)
	_press(KEY_W, false)
	var out := lift.to_local(player.global_position)
	_verify(out.z > 1.5 and absf(player.global_position.y - top * height) < TOLERANCE, "walked out onto the landing (at %s)" % out)

	print("LIFT RIDE TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(failures)


func _lifts_of(seed_value: int) -> int:
	var plan := BuildingPlan.generate(seed_value)
	var count := 0
	for core in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "stair_core"):
		count += AreaLayout.core_placements(plan, core)["lifts"].size()
	return count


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
