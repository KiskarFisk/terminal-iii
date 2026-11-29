extends Node
## Walks the player up both flights of the first stair core, as a player holding W would,
## and back down the second, and checks the heights reached. Physics runs, so this is a
## scene, run headless: godot --headless --path . res://tests/stair_climb_test.tscn -- --seed=N

const TOLERANCE := 0.1

var main: Node3D
var failures := 0


func _ready() -> void:
	main = load("res://source/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var plan: BuildingPlan = main.plan
	var core: Dictionary = plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "stair_core")[0]
	var layout := AreaLayout.for_area(plan, core, core["level"])
	var origin: Vector3 = main.building.area_origin(core, core["level"])

	for flight in layout.flights:
		var direction: Vector3 = flight["direction"]
		var start: Vector3 = origin + flight["start"] + Vector3.UP * flight["base"]
		var reached := await _walk(start - direction * 0.5, direction, 300)
		_verify(absf(reached - (origin.y + flight["base"] + flight["rise"])) < TOLERANCE,
			"up a flight from %.2f to %.2f m (reached %.2f m)" % [origin.y + flight["base"], origin.y + flight["base"] + flight["rise"], reached])

	var second: Dictionary = layout.flights[1]
	var down: Vector3 = -second["direction"]
	var top: Vector3 = origin + second["start"] + second["direction"] * (second["run"] + 0.5) + Vector3.UP * (second["base"] + second["rise"])
	var bottom := await _walk(top, down, 300)
	_verify(absf(bottom - (origin.y + second["base"])) < TOLERANCE,
		"down a flight to the half landing at %.2f m (reached %.2f m)" % [origin.y + second["base"], bottom])

	var step: AudioStream = main.player._footstep_player.stream
	_verify(step != null and step.resource_path.contains("stone"), "footsteps on the stair sound of bare concrete (%s)" % (step.resource_path if step != null else "none"))
	print("STAIR CLIMB TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(failures)


## Places the player at `from`, facing `direction`, holds W for the given number of physics
## frames, and returns the height reached.
func _walk(from: Vector3, direction: Vector3, frames: int) -> float:
	main.player.global_position = from + Vector3.UP * 0.05
	main.player.rotation.y = atan2(-direction.x, -direction.z)
	main.building.update_now()
	for i in 10:
		await get_tree().physics_frame
	_press(KEY_W, true)
	for i in frames:
		await get_tree().physics_frame
	_press(KEY_W, false)
	return main.player.global_position.y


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
