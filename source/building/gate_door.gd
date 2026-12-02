class_name GateDoor
extends Node3D
## The large door across the middle of a sector gate (docs/area_design.md section 18): two heavy
## steel leaves, parting from the middle into the wall either side. It is self-powered, and worked
## from a control panel on each side of it, beside the opening: E at the panel's button opens a shut
## door or shuts an open one. It moves slowly; closing, it stops and opens again rather than close
## on the player. A locked gate does not open until its lock is released, and carries the lock's
## serial plate and lamp like a locked door. Local Z is the direction through the door.

const OPENING_WIDTH := 5.0
const OPENING_HEIGHT := AreaLayout.GATE_OPENING_HEIGHT
const LEAF_THICKNESS := 0.4
## Seconds to open or close.
const MOTION_SECONDS := 12.0
## Leaves run this far past the side of the opening, so their edges end inside the walls.
const OVERRUN := 0.04
const PANEL_OFFSET := OPENING_WIDTH * 0.5 + 0.7
const STEEL := Color(0.3, 0.31, 0.32)
const LAMP_LOCKED := Color(0.9, 0.1, 0.05)
const LAMP_MOVING := Color(0.95, 0.6, 0.05)
const LAMP_READY := Color(0.1, 0.9, 0.2)

var locked := false
## The lock's serial, on a plate above the door (0 for a gate never locked).
var serial := 0
## Distance from the door to the wall faces either side.
var wall_face := 0.625
## The sectors beyond each face: [seen from the -Z side, seen from the +Z side], named above the door.
var beyond := []
var player: Node3D
## The motor's sound while it moves, and the clunk as it stops (given by the builder).
var motor_stream: AudioStream
var clunk_stream: AudioStream
## 0 shut, 1 open.
var opening := 0.0
## +1 opening, -1 closing, 0 still.
var _motion := 0
var _leaves: Array[AnimatableBody3D] = []
var _lamp := StandardMaterial3D.new()
var _motor := AudioStreamPlayer3D.new()
var _clunk := AudioStreamPlayer3D.new()
## A sector lockdown (design specification section 2.4): "", "WARNING" (klaxon, amber lamp
## flashing) or "SEALED" (the door shuts and will not be worked). The klaxon is given by the builder.
var lockdown := ""
var klaxon_stream: AudioStream
var _klaxon := AudioStreamPlayer3D.new()
var _flash := 0.0


func _ready() -> void:
	for side in [-1.0, 1.0]:
		var leaf := AnimatableBody3D.new()
		var width := OPENING_WIDTH * 0.5 + OVERRUN
		leaf.add_child(_box(Vector3(width, OPENING_HEIGHT, LEAF_THICKNESS), STEEL))
		# Unseen, a larger shadow caster running into the walls, floor and lintel (as SlidingDoor's).
		leaf.add_child(SlidingDoor.shadow_caster(Vector3(width, OPENING_HEIGHT, LEAF_THICKNESS)))
		# A hazard band across each face, at hip height.
		for face in [-1.0, 1.0]:
			var band := _box(Vector3(width, 0.25, 0.01), AreaLayout.HAZARD_YELLOW)
			band.position = Vector3(0.0, -OPENING_HEIGHT * 0.5 + 1.0, face * (LEAF_THICKNESS * 0.5 + 0.005))
			leaf.add_child(band)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(width, OPENING_HEIGHT, LEAF_THICKNESS)
		shape.shape = box
		leaf.add_child(shape)
		leaf.set_meta("side", side)
		add_child(leaf)
		_leaves.append(leaf)
	_place_leaves()

	_lamp.emission_enabled = true
	_lamp.emission_energy_multiplier = 3.0
	for face in [-1.0, 1.0]:
		_add_panel(face)
		if beyond.size() == 2:
			var label := Sign.make(str(beyond[0 if face < 0.0 else 1]), 0.18, Color(0.08, 0.08, 0.08), Color(0.86, 0.85, 0.8))
			label.position = Vector3(0.0, OPENING_HEIGHT + 0.0, face * (wall_face + 0.04))
			label.rotation.y = 0.0 if face > 0.0 else PI
			add_child(label)
		if serial > 0:
			var plate := Sign.make("SERIAL %05d" % serial, 0.06, Color(0.92, 0.9, 0.85), Color(0.12, 0.12, 0.12))
			plate.position = Vector3(face * PANEL_OFFSET, 2.05, face * (wall_face + 0.04))
			plate.rotation.y = 0.0 if face > 0.0 else PI
			add_child(plate)
	_motor.stream = motor_stream
	_motor.pitch_scale = 1.8
	_motor.volume_db = -6.0
	_motor.unit_size = 6.0
	_motor.position.y = OPENING_HEIGHT
	add_child(_motor)
	_clunk.stream = clunk_stream
	_clunk.volume_db = 4.0
	_clunk.unit_size = 6.0
	add_child(_clunk)
	_klaxon.stream = klaxon_stream
	_klaxon.unit_size = 8.0
	_klaxon.position.y = OPENING_HEIGHT + 0.5
	add_child(_klaxon)
	_show_lamp()


