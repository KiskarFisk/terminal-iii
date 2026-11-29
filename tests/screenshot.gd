extends Node
## Runs the main scene, waits for lighting to settle, saves a screenshot and exits.
## Run: godot --path . res://tests/screenshot.tscn -- --seed=N --output=C:/path/image.png [--yaw=DEGREES] [--terminal]
## --terminal locks the view to the base terminal and enters HELP.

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
	if OS.get_cmdline_user_args().has("--terminal"):
		main.player.enter_terminal(main.base_terminal)
		main.base_terminal.console.submit_text("HELP")
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(output)
	print("SCREENSHOT SAVED: " + output)
	get_tree().quit()
