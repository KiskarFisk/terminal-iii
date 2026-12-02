class_name Player
extends CharacterBody3D
## First-person controller: walk (W A S D), run (Shift), crouch (Ctrl or C),
## mouse look. Escape releases the pointer; a click captures it again.
## F switches the hand lamp on and off. Tab raises and lowers the notepad (Notepad).
## E at a breaker box switches the area's power. E at a powered terminal locks the
## view to its screen and sends the keyboard to its console; Escape returns to walking.

const WALK_SPEED := 1.6
const RUN_SPEED := 3.4
const CROUCH_SPEED := 0.9
const ACCELERATION := 10.0
const STANDING_HEIGHT := 1.8
const CROUCHING_HEIGHT := 1.1
const EYE_BELOW_TOP := 0.15
const CROUCH_RATE := 6.0
const MOUSE_SENSITIVITY := 0.0025
## View bob: one vertical dip per step, one lateral sway per two steps.
const STEP_LENGTH := 1.1
const BOB_VERTICAL := 0.11
const BOB_LATERAL := 0.056
const BOB_SETTLE_RATE := 8.0
const INTERACTION_REACH := 2.0
const VIEW_TRANSITION_SECONDS := 0.45
## Footsteps by surface (data/sounds/footsteps), and their loudness walking; running is louder,
## crouching quieter.
const FOOTSTEP_SURFACES := ["concrete", "stone", "metal"]
const FOOTSTEP_VOLUME_DB := -14.0

## No-clip (development): no collision or gravity; flies along the view direction.
## Space rises, Ctrl or C descends, Shift is faster.
const NOCLIP_SPEED := 4.0
const NOCLIP_FAST_SPEED := 12.0

var camera := Camera3D.new()
## The hand lamp the player carries: an incandescent torch, switched on and off with F.
var hand_lamp := SpotLight3D.new()
## The terminal in use, or null while walking.
var terminal: Terminal = null
## While anything holds the keyboard (the development console, the notepad, a ledger), the player
## ignores the keyboard and mouse. Set by the development console; the others use hold().
var input_blocked: bool:
	get:
		return not _holders.is_empty()
	set(value):
		hold("console", value)
var _holders := {}


## Takes or gives back the keyboard and mouse on behalf of one holder.
func hold(holder: String, on: bool) -> void:
	if on:
		_holders[holder] = true
	else:
		_holders.erase(holder)


## Whether anything but the given holders has the keyboard.
func held_except(holders: Array) -> bool:
	return _holders.keys().any(func(h: String) -> bool: return not holders.has(h))
var noclip := false:
	set(value):
		noclip = value
		_collision.disabled = value
		velocity = Vector3.ZERO
var _capsule := CapsuleShape3D.new()
var _collision := CollisionShape3D.new()
var _height := STANDING_HEIGHT
var _step_phase := 0.0
var _bob_offset := Vector2.ZERO
var _transition: Tween = null
## The pickup the player looks at within reach, brightened (see Pickup).
var _highlighted: Pickup = null
## Returns the surface underfoot ("concrete", "stone" or "metal") for a position and the body stood
## on; set by main. Concrete when unset.
var surface_at: Callable
var _footsteps := {}
var _footstep_player := AudioStreamPlayer.new()


func _ready() -> void:
	_capsule.radius = 0.3
	# Long enough to stay on a flight of stairs going down rather than bounce off each step.
	floor_snap_length = 0.4
	_collision.shape = _capsule
	add_child(_collision)
	camera.fov = 75.0
	camera.near = 0.05
	add_child(camera)
	# Held low and to the right, so its shadows fall visibly behind what it lights.
	hand_lamp.position = Vector3(0.18, -0.2, -0.1)
	hand_lamp.light_color = Color(1.0, 0.9, 0.75)
	hand_lamp.light_energy = 2.5
	hand_lamp.spot_range = 18.0
	hand_lamp.spot_angle = 30.0
	# Concentrated in the middle, fading towards the edge rather than a hard disc.
	hand_lamp.spot_angle_attenuation = 1.8
	hand_lamp.spot_attenuation = 1.2
	hand_lamp.shadow_enabled = true
	hand_lamp.visible = false
	camera.add_child(hand_lamp)
	_apply_height()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	for surface: String in FOOTSTEP_SURFACES:
		_footsteps[surface] = [load("res://data/sounds/footsteps/%s_1.ogg" % surface), load("res://data/sounds/footsteps/%s_2.ogg" % surface)]
	add_child(_footstep_player)