## A lockdown's state at this gate: the klaxon through the warning; sealed, the door shuts.
func set_lockdown(state: String) -> void:
	if state == lockdown:
		return
	lockdown = state
	if state == "WARNING" and klaxon_stream != null:
		_klaxon.play()
	else:
		_klaxon.stop()
	_show_lamp()


## A panel on the wall face beside the opening: a grey box with the lamp above its button.
func _add_panel(face: float) -> void:
	var panel := StaticBody3D.new()
	panel.position = Vector3(face * PANEL_OFFSET, 1.3, face * (wall_face + 0.08))
	panel.rotation.y = 0.0 if face > 0.0 else PI
	panel.add_child(_box(Vector3(0.45, 0.6, 0.16), Color(0.45, 0.46, 0.44)))
	var lamp_mesh := BoxMesh.new()
	lamp_mesh.size = Vector3(0.1, 0.06, 0.02)
	lamp_mesh.material = _lamp
	var lamp := MeshInstance3D.new()
	lamp.mesh = lamp_mesh
	lamp.position = Vector3(0.0, 0.18, 0.09)
	panel.add_child(lamp)
	var button := _box(Vector3(0.14, 0.14, 0.04), Color(0.15, 0.15, 0.15))
	button.position = Vector3(0.0, -0.05, 0.09)
	panel.add_child(button)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.45, 0.6, 0.2)
	shape.shape = box
	panel.add_child(shape)
	panel.set_meta("press", press)
	add_child(panel)


## The panel's button: opens a shut gate, shuts an open one; nothing while it moves.
func press() -> void:
	if _motion != 0:
		return
	if locked or lockdown == "SEALED":
		_clunk.play()
		return
	_motion = 1 if opening < 0.5 else -1
	_motor.play()
	_show_lamp()


func unlock() -> void:
	locked = false
	_show_lamp()


func is_open() -> bool:
	return opening > 0.0


func _physics_process(delta: float) -> void:
	if lockdown == "WARNING":
		_flash += delta
		_show_lamp()
	# Sealed, an open door shuts (opening again rather than close on the player, then trying again).
	if lockdown == "SEALED" and _motion == 0 and opening > 0.0:
		_motion = -1
		_motor.play()
		_show_lamp()
	if _motion == 0:
		return
	if _motion < 0 and _player_in_opening():
		_motion = 1
	opening = clampf(opening + _motion * delta / MOTION_SECONDS, 0.0, 1.0)
	_place_leaves()
	if opening == 0.0 or opening == 1.0:
		_motion = 0
		_motor.stop()
		_clunk.play()
		_show_lamp()


func _player_in_opening() -> bool:
	if player == null:
		return false
	var local := to_local(player.global_position)
	return absf(local.x) < OPENING_WIDTH * 0.5 + 0.3 and absf(local.z) < LEAF_THICKNESS + 0.5


func _place_leaves() -> void:
	for leaf in _leaves:
		var side: float = leaf.get_meta("side")
		var shut := side * (OPENING_WIDTH * 0.25 + OVERRUN * 0.5)
		leaf.position = Vector3(shut + side * opening * (OPENING_WIDTH * 0.5 + OVERRUN), OPENING_HEIGHT * 0.5, 0.0)


static func _box(size: Vector3, colour: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	return instance


## Red while locked, amber while moving, green while it can be worked.
func _show_lamp() -> void:
	var colour := LAMP_LOCKED if locked or lockdown == "SEALED" else (LAMP_MOVING if _motion != 0 or lockdown == "WARNING" else LAMP_READY)
	_lamp.albedo_color = colour
	_lamp.emission = colour
	_lamp.emission_energy_multiplier = 0.0 if lockdown == "WARNING" and fmod(_flash, 0.8) >= 0.4 else 3.0
