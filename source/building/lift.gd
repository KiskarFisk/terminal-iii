class_name Lift
extends Node3D
## A passenger lift (docs/area_design.md section 6.4): a plain steel car that rides its shaft with
## the player standing in it, at the speed of an old lift, with car doors and landing doors that
## open together at each stop. A call button and a row of lit level numerals stand at each landing;
## the car has a button for each stop. Calls are answered in the order made.
## ponytail: no collective control (stopping for calls on the way); add it once journeys are long.
##
## The origin is the middle of the shaft at ground level; local +Z points out through the doors.
## Without power the lift stops where it is and its doors stay as they are: shaft doors cannot be
## opened by hand.

const SPEED := 1.25
const DOOR_SECONDS := 2.0
const DWELL_SECONDS := 5.0
const CAR_HEIGHT := 2.4
## Half the inside width of the car and the depth of its walls from the shaft middle.
const CAR_HALF_WIDTH := 1.05
const CAR_BACK := -1.1
const CAR_FRONT := 1.15
const DOOR_HEIGHT := 2.1
const CAR_DOOR_WIDTH := 0.52
const LANDING_DOOR_WIDTH := 0.56
const LANDING_FACE := 1.33
const STEEL := Color(0.55, 0.56, 0.57)
const LAMP_AMBER := Color(1.0, 0.65, 0.2)

var stops: Array[int] = []
var player: Node3D
var powered := true
## Height of the car floor, metres above ground.
var car_y := 0.0

var _requests: Array[int] = []
var _state := "IDLE"
var _door := 0.0
var _timer := 0.0
var _car := AnimatableBody3D.new()
var _car_doors: Array[CollisionShape3D] = []
var _car_door_meshes: Array[MeshInstance3D] = []
## Level -> [left, right] landing door bodies.
var _landing_doors := {}
## Landing level -> the numeral materials of its indicator, one per stop in order; level -> button
## lamp materials.
var _numerals := {}
var _call_lamps := {}
var _car_lamps := {}
var _car_light := OmniLight3D.new()
var _car_panel_material := StandardMaterial3D.new()


func _init(served: Array[int]) -> void:
	stops = served
	car_y = stops[0] * BuildingPlan.STOREY_HEIGHT


func _ready() -> void:
	_build_car()
	for level in stops:
		_build_landing(level)
	_apply()


func request(level: int) -> void:
	if not powered or _requests.has(level):
		return
	if _at_level() == level and _state != "MOVING":
		if _state == "CLOSING" or _state == "IDLE":
			_state = "OPENING"
		_timer = DWELL_SECONDS
		return
	_requests.append(level)
	_show_lamps()


## Whether the level the car stands at (or is nearest, between stops) has power; set by the
## building. Unset, the lift is always powered.
var supply := Callable()


## Follows the supply of the level the car is at: called each step, and when power changes.
func check_supply() -> void:
	var on: bool = supply.call(roundi(car_y / BuildingPlan.STOREY_HEIGHT)) if supply.is_valid() else true
	if on != powered:
		set_powered(on)


func set_powered(on: bool) -> void:
	powered = on
	_car_light.visible = on
	_car_panel_material.emission_energy_multiplier = 1.5 if on else 0.0
	_show_lamps()


## Returned by _at_level() between stops: not a level, the plant level being below ground.
const BETWEEN := -999


## The stop the car stands level with, or BETWEEN.
func _at_level() -> int:
	for level in stops:
		if absf(car_y - level * BuildingPlan.STOREY_HEIGHT) < 0.001:
			return level
	return BETWEEN


func _physics_process(delta: float) -> void:
	check_supply()
	if not powered:
		return
	match _state:
		"IDLE":
			if not _requests.is_empty():
				_state = "MOVING" if _requests[0] != _at_level() else "OPENING"
				if _state == "OPENING":
					_requests.pop_front()
		"MOVING":
			var target := _requests[0] * BuildingPlan.STOREY_HEIGHT
			car_y = move_toward(car_y, target, SPEED * delta)
			if car_y == target:
				_requests.pop_front()
				_state = "OPENING"
		"OPENING":
			_door = minf(_door + delta / DOOR_SECONDS, 1.0)
			if _door == 1.0:
				_state = "OPEN"
				_timer = DWELL_SECONDS
		"OPEN":
			_timer -= delta
			if _timer <= 0.0 and not _someone_in_doorway():
				_state = "CLOSING"
		"CLOSING":
			if _someone_in_doorway():
				_state = "OPENING"
			_door = maxf(_door - delta / DOOR_SECONDS, 0.0)
			if _door == 0.0:
				_state = "IDLE"
	_apply()