func _unhandled_input(event: InputEvent) -> void:
	if input_blocked:
		return
	if terminal != null:
		if event is InputEventKey and event.pressed:
			if event.physical_keycode == KEY_ESCAPE:
				leave_terminal()
			elif not _is_transitioning():
				terminal.console.handle_key(event)
		get_viewport().set_input_as_handled()
		return
	if _is_transitioning():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * MOUSE_SENSITIVITY, -1.5, 1.5)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif event.physical_keycode == KEY_E:
			_interact()
		elif event.physical_keycode == KEY_F:
			hand_lamp.visible = not hand_lamp.visible
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Uses whatever the player faces within reach: a terminal (when powered), a breaker box or a door.
func _interact() -> void:
	var origin := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(origin, origin - camera.global_basis.z * INTERACTION_REACH, 0xFFFFFFFF, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var collider: Object = hit["collider"]
	if collider.has_meta("terminal"):
		var target: Terminal = collider.get_meta("terminal")
		if target.powered:
			enter_terminal(target)
	elif collider.has_meta("breaker_box"):
		collider.get_meta("breaker_box").operate_breaker()
	elif collider.has_meta("pickup"):
		collider.get_meta("pickup").use()
	elif collider.has_meta("storage_pool"):
		var pooled: Terminal = collider.get_meta("storage_pool").take(collider.get_meta("storage_numbers")[hit["shape"]])
		if pooled.powered:
			enter_terminal(pooled)
	elif collider.has_meta("frame"):
		collider.get_meta("frame").use_at(hit["position"], collider.get_meta("row"))
	elif collider.has_meta("press"):
		collider.get_meta("press").call()
	elif collider.has_meta("door"):
		collider.get_meta("door").use()


func enter_terminal(target: Terminal) -> void:
	terminal = target
	camera.top_level = true
	_tween_camera(target.view_transform())


## Wakes the player at the given place and facing (after a death): away from any terminal, standing.
func respawn(at: Vector3, yaw: float) -> void:
	if _transition != null:
		_transition.kill()
	terminal = null
	camera.top_level = false
	velocity = Vector3.ZERO
	_height = STANDING_HEIGHT
	global_position = at
	rotation.y = yaw
	camera.transform = Transform3D(Basis(), _eye_position())


func leave_terminal() -> void:
	var eye := global_transform * Transform3D(Basis(Vector3.RIGHT, camera.rotation.x), _eye_position())
	terminal = null
	_tween_camera(eye)
	_transition.finished.connect(func() -> void:
		var pitch := camera.rotation.x
		camera.top_level = false
		camera.transform = Transform3D(Basis(Vector3.RIGHT, pitch), _eye_position()))


func _tween_camera(destination: Transform3D) -> void:
	if _transition != null:
		_transition.kill()
	_transition = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_transition.tween_property(camera, "global_transform", destination, VIEW_TRANSITION_SECONDS)


func _is_transitioning() -> bool:
	return _transition != null and _transition.is_running()


func _physics_process(delta: float) -> void:
	var free := terminal == null and not _is_transitioning() and not input_blocked
	if noclip:
		_fly(delta, free)
		return
	if not is_on_floor():
		velocity += get_gravity() * delta

	var crouching := free and (Input.is_physical_key_pressed(KEY_CTRL) or Input.is_physical_key_pressed(KEY_C))
	# ponytail: no headroom check when standing up; ceilings are never below standing height yet.
	_height = move_toward(_height, CROUCHING_HEIGHT if crouching else STANDING_HEIGHT, CROUCH_RATE * delta)

	var input := Vector2.ZERO
	if free:
		input = Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var speed := CROUCH_SPEED if crouching else (RUN_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else WALK_SPEED)
	var target := (transform.basis * Vector3(input.x, 0.0, input.y)).normalized() * speed
	var horizontal := Vector2(velocity.x, velocity.z).move_toward(Vector2(target.x, target.z), ACCELERATION * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.y
	move_and_slide()
	_update_view_bob(delta)
	_update_highlight()
	_apply_height()


func _fly(delta: float, free: bool) -> void:
	var direction := Vector3.ZERO
	if free:
		var key := func(code: Key) -> float: return float(Input.is_physical_key_pressed(code))
		direction = camera.global_basis * Vector3(key.call(KEY_D) - key.call(KEY_A), 0.0, key.call(KEY_S) - key.call(KEY_W))
		direction.y += key.call(KEY_SPACE) - maxf(key.call(KEY_CTRL), key.call(KEY_C))
	var speed := NOCLIP_FAST_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else NOCLIP_SPEED
	global_position += direction.normalized() * speed * delta
	_bob_offset = Vector2.ZERO
	_apply_height()


## Bob amplitude scales with speed relative to walking; it settles to rest when the player stops.
func _update_view_bob(delta: float) -> void:
	var ground_speed := Vector2(velocity.x, velocity.z).length() if is_on_floor() else 0.0
	var before := _step_phase
	_step_phase = fmod(_step_phase + ground_speed * delta * PI / STEP_LENGTH, TAU)
	# A footfall at the bottom of each dip of the bob (phase PI/2 and 3PI/2).
	var footfall := func(phase: float) -> int: return int(floor((phase + PI / 2.0) / PI)) % 2
	if ground_speed > 0.2 and footfall.call(before) != footfall.call(_step_phase):
		_play_footstep(ground_speed)
	var amplitude := minf(ground_speed / WALK_SPEED, 1.6)
	var target := Vector2(sin(_step_phase) * BOB_LATERAL, -absf(sin(_step_phase)) * BOB_VERTICAL) * amplitude
	_bob_offset = _bob_offset.lerp(target, minf(BOB_SETTLE_RATE * delta, 1.0))


func _eye_position() -> Vector3:
	return Vector3(_bob_offset.x, _height - EYE_BELOW_TOP + _bob_offset.y, 0.0)


func _apply_height() -> void:
	_capsule.height = _height
	_collision.position.y = _height * 0.5
	if not camera.top_level:
		camera.position = _eye_position()


## Brightens the pickup in reach that E would take, and only that one.
func _update_highlight() -> void:
	var origin := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(origin, origin - camera.global_basis.z * INTERACTION_REACH, 0xFFFFFFFF, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target: Pickup = hit["collider"].get_meta("pickup") if not hit.is_empty() and hit["collider"].has_meta("pickup") else null
	if target == _highlighted:
		return
	if is_instance_valid(_highlighted):
		_highlighted.set_highlight(false)
	_highlighted = target
	if target != null:
		target.set_highlight(true)


## One footstep on the surface underfoot, a little different each time, louder the faster.
func _play_footstep(ground_speed: float) -> void:
	var surface: String = surface_at.call(global_position, get_last_slide_collision().get_collider() if get_slide_collision_count() > 0 else null) if surface_at.is_valid() else "concrete"
	var choices: Array = _footsteps.get(surface, _footsteps["concrete"])
	_footstep_player.stream = choices[randi() % choices.size()]
	_footstep_player.pitch_scale = randf_range(0.92, 1.08)
	_footstep_player.volume_db = FOOTSTEP_VOLUME_DB + 6.0 * log(ground_speed / WALK_SPEED) / log(2.0)
	_footstep_player.play()
