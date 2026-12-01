class_name GoodsLift
extends Lift
## A goods lift (docs/area_design.md section 6.4): a large, plain steel car, slow, with a collapsible
## lattice gate on the car and another at each landing, worked by hand with E. The two gates at a
## landing move together, and only while the car stands there; the car will not move until they
## are shut, and on arriving it waits with them shut for someone to open them. Calls are answered
## in the order made. It runs straight from its plant room's supply, while a unit there is on line;
## the gates, being worked by hand, open without power.
##
## The origin is the middle of the shaft at ground level; local +Z points out through the gates.

const GOODS_SPEED := 0.5
const GATE_SECONDS := 2.5
const GOODS_CAR_HEIGHT := 2.9
const GOODS_HALF_WIDTH := 2.3
const GOODS_BACK := -2.3
const GOODS_FRONT := 2.35
## The plane of the shaft front, where the landing gates stand, and the lobby face of that wall.
const SHAFT_FRONT := 2.5
const SHAFT_FACE := 2.56
const BARS := 16
const GATE_STEEL := Color(0.3, 0.31, 0.32)

## How far open the gates at the car's stop are, 0 to 1, and whether they are being opened.
var _gate := 0.0
var _gate_open := false
var _car_gate := {}
## Level -> the landing gate there.
var _landing_gates := {}


func request(level: int) -> void:
	if not powered or _requests.has(level) or (level == _at_level() and _state != "MOVING"):
		return
	_requests.append(level)
	_show_lamps()


## The gates at a landing are pulled open or shut, from the landing or the car: only while the
## car stands there.
func operate_gate(level: int) -> void:
	if _state == "MOVING" or _at_level() == BETWEEN or level != _at_level():
		return
	_gate_open = not _gate_open


func _physics_process(delta: float) -> void:
	check_supply()
	var target := 1.0 if _gate_open else 0.0
	# A gate is not drawn shut across the player.
	if not (target < _gate and _someone_in_gate()):
		_gate = move_toward(_gate, target, delta / GATE_SECONDS)
	if powered:
		if _state == "MOVING":
			var height := _requests[0] * BuildingPlan.STOREY_HEIGHT
			car_y = move_toward(car_y, height, GOODS_SPEED * delta)
			if car_y == height:
				_requests.pop_front()
				_state = "IDLE"
		elif not _requests.is_empty() and _gate == 0.0 and not _gate_open:
			if _requests[0] == _at_level():
				_requests.pop_front()
			else:
				_state = "MOVING"
	_apply()


func _someone_in_gate() -> bool:
	if player == null:
		return false
	var local := to_local(player.global_position)
	return absf(local.x) < AreaLayout.GOODS_LIFT_OPENING.x * 0.5 + 0.2 and local.z > GOODS_FRONT - 0.4 \
		and local.z < SHAFT_FACE + 0.4 and absf(local.y - car_y) < 1.5


func _apply() -> void:
	_car.position.y = car_y
	var level := _at_level()
	_set_gate(_car_gate, _gate)
	for stop: int in _landing_gates:
		_set_gate(_landing_gates[stop], _gate if stop == level else 0.0)
	_show_lamps()


func _build_car() -> void:
	_car.sync_to_physics = true
	add_child(_car)
	var opening := AreaLayout.GOODS_LIFT_OPENING
	var depth := GOODS_FRONT - GOODS_BACK
	var middle := (GOODS_FRONT + GOODS_BACK) * 0.5
	var width := GOODS_HALF_WIDTH * 2.0
	var side_width := GOODS_HALF_WIDTH - opening.x * 0.5
	var height := GOODS_CAR_HEIGHT
	for part in [
		[Vector3(width, 0.1, depth), Vector3(0.0, -0.05, middle)],
		[Vector3(width, 0.05, depth), Vector3(0.0, height, middle)],
		[Vector3(width, height, 0.05), Vector3(0.0, height * 0.5, GOODS_BACK)],
		[Vector3(0.05, height, depth), Vector3(-GOODS_HALF_WIDTH, height * 0.5, middle)],
		[Vector3(0.05, height, depth), Vector3(GOODS_HALF_WIDTH, height * 0.5, middle)],
		[Vector3(side_width, height, 0.05), Vector3(-(GOODS_HALF_WIDTH - side_width * 0.5), height * 0.5, GOODS_FRONT)],
		[Vector3(side_width, height, 0.05), Vector3(GOODS_HALF_WIDTH - side_width * 0.5, height * 0.5, GOODS_FRONT)],
		[Vector3(width, height - opening.y, 0.05), Vector3(0.0, (height + opening.y) * 0.5, GOODS_FRONT)]]:
		_add_part(_car, part[0], part[1], STEEL.darkened(0.15))
	_car_gate = _make_gate(_car, Vector3(0.0, 0.0, GOODS_FRONT - 0.08), func() -> void: operate_gate(_at_level()))
	# A caged lamp in the roof.
	_car_panel_material.albedo_color = Color(0.95, 0.95, 0.9)
	_car_panel_material.emission_enabled = true
	_car_panel_material.emission = Color(1.0, 0.95, 0.85)
	_car_panel_material.emission_energy_multiplier = 1.5
	var lamp := MeshInstance3D.new()
	lamp.mesh = BoxMesh.new()
	lamp.mesh.size = Vector3(0.3, 0.06, 0.3)
	lamp.mesh.material = _car_panel_material
	lamp.position = Vector3(0.0, height - 0.06, middle)
	_car.add_child(lamp)
	_car_light.position = Vector3(0.0, height - 0.4, middle)
	_car_light.light_energy = 1.0
	_car_light.omni_range = 6.0
	_car_light.light_color = Color(1.0, 0.93, 0.8)
	_car.add_child(_car_light)
	# The push-button station on the side wall beside the gate: a button and numeral per stop.
	var count := stops.size()
	for i in count:
		var level := stops[count - 1 - i]
		var at := Vector3(GOODS_HALF_WIDTH - 0.03, 1.5 - i * 0.12, GOODS_FRONT - 0.4)
		_car_lamps[level] = _add_button(_car, at, Vector3.LEFT, func() -> void: request(level))
		var numeral := Sign.make(str(level), 0.06, Color(0.1, 0.1, 0.1))
		numeral.position = at + Vector3(-0.002, 0.0, -0.09)
		numeral.rotation.y = -PI / 2.0
		_car.add_child(numeral)


