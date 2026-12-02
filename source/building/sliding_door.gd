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
## How far a door's unseen shadow caster reaches past it in width and height (into the walls, floor
## and lintel), and how much thinner it is: it lies inside the panel, so it never shadows the panel's
## own faces (thicker, it enclosed them and turned the door black in the hand lamp).
const SHADOW_MARGIN := Vector3(0.3, 0.3, -0.03)
## How much thicker than the panel the frame of its shadow caster is, round its edges.
const FRAME_DEPTH := 0.15
## Distance from the door to the wall face on either side: each area keeps its own wall, a cell thick.
const WALL_FACE := 1.25

var locked := false
## The serial of the lock on this door, on a plate above it (0 for a door never locked).
var serial := 0
## The rooms the door opens into: [seen from the -Z side, i.e. the room on the +Z side; seen from
## the +Z side]. Each is named on a sign beside the doorway, on the left as one faces it.
var room_names := []
var player: Node3D
## Distance from the door to the wall faces, for its signs and lamps: a door within an area stands
## in a wall one cell thick.
var wall_face := WALL_FACE
## For one door of an interlocked pair (the media handling anteroom): returns the other door, or
## null while it is not built. Neither opens while the other is open, and a lamp above each shows
## red while it is held shut.
var interlock := Callable()
var _held := false
## Lockdown (design specification section 2.4): "" none, "WARNING" (klaxon, amber lamp flashing),
## "SEALED" (shut and locked, red lamp). The klaxon's sound is given by the building.
var lockdown := ""
var klaxon_stream: AudioStream
var _klaxon: AudioStreamPlayer3D
var _flash := 0.0

var _panel := StaticBody3D.new()
var _open := false
var _opened_at := 0.0
var _motion: Tween = null
var _lamp_material := StandardMaterial3D.new()


func _ready() -> void:
	var mesh := BoxMesh.new()
	mesh.size = PANEL_SIZE
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.28, 0.3, 0.32)
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	_panel.add_child(instance)
	# Unseen, a larger and thicker block casting the panel's shadow, running into the walls, floor and
	# lintel: the panel's own edges are too thin to stop light slipping round them.
	_panel.add_child(shadow_caster(PANEL_SIZE))
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = PANEL_SIZE
	shape.shape = box
	_panel.add_child(shape)
	_panel.position.y = PANEL_SIZE.y * 0.5
	_panel.set_meta("door", self)
	add_child(_panel)

	for i in room_names.size():
		var face := -1.0 if i == 0 else 1.0
		var sign := Sign.make(str(room_names[i]), 0.055, Color(0.08, 0.08, 0.08), Color(0.86, 0.85, 0.8))
		# Left of the doorway as one faces it from this side (the breaker box is on the right).
		sign.position = Vector3(-face * 1.05, 1.6, face * (wall_face + 0.035))
		sign.rotation.y = 0.0 if face > 0.0 else PI
		add_child(sign)
	# Above the doorway on the wall face either side: a lamp, red while locked (or held shut by its
	# interlock or a lockdown), green once released, amber before a lockdown, and dark on a door
	# never locked; for a lock, a plate with its serial.
	# ponytail: the lamp is on no area's circuit yet.
	for face in [-1.0, 1.0]:
		var lamp_mesh := BoxMesh.new()
		lamp_mesh.size = Vector3(0.12, 0.06, 0.02)
		lamp_mesh.material = _lamp_material
		var lamp := MeshInstance3D.new()
		lamp.mesh = lamp_mesh
		lamp.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		lamp.position = Vector3(0.3, OPENING_HEIGHT + 0.12, face * (wall_face + 0.035))
		add_child(lamp)
		if serial == 0:
			continue
		var plate := Sign.make("SERIAL %05d" % serial, 0.06, Color(0.92, 0.9, 0.85), Color(0.12, 0.12, 0.12))
		plate.position = Vector3(-0.12, OPENING_HEIGHT + 0.12, face * (wall_face + 0.035))
		plate.rotation.y = 0.0 if face > 0.0 else PI
		add_child(plate)
	_show_lamp()


## The lock's file was run at the base terminal: the door opens from now on.
func unlock() -> void:
	locked = false
	_show_lamp()


func _show_lamp() -> void:
	var colour := Color(0.1, 0.9, 0.2)
	if lockdown == "WARNING":
		colour = Color(0.95, 0.6, 0.05)
	elif locked or _held or lockdown == "SEALED":
		colour = Color(0.9, 0.1, 0.05)
	var lit := lockdown != "" or locked or _held or serial > 0 or interlock.is_valid()
	_lamp_material.albedo_color = colour if lit else Color(0.15, 0.14, 0.13)
	_lamp_material.emission_enabled = lit
	_lamp_material.emission = colour
	_lamp_material.emission_energy_multiplier = 0.0 if lockdown == "WARNING" and fmod(_flash, 0.8) >= 0.4 else 3.0


## A lockdown's state at this door ("", "WARNING", "SEALED"): the klaxon sounds through the warning.
func set_lockdown(state: String) -> void:
	if state == lockdown:
		return
	lockdown = state
	if state == "WARNING" and klaxon_stream != null:
		if _klaxon == null:
			_klaxon = AudioStreamPlayer3D.new()
			_klaxon.stream = klaxon_stream
			_klaxon.unit_size = 5.0
			_klaxon.position.y = OPENING_HEIGHT + 0.3
			add_child(_klaxon)
		_klaxon.play()
	elif _klaxon != null:
		_klaxon.stop()
	_show_lamp()


func use() -> void:
	if locked or _open or _held or lockdown == "SEALED":
		return
	_open = true
	_opened_at = Time.get_ticks_msec() / 1000.0
	_slide(TRAVEL)


## Open, or not yet slid fully shut.
func is_open() -> bool:
	return _open or _panel.position.x > 0.01


func _process(delta: float) -> void:
	if lockdown == "WARNING":
		_flash += delta
		_show_lamp()
	if interlock.is_valid():
		var other: Variant = interlock.call()
		var held: bool = is_instance_valid(other) and other.is_open()
		if held != _held:
			_held = held
			_show_lamp()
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


## Seen by the lights only, the shadow of a panel of the given size: a slab inside the panel, reaching
## SHADOW_MARGIN past its edges, and round those edges a frame thicker than the panel, hidden in the
## walls, floor and lintel, so light cannot slip round the edges. Nothing of it encloses the panel's
## faces, which would shadow the panel itself.
static func shadow_caster(size: Vector3) -> Node3D:
	var caster := Node3D.new()
	var reach := Vector2(SHADOW_MARGIN.x, SHADOW_MARGIN.y)
	caster.add_child(_caster_box(Vector3(size.x + reach.x, size.y + reach.y, size.z + SHADOW_MARGIN.z), Vector3.ZERO))
	var thick := size.z + FRAME_DEPTH
	var across := reach * 0.5
	for side in [-1.0, 1.0]:
		caster.add_child(_caster_box(Vector3(across.x, size.y + reach.y, thick), Vector3(side * (size.x * 0.5 + across.x * 0.5), 0.0, 0.0)))
		caster.add_child(_caster_box(Vector3(size.x + reach.x, across.y, thick), Vector3(0.0, side * (size.y * 0.5 + across.y * 0.5), 0.0)))
	return caster


static func _caster_box(size: Vector3, at: Vector3) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var box := MeshInstance3D.new()
	box.mesh = mesh
	box.position = at
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	return box
