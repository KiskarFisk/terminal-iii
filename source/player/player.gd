class_name Player
extends CharacterBody3D
## First-person controller: walk (W A S D), run (Shift), crouch (Ctrl or C),
## mouse look. Escape releases the pointer; a click captures it again.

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

var camera := Camera3D.new()
var _capsule := CapsuleShape3D.new()
var _collision := CollisionShape3D.new()
var _height := STANDING_HEIGHT
var _step_phase := 0.0
var _bob_offset := Vector2.ZERO


func _ready() -> void:
	_capsule.radius = 0.3
	_collision.shape = _capsule
	add_child(_collision)
	camera.fov = 75.0
	camera.near = 0.05
	add_child(camera)
	_apply_height()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * MOUSE_SENSITIVITY, -1.5, 1.5)
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	var crouching := Input.is_physical_key_pressed(KEY_CTRL) or Input.is_physical_key_pressed(KEY_C)
	# ponytail: no headroom check when standing up; ceilings are never below standing height yet.
	_height = move_toward(_height, CROUCHING_HEIGHT if crouching else STANDING_HEIGHT, CROUCH_RATE * delta)
	_apply_height()

	var input := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var speed := CROUCH_SPEED if crouching else (RUN_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else WALK_SPEED)
	var target := (transform.basis * Vector3(input.x, 0.0, input.y)).normalized() * speed
	var horizontal := Vector2(velocity.x, velocity.z).move_toward(Vector2(target.x, target.z), ACCELERATION * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.y
	move_and_slide()
	_update_view_bob(delta)


## Bob amplitude scales with speed relative to walking; it settles to rest when the player stops.
func _update_view_bob(delta: float) -> void:
	var ground_speed := Vector2(velocity.x, velocity.z).length() if is_on_floor() else 0.0
	_step_phase = fmod(_step_phase + ground_speed * delta * PI / STEP_LENGTH, TAU)
	var amplitude := minf(ground_speed / WALK_SPEED, 1.6)
	var target := Vector2(sin(_step_phase) * BOB_LATERAL, -absf(sin(_step_phase)) * BOB_VERTICAL) * amplitude
	_bob_offset = _bob_offset.lerp(target, minf(BOB_SETTLE_RATE * delta, 1.0))
	camera.position.x = _bob_offset.x
	_apply_height()


func _apply_height() -> void:
	_capsule.height = _height
	_collision.position.y = _height * 0.5
	camera.position.y = _height - EYE_BELOW_TOP + _bob_offset.y
