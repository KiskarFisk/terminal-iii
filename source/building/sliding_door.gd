class_name SlidingDoor
extends Node3D
## A door in a doorway of the building plan, shared by the two areas it joins. The player
## opens it by hand with E (power is not needed: design specification section 2.3); it slides
## sideways into the wall and closes again by itself once the player is clear of the doorway.
## A locked door does not open. Local Z is the direction through the doorway.

const OPENING_HEIGHT := 2.2
## The panel fills the doorway, up to the lintel, and runs 2 cm into each side wall so that
## its edges are hidden in the walls rather than flush with them (which would flicker).
const PANEL_SIZE := Vector3(1.25 + 0.04, OPENING_HEIGHT, 0.05)
## Open, the panel slides a little further than its own width, so that its edge ends inside
## the wall rather than flush with the side of the doorway (which would flicker).
const TRAVEL := PANEL_SIZE.x + 0.02
const MOTION_SECONDS := 0.9
## The door stays open at least this long, then closes when the player is this far from it.
const HOLD_SECONDS := 2.0
const CLEARANCE := 1.4

var locked := false
var player: Node3D

var _panel := StaticBody3D.new()
var _open := false
var _opened_at := 0.0
var _motion: Tween = null


func _ready() -> void:
	var mesh := BoxMesh.new()
	mesh.size = PANEL_SIZE
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.28, 0.3, 0.32)
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	_panel.add_child(instance)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = PANEL_SIZE
	shape.shape = box
	_panel.add_child(shape)
	_panel.position.y = PANEL_SIZE.y * 0.5
	_panel.set_meta("door", self)
	add_child(_panel)

	if locked:
		# A red lamp above the door on both faces. ponytail: not on any area's circuit yet.
		for face in [-1.0, 1.0]:
			var lamp_mesh := BoxMesh.new()
			lamp_mesh.size = Vector3(0.12, 0.06, 0.02)
			var lamp_material := StandardMaterial3D.new()
			lamp_material.albedo_color = Color(0.9, 0.1, 0.05)
			lamp_material.emission_enabled = true
			lamp_material.emission = Color(0.9, 0.1, 0.05)
			lamp_material.emission_energy_multiplier = 3.0
			lamp_mesh.material = lamp_material
			var lamp := MeshInstance3D.new()
			lamp.mesh = lamp_mesh
			lamp.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			lamp.position = Vector3(0.0, OPENING_HEIGHT + 0.1, face * 0.05)
			add_child(lamp)


func use() -> void:
	if locked or _open:
		return
	_open = true
	_opened_at = Time.get_ticks_msec() / 1000.0
	_slide(TRAVEL)


func _process(_delta: float) -> void:
	if not _open or player == null:
		return
	var held := Time.get_ticks_msec() / 1000.0 - _opened_at
	if held >= HOLD_SECONDS and player.global_position.distance_to(global_position) > CLEARANCE:
		_open = false
		_slide(0.0)


func _slide(offset: float) -> void:
	if _motion != null:
		_motion.kill()
	_motion = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_property(_panel, "position:x", offset, MOTION_SECONDS)
