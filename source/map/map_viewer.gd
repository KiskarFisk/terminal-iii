extends Control
## Shows the plan of an area for any seed: the control room suite (the first area), or with
## K or --kind=maze the corridor maze.
## In the editor: open source/map/map_viewer.tscn and run it with F6.
## Command line: godot --path . res://source/map/map_viewer.tscn -- --seed=N [--output=PATH]
## With --output the plan is saved as a PNG and the program exits (also works with --headless).
## Keys: Left and Right step the seed, R chooses a random seed, K switches the carving
## method, Escape exits.
## A seed can also be typed into the field at the top left and confirmed with Enter.

const LEGEND := "CORRIDOR  ROOM  FIXTURE (YELLOW)  PROP (GREY)  DOORWAY (GREEN)  LOCKED DOOR (RED)\nBASE TERMINAL (DARK GREEN)  BREAKER BOX (ORANGE)  PLAYER START (BLUE)\nLEFT / RIGHT: STEP SEED   R: RANDOM SEED   K: CONTROL SUITE / MAZE   ESCAPE: EXIT"

var seed_value := 1
var maze := false
var _plan := TextureRect.new()
var _seed_field := LineEdit.new()
var _legend := Label.new()


func _ready() -> void:
	var output := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			seed_value = int(argument.trim_prefix("--seed="))
		elif argument == "--kind=maze":
			maze = true
		elif argument.begins_with("--output="):
			output = argument.trim_prefix("--output=")
	if output != "":
		AreaMap.render(_generate(seed_value)).save_png(output)
		print("PLAN SAVED: %s (SEED %d)" % [output, seed_value])
		for unused in [_plan, _seed_field, _legend]:
			unused.free()
		get_tree().quit()
		return

	set_anchors_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	_plan.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plan.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_plan.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_plan.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_plan)
	_seed_field.position = Vector2(16, 16)
	_seed_field.custom_minimum_size = Vector2(240, 0)
	_seed_field.text_submitted.connect(func(text: String) -> void:
		show_seed(int(text))
		_seed_field.release_focus())
	add_child(_seed_field)
	_legend.text = LEGEND
	_legend.position = Vector2(16, 56)
	add_child(_legend)
	show_seed(seed_value)


func show_seed(value: int) -> void:
	seed_value = value
	_seed_field.text = str(value)
	_plan.texture = ImageTexture.create_from_image(AreaMap.render(_generate(value)))


func _generate(value: int) -> AreaLayout:
	return AreaLayout.generate(value) if maze else AreaLayout.generate_control_suite(value)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	match event.physical_keycode:
		KEY_LEFT:
			show_seed(seed_value - 1)
		KEY_RIGHT:
			show_seed(seed_value + 1)
		KEY_R:
			show_seed(randi())
		KEY_K:
			maze = not maze
			show_seed(seed_value)
		KEY_ESCAPE:
			get_tree().quit()
