class_name Breathing
extends CanvasLayer
## The operator's breathing in gas (design specification section 2.4). Exposure builds while the
## player stands in carbon dioxide, faster the more there is: after SYMPTOMS seconds of a full
## discharge the edges of the view darken and the breathing labours; at LETHAL the player dies. Out of
## the gas it falls back to nothing over RECOVERY seconds. After a death the view comes back from black.

signal died

const SYMPTOMS := 10.0
const LETHAL := 40.0
const RECOVERY := 20.0
## Gas below this share of a full discharge does no harm.
const HARMLESS := 0.1
const SHADER := "
shader_type canvas_item;
uniform float strength = 0.0;
uniform float black = 0.0;
void fragment() {
	// Darkness closing in from the edges, the centre last.
	float edge = length((UV - 0.5) * vec2(1.6, 1.0));
	float dark = smoothstep(0.85 - strength * 0.85, 1.15 - strength * 0.6, edge) * min(strength * 1.6, 1.0);
	COLOR = vec4(0.0, 0.0, 0.0, max(dark, black));
}
"

## Seconds of full exposure taken.
var exposure := 0.0
var _material := ShaderMaterial.new()
var _rect := ColorRect.new()
var _sound := AudioStreamPlayer.new()
var _black := 0.0


func _ready() -> void:
	layer = 2
	var shader := Shader.new()
	shader.code = SHADER
	_material.shader = shader
	_rect.material = _material
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.visible = false
	add_child(_rect)
	_sound.stream = AreaBuilder.breath_stream()
	add_child(_sound)


## Breathes for the given seconds in air holding the given share of a full discharge.
func breathe(gas: float, delta: float) -> void:
	if gas >= HARMLESS:
		exposure += delta * clampf(gas * 1.5, 0.2, 1.0)
	else:
		exposure = maxf(exposure - delta * LETHAL / RECOVERY, 0.0)
	var strength := clampf((exposure - SYMPTOMS) / (LETHAL - SYMPTOMS), 0.0, 1.0)
	if exposure >= LETHAL:
		exposure = 0.0
		strength = 0.0
		_black = 1.0
		died.emit()
	_black = maxf(_black - delta / 4.0, 0.0)
	_rect.visible = strength > 0.0 or _black > 0.0
	_material.set_shader_parameter("strength", strength)
	_material.set_shader_parameter("black", _black)
	if strength > 0.0:
		_sound.volume_db = linear_to_db(lerpf(0.25, 1.0, strength))
		_sound.pitch_scale = lerpf(1.0, 1.35, strength)
		if not _sound.playing:
			_sound.play()
	elif _sound.playing:
		_sound.stop()
