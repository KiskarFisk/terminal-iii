extends Control
## Shows the building plan for any seed, one level at a time, with each area's designation.
## In the editor: open source/map/building_viewer.tscn and run it with F6.
## Command line: godot --path . res://source/map/building_viewer.tscn -- --seed=N [--output=PATH]
## With --output every level is saved as PATH_LEVEL_n.png and the program exits (works with
## --headless; the designations are not drawn into the files).
## Keys: Left and Right step the seed, Up and Down change level, R chooses a random seed,
## F fits the plan to the window, Escape exits. The mouse wheel zooms about the pointer and
## dragging with any button pans. A seed can also be typed into the field at the top left.

const PIXELS_PER_CELL := 4
const ZOOM_STEP := 1.15

var seed_value := 1
var level := 0
var plan: BuildingPlan
var _plan_view := TextureRect.new()
var _labels := Control.new()
var _seed_field := LineEdit.new()
var _heading := Label.new()
## Screen pixels per plan image pixel, and the screen position of the image's top-left corner.
var _view_scale := 1.0
var _view_offset := Vector2.ZERO


func _ready() -> void:
	var output := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			seed_value = int(argument.trim_prefix("--seed="))
		elif argument.begins_with("--output="):
			output = argument.trim_prefix("--output=")
	if output != "":
		plan = BuildingPlan.generate(seed_value)
		for index in plan.level_count:
			var path := "%s_LEVEL_%d.png" % [output.trim_suffix(".png"), index]
			BuildingMap.render(plan, index, PIXELS_PER_CELL).save_png(path)
			print("PLAN SAVED: " + path)
		_print_areas()
		for unused in [_plan_view, _labels, _seed_field, _heading]:
			unused.free()
		get_tree().quit()
		return

	var background := ColorRect.new()
	background.color = Color.BLACK
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	_plan_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_plan_view.stretch_mode = TextureRect.STRETCH_SCALE
	_plan_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_plan_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_plan_view)
	_labels.set_anchors_preset(Control.PRESET_FULL_RECT)
	_labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_labels)
	_seed_field.position = Vector2(16, 16)
	_seed_field.custom_minimum_size = Vector2(240, 0)
	_seed_field.text_submitted.connect(func(text: String) -> void:
		show_plan(int(text), level)
		_seed_field.release_focus())
	add_child(_seed_field)
	_heading.position = Vector2(16, 56)
	_heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_heading)
	resized.connect(_fit)
	show_plan(seed_value, 0)


func show_plan(value: int, shown_level: int) -> void:
	var new_seed := value != seed_value or plan == null
	seed_value = value
	plan = BuildingPlan.generate(value)
	level = clampi(shown_level, 0, plan.level_count - 1)
	_seed_field.text = str(value)
	_heading.text = "LEVEL %d OF %d   %d AREAS   %d DOORWAYS\nLEFT / RIGHT: STEP SEED   UP / DOWN: LEVEL   R: RANDOM SEED   ESCAPE: EXIT\nWHEEL: ZOOM   DRAG: PAN   F: FIT TO WINDOW\nHATCHED: UPPER STOREY OF A TWO-STOREY AREA   WHITE: DOORWAY" % [
		level, plan.level_count - 1, plan.areas.size(), plan.doorways.size()]
	_plan_view.texture = ImageTexture.create_from_image(BuildingMap.render(plan, level, PIXELS_PER_CELL))
	if new_seed:
		_fit()
	else:
		_apply_view()


## Scales the plan to fit the window, centred.
func _fit() -> void:
	if _plan_view.texture == null:
		return
	var image_size := Vector2(_plan_view.texture.get_size())
	_view_scale = minf(size.x / image_size.x, size.y / image_size.y) * 0.95
	_view_offset = (size - image_size * _view_scale) * 0.5
	_apply_view()


func _apply_view() -> void:
	_plan_view.position = _view_offset
	_plan_view.size = Vector2(_plan_view.texture.get_size()) * _view_scale
	_place_labels()


## Designations over the areas, placed where the plan is shown.
func _place_labels() -> void:
	for child in _labels.get_children():
		child.queue_free()
	for area in plan.areas_on(level):
		var label := Label.new()
		label.text = area["designation"]
		label.add_theme_color_override("font_color", Color.BLACK)
		label.add_theme_font_size_override("font_size", 12)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.size = Vector2(240, 16)
		label.position = _view_offset + BuildingMap.area_centre(plan, area, PIXELS_PER_CELL) * _view_scale - label.size * 0.5
		_labels.add_child(label)


func _print_areas() -> void:
	for area in plan.areas:
		print("%-26s levels %d-%d  %s" % [area["designation"], area["level"], area["level"] + area["levels"] - 1, area["footprint"]])


## Keys are taken here, ahead of the interface, so the arrow keys always work unless a seed
## is being typed into the field.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed) or _seed_field.has_focus():
		return
	var handled := true
	match event.physical_keycode:
		KEY_LEFT:
			show_plan(seed_value - 1, level)
		KEY_RIGHT:
			show_plan(seed_value + 1, level)
		KEY_UP:
			show_plan(seed_value, level + 1)
		KEY_DOWN:
			show_plan(seed_value, level - 1)
		KEY_R:
			show_plan(randi(), level)
		KEY_F:
			_fit()
		KEY_ESCAPE:
			get_tree().quit()
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			# Zoom about the pointer, so the point under it stays put.
			var factor := ZOOM_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP
			var pointer: Vector2 = event.position
			_view_offset = pointer - (pointer - _view_offset) * factor
			_view_scale *= factor
			_apply_view()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_seed_field.release_focus()
	elif event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_MIDDLE | MOUSE_BUTTON_MASK_RIGHT):
		_view_offset += event.relative
		_apply_view()