## The doors reopen rather than close on the player.
func _someone_in_doorway() -> bool:
	if player == null:
		return false
	var local := to_local(player.global_position)
	return absf(local.x) < 0.7 and local.z > CAR_FRONT - 0.5 and local.z < LANDING_FACE + 0.5 and absf(local.y - car_y) < 1.0


func _apply() -> void:
	_car.position.y = car_y
	var level := _at_level()
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var x := side * (CAR_DOOR_WIDTH * 0.5 + _door * CAR_DOOR_WIDTH)
		_car_doors[i].position.x = x
		_car_door_meshes[i].position.x = x
	for stop: int in _landing_doors:
		var opening := _door if stop == level else 0.0
		for i in 2:
			var side := -1.0 if i == 0 else 1.0
			_landing_doors[stop][i].position.x = side * (LANDING_DOOR_WIDTH * 0.5 + opening * LANDING_DOOR_WIDTH)
	_show_lamps()


func _show_lamps() -> void:
	var nearest := roundi(car_y / BuildingPlan.STOREY_HEIGHT)
	for landing: int in _numerals:
		for i in stops.size():
			var material: StandardMaterial3D = _numerals[landing][i]
			material.emission_energy_multiplier = 12.0 if powered and stops[i] == nearest else 0.0
	for lamps in [_call_lamps, _car_lamps]:
		for level: int in lamps:
			lamps[level].emission_energy_multiplier = 3.0 if powered and _requests.has(level) else 0.0


func _build_car() -> void:
	_car.sync_to_physics = true
	add_child(_car)
	var depth := CAR_FRONT - CAR_BACK
	var middle := (CAR_FRONT + CAR_BACK) * 0.5
	var width := CAR_HALF_WIDTH * 2.0
	var side_width := CAR_HALF_WIDTH - CAR_DOOR_WIDTH
	for part in [
		[Vector3(width, 0.1, depth), Vector3(0.0, -0.05, middle)],
		[Vector3(width, 0.05, depth), Vector3(0.0, CAR_HEIGHT, middle)],
		[Vector3(width, CAR_HEIGHT, 0.05), Vector3(0.0, CAR_HEIGHT * 0.5, CAR_BACK)],
		[Vector3(0.05, CAR_HEIGHT, depth), Vector3(-CAR_HALF_WIDTH, CAR_HEIGHT * 0.5, middle)],
		[Vector3(0.05, CAR_HEIGHT, depth), Vector3(CAR_HALF_WIDTH, CAR_HEIGHT * 0.5, middle)],
		[Vector3(side_width, CAR_HEIGHT, 0.05), Vector3(-(CAR_HALF_WIDTH - side_width * 0.5), CAR_HEIGHT * 0.5, CAR_FRONT)],
		[Vector3(side_width, CAR_HEIGHT, 0.05), Vector3(CAR_HALF_WIDTH - side_width * 0.5, CAR_HEIGHT * 0.5, CAR_FRONT)],
		[Vector3(width, CAR_HEIGHT - DOOR_HEIGHT, 0.05), Vector3(0.0, (CAR_HEIGHT + DOOR_HEIGHT) * 0.5, CAR_FRONT)]]:
		_add_part(_car, part[0], part[1], STEEL)
	for i in 2:
		var shape := _add_part(_car, Vector3(CAR_DOOR_WIDTH, DOOR_HEIGHT, 0.03), Vector3(0.0, DOOR_HEIGHT * 0.5, CAR_FRONT - 0.05), STEEL.lightened(0.1))
		_car_doors.append(shape[0])
		_car_door_meshes.append(shape[1])
	# A ceiling panel and its light.
	_car_panel_material.albedo_color = Color(0.95, 0.95, 0.9)
	_car_panel_material.emission_enabled = true
	_car_panel_material.emission = Color(1.0, 0.97, 0.9)
	_car_panel_material.emission_energy_multiplier = 1.5
	var panel := MeshInstance3D.new()
	panel.mesh = BoxMesh.new()
	panel.mesh.size = Vector3(1.2, 0.02, 0.8)
	panel.mesh.material = _car_panel_material
	panel.position = Vector3(0.0, CAR_HEIGHT - 0.035, middle)
	_car.add_child(panel)
	_car_light.position = Vector3(0.0, CAR_HEIGHT - 0.3, middle)
	_car_light.light_energy = 0.8
	_car_light.omni_range = 4.0
	_car_light.light_color = Color(1.0, 0.95, 0.85)
	_car.add_child(_car_light)
	# The car's button panel, on the side wall beside the doors: a button and numeral per stop.
	var count := stops.size()
	for i in count:
		var level := stops[count - 1 - i]
		var at := Vector3(CAR_HALF_WIDTH - 0.03, 1.5 - i * 0.12, CAR_FRONT - 0.35)
		_car_lamps[level] = _add_button(_car, at, Vector3.LEFT, func() -> void: request(level))
		var numeral := Sign.make(str(level), 0.06, Color(0.1, 0.1, 0.1))
		numeral.position = at + Vector3(-0.002, 0.0, -0.09)
		numeral.rotation.y = -PI / 2.0
		_car.add_child(numeral)