## At a stop: the landing gate in the opening, a call button beside it, and above it a row of
## numerals, one per stop, the car's level lit.
func _build_landing(level: int) -> void:
	var floor_y := level * BuildingPlan.STOREY_HEIGHT
	var opening := AreaLayout.GOODS_LIFT_OPENING
	_landing_gates[level] = _make_gate(self, Vector3(0.0, floor_y, SHAFT_FRONT), func() -> void: operate_gate(level))
	_call_lamps[level] = _add_button(self, Vector3(opening.x * 0.5 + 0.35, floor_y + 1.2, SHAFT_FACE - 0.02), Vector3.BACK, func() -> void: request(level))
	var materials := []
	for i in stops.size():
		var numeral := Sign.make(str(stops[i]), 0.1, LAMP_AMBER.darkened(0.75), Color(0.05, 0.05, 0.05))
		numeral.position = Vector3((i - (stops.size() - 1) * 0.5) * 0.12, floor_y + opening.y + 0.2, SHAFT_FACE)
		var material: StandardMaterial3D = numeral.mesh.material
		material.emission_enabled = true
		material.emission_texture = material.albedo_texture
		material.emission = Color.WHITE
		material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		materials.append(material)
		add_child(numeral)
	_numerals[level] = materials


## A collapsible lattice gate across the opening, folding to the left: its bars under a fixed
## track, and the body that blocks the way and is pressed with E.
func _make_gate(parent: Node3D, at: Vector3, press: Callable) -> Dictionary:
	var opening := AreaLayout.GOODS_LIFT_OPENING
	var body := StaticBody3D.new()
	body.position = at
	body.set_meta("press", press)
	parent.add_child(body)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	body.add_child(shape)
	var material := StandardMaterial3D.new()
	material.albedo_color = GATE_STEEL
	material.metallic = 0.5
	material.roughness = 0.5
	var bar := BoxMesh.new()
	bar.size = Vector3(0.025, opening.y - 0.05, 0.025)
	bar.material = material
	var bars: Array[MeshInstance3D] = []
	for i in BARS:
		var mesh := MeshInstance3D.new()
		mesh.mesh = bar
		mesh.position.y = (opening.y - 0.05) * 0.5
		body.add_child(mesh)
		bars.append(mesh)
	var track := MeshInstance3D.new()
	track.mesh = BoxMesh.new()
	track.mesh.size = Vector3(opening.x, 0.05, 0.06)
	track.mesh.material = material
	track.position.y = opening.y - 0.025
	body.add_child(track)
	var gate := {"bars": bars, "shape": shape}
	_set_gate(gate, 0.0)
	return gate


## Draws the gate `open` of the way to its folded stack on the left.
func _set_gate(gate: Dictionary, open: float) -> void:
	var opening := AreaLayout.GOODS_LIFT_OPENING
	var half := opening.x * 0.5
	var pitch := lerpf(opening.x / (BARS - 1), 0.03, open)
	for i in BARS:
		gate["bars"][i].position.x = -half + i * pitch
	var width := pitch * (BARS - 1) + 0.05
	var shape: CollisionShape3D = gate["shape"]
	shape.shape.size = Vector3(width, opening.y, 0.08)
	shape.position = Vector3(-half + width * 0.5 - 0.025, opening.y * 0.5, 0.0)
