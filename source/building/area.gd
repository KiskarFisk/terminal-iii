class_name Area
extends Node3D
## One area of the building at run time. Holds its single power circuit: the
## breaker box switches every powered thing in the area (lights, indicator
## lamps, terminals, machinery sounds) on or off together (design specification section 2.3).

signal power_changed(powered: bool)

## Breaker handle height on the cabinet, on and off.
const HANDLE_ON_Y := 0.06
const HANDLE_OFF_Y := -0.06

var powered := true
var lights: Array[Light3D] = []
## Emissive materials that go dark without power; each carries its lit energy in meta "energy".
var lamp_materials: Array[StandardMaterial3D] = []
var terminals: Array[Terminal] = []
## Sounds of powered machinery, which fall silent without power.
var sounds: Array[AudioStreamPlayer3D] = []
## Lamp materials (also in lamp_materials) that flicker at random while the area has power, as
## the status lamps of working equipment do.
var blinking: Array[StandardMaterial3D] = []
var breaker_handle: Node3D

var _blink_wait := 0.0


func _process(delta: float) -> void:
	if blinking.is_empty() or not powered:
		return
	_blink_wait -= delta
	if _blink_wait > 0.0:
		return
	_blink_wait = randf_range(0.1, 0.4)
	var material := blinking[randi() % blinking.size()]
	material.emission_energy_multiplier = 0.0 if material.emission_energy_multiplier > 0.0 else material.get_meta("energy")


func toggle_power() -> void:
	set_powered(not powered)


func set_powered(on: bool) -> void:
	powered = on
	for light in lights:
		light.visible = on
	for material in lamp_materials:
		material.emission_energy_multiplier = material.get_meta("energy") if on else 0.0
	for terminal in terminals:
		terminal.set_powered(on)
	for sound in sounds:
		sound.stream_paused = not on
	if breaker_handle != null:
		breaker_handle.position.y = HANDLE_ON_Y if on else HANDLE_OFF_Y
	power_changed.emit(on)