## At a stop: the landing doors in the opening, a call button beside it, and above it a row of
## numerals, one per stop, the car's level lit.
func _build_landing(level: int) -> void:
	var floor_y := level * BuildingPlan.STOREY_HEIGHT
	var doors := []
	for i in 2:
		var body := StaticBody3D.new()
		body.position = Vector3(0.0, floor_y, LANDING_FACE)
		add_child(body)
		_add_part(body, Vector3(LANDING_DOOR_WIDTH, AreaLayout.LIFT_OPENING.y, 0.04), Vector3(0.0, AreaLayout.LIFT_OPENING.y * 0.5, 0.0), STEEL)
		doors.append(body)
	_landing_doors[level] = doors
	_call_lamps[level] = _add_button(self, Vector3(1.19, floor_y + 1.1, 1.31), Vector3.BACK, func() -> void: request(level))
	var materials := []
	for i in stops.size():
		var numeral := Sign.make(str(stops[i]), 0.1, LAMP_AMBER.darkened(0.75), Color(0.05, 0.05, 0.05))
		numeral.position = Vector3((i - (stops.size() - 1) * 0.5) * 0.12, floor_y + AreaLayout.LIFT_OPENING.y + 0.2, 1.31)
		var material: StandardMaterial3D = numeral.mesh.material
		material.emission_enabled = true
		material.emission_texture = material.albedo_texture
		material.emission = Color.WHITE
		material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		materials.append(material)
		add_child(numeral)
	_numerals[level] = materials


## A push button on a small plate facing `outward`, pressed with E; returns its lamp material.
func _add_button(parent: Node3D, at: Vector3, outward: Vector3, press: Callable) -> StandardMaterial3D:
	var mount := Node3D.new()
	mount.position = at
	mount.basis = Basis.looking_at(-outward)
	parent.add_child(mount)
	_add_part(mount, Vector3(0.08, 0.1, 0.01), Vector3.ZERO, Color(0.3, 0.3, 0.3))
	var button := MeshInstance3D.new()
	button.mesh = CylinderMesh.new()
	button.mesh.top_radius = 0.02
	button.mesh.bottom_radius = 0.02
	button.mesh.height = 0.015
	button.rotation.x = PI / 2.0
	button.position.z = 0.01
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(0.9, 0.85, 0.75)
	lamp.emission_enabled = true
	lamp.emission = LAMP_AMBER
	lamp.emission_energy_multiplier = 0.0
	button.mesh.material = lamp
	mount.add_child(button)
	var body := StaticBody3D.new()
	body.set_meta("press", press)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.1, 0.12, 0.05)
	body.add_child(shape)
	mount.add_child(body)
	return lamp


## A box with collision on a body: returns [shape, mesh].
func _add_part(body: Node3D, size: Vector3, centre: Vector3, colour: Color) -> Array:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.metallic = 0.4
	material.roughness = 0.5
	mesh.mesh.material = material
	mesh.position = centre
	body.add_child(mesh)
	if not body is CollisionObject3D:
		return [null, mesh]
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	shape.position = centre
	body.add_child(shape)
	return [shape, mesh]


## The car's height, for the saved session. It resumes at the nearest stop, its doors shut, so it is
## never left between floors.
func to_save() -> float:
	return car_y


func from_save(height: float) -> void:
	var nearest := stops[0]
	for level in stops:
		if absf(level * BuildingPlan.STOREY_HEIGHT - height) < absf(nearest * BuildingPlan.STOREY_HEIGHT - height):
			nearest = level
	car_y = nearest * BuildingPlan.STOREY_HEIGHT
	_apply()
