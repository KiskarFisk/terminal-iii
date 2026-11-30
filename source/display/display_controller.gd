class_name DisplayController
extends Control
## Drives the display pipeline:
##   text buffer -> [1] character generator -> [2] phosphor persistence -> [3] beam and glass.
## Stages 1 and 2 render into SubViewports at the raster resolution of the display profile;
## stage 3 renders at the size of the face assigned by Main (whole window, or a quarter in the overview).
## Each terminal has its own instance with a fixed phosphor (design specification section 9.2).

const PROFILES := {
	"VGA": {"cell": Vector2i(8, 16), "font": "res://data/fonts/font_rom_vga_8x16.png", "ninth_column": false},
	"MDA": {"cell": Vector2i(9, 14), "font": "res://data/fonts/font_rom_mda_9x14.png", "ninth_column": true},
}
const PHOSPHOR_PATH := "res://data/display/phosphor.json"
## Cursor and blink periods in frames at 60 Hz, after the IBM adapters.
const CURSOR_PERIOD_FRAMES := 16
const BLINK_PERIOD_FRAMES := 32

var text_buffer: TextBuffer = null
## Fixed per terminal: P39 (green), P3 (amber), P4 (white).
var phosphor_name: String = "P39"
## Replaces the phosphor emission colour when not zero (linear light).
var emission_override := Vector3.ZERO

## Video text memory as two textures, uploaded straight from the text buffer's byte arrays.
var _code_texture: ImageTexture
var _attribute_texture: ImageTexture
var _generator_viewport: SubViewport
var _generator_rect: ColorRect
var _generator_material: ShaderMaterial
var _persistence_viewports: Array[SubViewport] = []
var _persistence_rects: Array[ColorRect] = []
var _persistence_materials: Array[ShaderMaterial] = []
var _output_rect: ColorRect
var _output_material: ShaderMaterial
var _persistence_seconds: float = 0.04
var _raster_size := Vector2i(512, 512)
var _time: float = 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_code_texture = ImageTexture.create_from_image(Image.create(TextBuffer.COLUMNS, TextBuffer.ROWS, false, Image.FORMAT_R8))
	_attribute_texture = ImageTexture.create_from_image(Image.create(TextBuffer.COLUMNS, TextBuffer.ROWS, false, Image.FORMAT_R8))

	_generator_viewport = _make_viewport("CharacterGenerator")
	_generator_material = _make_material("res://source/display/character_generator.gdshader")
	_generator_rect = _make_rect(_generator_viewport, _generator_material)
	_generator_material.set_shader_parameter("cell_codes", _code_texture)
	_generator_material.set_shader_parameter("cell_attributes", _attribute_texture)

	for index in range(2):
		var viewport := _make_viewport("PhosphorPersistence%d" % index)
		var material := _make_material("res://source/display/phosphor_persistence.gdshader")
		var rect := _make_rect(viewport, material)
		_persistence_viewports.append(viewport)
		_persistence_materials.append(material)
		_persistence_rects.append(rect)
	for index in range(2):
		_persistence_materials[index].set_shader_parameter("current_frame", _generator_viewport.get_texture())
		_persistence_materials[index].set_shader_parameter("previous_frame", _persistence_viewports[1 - index].get_texture())

	_output_material = _make_material("res://source/display/crt_beam.gdshader")
	_output_rect = ColorRect.new()
	_output_rect.name = "BeamAndGlass"
	_output_rect.material = _output_material
	_output_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_output_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_output_rect)
	_output_material.set_shader_parameter("raster", _persistence_viewports[0].get_texture())

	apply_settings()
	Settings.changed.connect(func(_key: String) -> void: apply_settings())


func _make_viewport(viewport_name: String) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.name = viewport_name
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.size = _raster_size
	add_child(viewport)
	return viewport


