extends Node
## Runs the main scene, waits for lighting to settle, saves a screenshot and exits.
## Run: godot --path . res://tests/screenshot.tscn -- --seed=N --output=C:/path/image.png [--yaw=DEGREES] [--terminal] [--unpowered] [--breaker] [--noclip]
## --terminal locks the view to the base terminal and enters HELP. --unpowered switches the area off.
## --breaker stands at the breaker box and presses E.
## --noclip opens the development console, enters NOCLIP ON and rises above the ceiling.
## --doorway stands before the control room's first unlocked doorway and opens the door
## (with --closed, leaves it shut).

const SETTLE_FRAMES := 90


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
		main.base_terminal.console.submit_text("HELP")
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(output)
	print("SCREENSHOT SAVED: " + output)
	get_tree().quit()
