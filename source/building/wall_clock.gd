class_name WallClock
extends Node3D
## An electric wall clock with hour, minute and second hands. Its face is local +Z.
## It runs only while its area is powered, and keeps its own time: the seed sets the
## time shown at the start.

const FACE_RADIUS := 0.18

var area: Area
## Clock time in seconds past twelve.
var seconds := 0.0

var _hour_hand := Node3D.new()
var _minute_hand := Node3D.new()
var _second_hand := Node3D.new()


func _ready() -> void:
	var face := CylinderMesh.new()
	face.top_radius = FACE_RADIUS
	face.bottom_radius = FACE_RADIUS
	face.height = 0.03
	var face_material := StandardMaterial3D.new()
	face_material.albedo_color = Color(0.85, 0.84, 0.8)
	face.material = face_material
	var face_instance := MeshInstance3D.new()
	face_instance.mesh = face
	face_instance.rotation.x = PI / 2.0
	add_child(face_instance)

	for entry in [[_hour_hand, 0.09, 0.02, Color(0.08, 0.08, 0.08)],
			[_minute_hand, 0.14, 0.014, Color(0.08, 0.08, 0.08)],
			[_second_hand, 0.15, 0.006, Color(0.7, 0.1, 0.08)]]:
		var hand: Node3D = entry[0]
		var box := BoxMesh.new()
		box.size = Vector3(entry[2], entry[1], 0.004)
		var material := StandardMaterial3D.new()
		material.albedo_color = entry[3]
		box.material = material
		var instance := MeshInstance3D.new()
		instance.mesh = box
		instance.position.y = entry[1] * 0.5
		# A moving hand that cast a shadow, or stood in the global illumination, would make every
		# light near the clock redraw its shadow and the GI rebuild, every time the hand stepped.
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		hand.add_child(instance)
		hand.position.z = 0.017 + 0.003 * _hands_index(hand)
		add_child(hand)
	_show_time()


func _hands_index(hand: Node3D) -> int:
	return [_hour_hand, _minute_hand, _second_hand].find(hand)


func _process(delta: float) -> void:
	if area != null and not area.powered:
		return
	var previous := int(seconds)
	seconds = fmod(seconds + delta, 43200.0)
	if int(seconds) != previous:
		_show_time()


## The second hand steps once a second, as on an electric clock; the others move smoothly.
func _show_time() -> void:
	var whole := floorf(seconds)
	# Clockwise as seen from the front (+Z) is a negative rotation about Z.
	_second_hand.rotation.z = -TAU * fmod(whole, 60.0) / 60.0
	_minute_hand.rotation.z = -TAU * fmod(whole, 3600.0) / 3600.0
	_hour_hand.rotation.z = -TAU * whole / 43200.0
