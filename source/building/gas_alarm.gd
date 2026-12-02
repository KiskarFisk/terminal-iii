class_name GasAlarm
extends Node3D
## The fire suppression alarm in a protected area (docs/area_design.md section 8.2): red beacons
## turning at the ceiling and the sounder, from the pre-discharge warning until the gas is gone; and
## while the gas is there, the cold white haze of the discharge, thinning as it is purged.

## The area's size, m (x and z), and the stream of the sounder (given by the building).
var size := Vector2(10.0, 10.0)
var sounder_stream: AudioStream
var _light := OmniLight3D.new()
var _sounder := AudioStreamPlayer3D.new()
var _fog := FogVolume.new()
var _fog_material := FogMaterial.new()
var _time := 0.0


func _ready() -> void:
	var beacon := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.12
	mesh.bottom_radius = 0.12
	mesh.height = 0.2
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.9, 0.08, 0.04)
	red.emission_enabled = true
	red.emission = Color(1.0, 0.1, 0.05)
	red.emission_energy_multiplier = 2.0
	mesh.material = red
	beacon.mesh = mesh
	beacon.position.y = 2.9
	add_child(beacon)
	_light.light_color = Color(1.0, 0.12, 0.05)
	_light.omni_range = clampf(maxf(size.x, size.y) * 0.6, 6.0, 20.0)
	_light.position.y = 2.7
	add_child(_light)
	_sounder.stream = sounder_stream
	_sounder.unit_size = 8.0
	_sounder.position.y = 2.8
	add_child(_sounder)
	_fog_material.albedo = Color(0.92, 0.94, 0.96)
	_fog_material.density = 0.0
	_fog.material = _fog_material
	_fog.size = Vector3(size.x, 3.5, size.y)
	_fog.position.y = 1.75
	add_child(_fog)


## Sounding (beacons and sounder) or silent, and the gas in the area (a share of a full discharge).
func show_state(sounding: bool, gas: float) -> void:
	if sounding and not _sounder.playing and _sounder.is_inside_tree():
		_sounder.play()
	elif not sounding:
		_sounder.stop()
	_light.visible = sounding or gas > 0.0
	_fog_material.density = gas * 0.2


func _process(delta: float) -> void:
	_time += delta
	# A turning beacon: the light sweeps past in bright pulses.
	_light.light_energy = 4.0 * pow(maxf(sin(_time * 6.0), 0.0), 4.0)