func _make_material(shader_path: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(shader_path)
	return material


func _make_rect(viewport: SubViewport, material: ShaderMaterial) -> ColorRect:
	var rect := ColorRect.new()
	rect.material = material
	rect.position = Vector2.ZERO
	rect.size = Vector2(_raster_size)
	viewport.add_child(rect)
	return rect


## The phosphor table (data/display/phosphor.json), read once for every display.
static var _phosphor_table := {}


static func phosphors() -> Dictionary:
	if _phosphor_table.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PHOSPHOR_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			_phosphor_table = parsed["phosphors"]
	return _phosphor_table


func apply_settings() -> void:
	var profile_name := str(Settings.get_value("display_profile"))
	if not PROFILES.has(profile_name):
		profile_name = "VGA"
	var profile: Dictionary = PROFILES[profile_name]
	var cell: Vector2i = profile["cell"]
	_raster_size = Vector2i(cell.x * TextBuffer.COLUMNS, cell.y * TextBuffer.ROWS)
	for viewport: SubViewport in [_generator_viewport] + _persistence_viewports:
		viewport.size = _raster_size
	for rect: ColorRect in [_generator_rect] + _persistence_rects:
		rect.size = Vector2(_raster_size)
	_generator_material.set_shader_parameter("font_rom", load(profile["font"]))
	_generator_material.set_shader_parameter("cell_size", cell)
	_generator_material.set_shader_parameter("grid_size", Vector2i(TextBuffer.COLUMNS, TextBuffer.ROWS))
	_generator_material.set_shader_parameter("ninth_column_repeat", profile["ninth_column"])
	_output_material.set_shader_parameter("raster_size", Vector2(_raster_size))

	var phosphor: Dictionary = phosphors().get(phosphor_name, phosphors().get("P39", {}))
	if not phosphor.is_empty():
		var rgb: Array = phosphor["linear_rgb"]
		_output_material.set_shader_parameter("phosphor", emission_override if emission_override != Vector3.ZERO else Vector3(rgb[0], rgb[1], rgb[2]))
		_persistence_seconds = float(phosphor["persistence_seconds"])
	_output_material.set_shader_parameter("scan_lines", bool(Settings.get_value("scan_lines")))
	_output_material.set_shader_parameter("curvature", 0.035 if bool(Settings.get_value("curvature")) else 0.0)
	_output_material.set_shader_parameter("corner_falloff", 0.22 if bool(Settings.get_value("curvature")) else 0.0)


## Place the tube face. The beam pass draws the largest centred square within the rectangle.
func set_face(face_position: Vector2, face_size: Vector2) -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2.ZERO
	size = get_viewport().get_visible_rect().size
	_output_rect.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_output_rect.position = face_position
	_output_rect.size = face_size
	_output_material.set_shader_parameter("rect_size", face_size)


func set_face_visible(shown: bool) -> void:
	_output_rect.visible = shown


func _process(delta: float) -> void:
	_time += delta
	if text_buffer != null and text_buffer.dirty:
		_upload_text()
	var frame := int(_time * 60.0)
	var blink_enabled := bool(Settings.get_value("blink"))
	var cursor_lit := text_buffer != null and text_buffer.cursor_visible and (not blink_enabled or (frame / CURSOR_PERIOD_FRAMES) % 2 == 0)
	_generator_material.set_shader_parameter("cursor_lit", cursor_lit)
	if text_buffer != null:
		_generator_material.set_shader_parameter("cursor_cell", Vector2i(text_buffer.cursor_column, text_buffer.cursor_row))
	_generator_material.set_shader_parameter("blink_lit", not blink_enabled or (frame / BLINK_PERIOD_FRAMES) % 2 == 0)
	var decay := 0.0
	if bool(Settings.get_value("persistence")) and _persistence_seconds > 0.0:
		decay = exp(-delta / _persistence_seconds)
	for material: ShaderMaterial in _persistence_materials:
		material.set_shader_parameter("decay", decay)


func _upload_text() -> void:
	_code_texture.update(Image.create_from_data(TextBuffer.COLUMNS, TextBuffer.ROWS, false, Image.FORMAT_R8, text_buffer.codes))
	_attribute_texture.update(Image.create_from_data(TextBuffer.COLUMNS, TextBuffer.ROWS, false, Image.FORMAT_R8, text_buffer.attributes))
	text_buffer.dirty = false
