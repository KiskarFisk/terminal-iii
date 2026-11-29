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
var breaker_handle: Node3D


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
