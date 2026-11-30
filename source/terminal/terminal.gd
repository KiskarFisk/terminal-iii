class_name Terminal
extends Node3D
## A terminal in the building: a desk and monitor built from boxes, whose screen
## shows TERMINAL's display pipeline rendered into an off-screen viewport.
## The screen faces +Z. Only terminals near the player render live (design
## specification section 4.3); distant screens keep their last frame.

const SCREEN_RESOLUTION := 1024
const SCREEN_SIZE := 0.32
const SCREEN_CENTRE := Vector3(0.0, 0.96, 0.162)
## Distance of the locked view from the screen; the screen fills most of the view.
const VIEW_DISTANCE := 0.3
const LIVE_DISTANCE := 12.0
const CASING_LAYER := 2
const SCREEN_EMISSION := 1.2

var designation := "TERMINAL"
var phosphor_name := "P39"
## Lines printed each time the terminal starts; defaults to the designation and a ready message.
var startup_lines: Array = []
var console := Console.new()
var interpreter: CommandInterpreter
var powered := true
## False for a terminal of a storage hall's pool, which stands in the hall's own instanced casing.
var with_casing := true

var _screen_viewport := SubViewport.new()
var _display := DisplayController.new()
var _viewports: Array[Node] = []
var _live := true
var _screen_material := StandardMaterial3D.new()
var _glow := OmniLight3D.new()


func _ready() -> void:
	console.designation = designation
	add_child(console)
	interpreter = CommandInterpreter.new(console)

	_screen_viewport.size = Vector2i(SCREEN_RESOLUTION, SCREEN_RESOLUTION)
	_screen_viewport.disable_3d = true
	_screen_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_screen_viewport)
	_display.text_buffer = console.text_buffer
	_display.phosphor_name = phosphor_name
	_screen_viewport.add_child(_display)
	_display.set_face(Vector2.ZERO, Vector2(SCREEN_RESOLUTION, SCREEN_RESOLUTION))
	_viewports = find_children("*", "SubViewport", true, false)

	_build_model()
	_start()


## Without power the screen and its glow go dark and the console stops. When power
## returns the terminal starts again from a cleared screen, as a real one would.
func set_powered(on: bool) -> void:
	if on == powered:
		return
	powered = on
	_screen_material.emission_energy_multiplier = SCREEN_EMISSION if on else 0.0
	_glow.visible = on
	console.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	if on:
		_start()


func _start() -> void:
	console.clear_screen()
	var lines := startup_lines if not startup_lines.is_empty() else [designation, "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""]
	console.print_lines(lines)


func view_transform() -> Transform3D:
	var screen := global_transform * SCREEN_CENTRE
	var eye := screen + global_basis.z * VIEW_DISTANCE
	return Transform3D(Basis.looking_at(screen - eye, Vector3.UP), eye)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var live := powered and camera.global_position.distance_to(global_position) < LIVE_DISTANCE
	if live == _live:
		return
	_live = live
	var mode := SubViewport.UPDATE_ALWAYS if live else SubViewport.UPDATE_DISABLED
	for viewport: SubViewport in _viewports:
		viewport.render_target_update_mode = mode
	# Nothing to draw into a screen not rendering: the text is uploaded when it renders again.
	_display.process_mode = Node.PROCESS_MODE_INHERIT if live else Node.PROCESS_MODE_DISABLED


static func _box(size: Vector3, colour: Color, position: Vector3) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	box.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = box
	instance.position = position
	return instance


## Desk, monitor and keyboard. The monitor and keyboard sit on a render layer the screen's own
## glow does not light; a light source that close would flood its own casing.
const CASING_PARTS := [
	{"size": Vector3(1.2, 0.75, 0.7), "colour": Color(0.35, 0.34, 0.31), "position": Vector3(0.0, 0.375, 0.0), "casing_layer": false},
	{"size": Vector3(0.45, 0.42, 0.42), "colour": Color(0.6, 0.58, 0.52), "position": Vector3(0.0, 0.96, -0.05), "casing_layer": true},
	{"size": Vector3(0.5, 0.03, 0.18), "colour": Color(0.5, 0.49, 0.45), "position": Vector3(0.0, 0.765, 0.22), "casing_layer": true},
]
const COLLISION_SIZE := Vector3(1.2, 1.17, 0.7)
const COLLISION_CENTRE := Vector3(0.0, 0.585, 0.0)


## Desk, monitor and keyboard, with collision, added to the given node (screen facing +Z).
## Shared by working terminals and the dead consoles of the control room. Returns the body.
static func add_casing(parent: Node3D) -> StaticBody3D:
	for part: Dictionary in CASING_PARTS:
		var box := _box(part["size"], part["colour"], part["position"])
		if part["casing_layer"]:
			box.layers = CASING_LAYER
		parent.add_child(box)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = COLLISION_SIZE
	shape.shape = box_shape
	shape.position = COLLISION_CENTRE
	body.add_child(shape)
	parent.add_child(body)
	return body


## A screen-sized quad on the casing.
static func screen_quad(material: Material) -> MeshInstance3D:
	var screen_mesh := QuadMesh.new()
	screen_mesh.size = Vector2(SCREEN_SIZE, SCREEN_SIZE)
	screen_mesh.material = material
	var screen := MeshInstance3D.new()
	screen.mesh = screen_mesh
	screen.position = SCREEN_CENTRE
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return screen


func _build_model() -> void:
	if with_casing:
		add_casing(self).set_meta("terminal", self)

	var screen_material := _screen_material
	screen_material.albedo_color = Color.BLACK
	screen_material.roughness = 0.35
	screen_material.emission_enabled = true
	screen_material.emission = Color.WHITE
	screen_material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	screen_material.emission_texture = _screen_viewport.get_texture()
	screen_material.emission_energy_multiplier = SCREEN_EMISSION
	var screen := screen_quad(screen_material)
	# Out of global illumination, as with the area's fixtures: the glow light carries it.
	screen.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(screen)

	var phosphor := phosphor_colour(phosphor_name)
	var glow := _glow
	glow.position = SCREEN_CENTRE + Vector3(0.0, 0.0, 0.5)
	glow.light_color = phosphor
	glow.light_energy = 0.12
	glow.omni_range = 2.0
	glow.light_specular = 0.0
	glow.light_cull_mask = ~CASING_LAYER
	add_child(glow)


static func phosphor_colour(phosphor: String) -> Color:
	var rgb: Array = DisplayController.phosphors()[phosphor]["linear_rgb"]
	return Color(rgb[0], rgb[1], rgb[2]).linear_to_srgb()


## Becomes another terminal: a pooled screen moved to a storage terminal starts afresh as that one.
func reassign(new_designation: String, lines: Array) -> void:
	designation = new_designation
	console.designation = new_designation
	startup_lines = lines
	if powered:
		_start()
