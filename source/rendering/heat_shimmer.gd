class_name HeatShimmer
extends CanvasLayer
## The one effect of heat on the player (docs/area_design.md section 9.1.1): in a hot area, a faint
## ripple over the view, rising from the floor, stronger the hotter the area. Nothing else: heat
## never harms the operator.

## °C at which the shimmer begins, and at which it is at its strongest.
const FROM := ClimateSystem.WARNING - 2.0
const FULL := ClimateSystem.TRIP + 8.0

const SHADER := "
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float strength = 0.0;
void fragment() {
	// Stronger toward the foot of the view, where the heat rises from the equipment and floor.
	float rise = mix(0.4, 1.0, SCREEN_UV.y);
	vec2 wobble = vec2(sin(SCREEN_UV.y * 90.0 + TIME * 3.1) + sin(SCREEN_UV.y * 37.0 - TIME * 1.7),
		cos(SCREEN_UV.x * 70.0 + TIME * 2.3)) * 0.0016 * strength * rise;
	COLOR = texture(screen, SCREEN_UV + wobble);
}
"

var _material := ShaderMaterial.new()
var _rect := ColorRect.new()


func _ready() -> void:
	layer = 1
	var shader := Shader.new()
	shader.code = SHADER
	_material.shader = shader
	_rect.material = _material
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.visible = false
	add_child(_rect)


## Follows the temperature where the player stands.
func show_temperature(celsius: float) -> void:
	var strength := clampf((celsius - FROM) / (FULL - FROM), 0.0, 1.0)
	_rect.visible = strength > 0.0
	_material.set_shader_parameter("strength", strength)
