class_name Pickup
extends StaticBody3D
## Something lying in the building that the player can take with E: for now a disk pack (design
## specification section 2.2.3), a removable pack of platters under a cover. It brightens while the
## player looks at it within reach, so the player knows what E will take.

## Returns whether the item was taken (the inventory may be full).
var take: Callable
var _material := StandardMaterial3D.new()


func _ready() -> void:
	set_meta("pickup", self)
	_material.albedo_color = Color(0.32, 0.34, 0.38)
	_material.metallic = 0.5
	_material.roughness = 0.4
	_material.emission_enabled = true
	_material.emission = Color(0.9, 0.85, 0.6)
	_material.emission_energy_multiplier = 0.0
	var cover := CylinderMesh.new()
	cover.top_radius = 0.17
	cover.bottom_radius = 0.18
	cover.height = 0.14
	cover.material = _material
	var mesh := MeshInstance3D.new()
	mesh.mesh = cover
	mesh.position.y = 0.07
	add_child(mesh)
	var handle := CylinderMesh.new()
	handle.top_radius = 0.04
	handle.bottom_radius = 0.04
	handle.height = 0.03
	handle.material = _material
	var knob := MeshInstance3D.new()
	knob.mesh = handle
	knob.position.y = 0.155
	add_child(knob)
	var shape := CollisionShape3D.new()
	shape.shape = CylinderShape3D.new()
	shape.shape.radius = 0.18
	shape.shape.height = 0.17
	shape.position.y = 0.085
	add_child(shape)


func set_highlight(on: bool) -> void:
	_material.emission_energy_multiplier = 0.35 if on else 0.0


## Taken with E: gone from the world if the inventory had room.
func use() -> void:
	if take.call():
		queue_free()
