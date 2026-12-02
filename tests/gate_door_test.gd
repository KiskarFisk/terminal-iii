extends SceneTree
## Verifies the sector gate's door: its panel opens it slowly and shuts it again; it does not shut
## on the player in the opening; a locked gate does not open until released.
## Run: godot --headless --path . -s res://tests/gate_door_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	var player := Node3D.new()
	root.add_child(player)
	player.position = Vector3(0.0, 0.0, 5.0)
	var gate := GateDoor.new()
	gate.player = player
	root.add_child(gate)
	gate.press()
	_run(gate, GateDoor.MOTION_SECONDS * 0.5)
	_verify(gate.opening > 0.4 and gate.opening < 0.6, "the gate opens slowly")
	gate.press()
	_run(gate, GateDoor.MOTION_SECONDS * 0.6)
	_verify(gate.opening == 1.0, "the gate opens fully, a press while moving ignored")
	gate.press()
	_run(gate, 2.0)
	player.position = Vector3.ZERO
	_run(gate, 1.0)
	player.position = Vector3(0.0, 0.0, 5.0)
	_run(gate, GateDoor.MOTION_SECONDS)
	_verify(gate.opening == 1.0, "closing on the player, it opens again")
	gate.press()
	_run(gate, GateDoor.MOTION_SECONDS + 0.5)
	_verify(gate.opening == 0.0, "the panel shuts it")

	gate.locked = true
	gate.press()
	_run(gate, 2.0)
	_verify(gate.opening == 0.0, "a locked gate does not open")
	gate.unlock()
	gate.press()
	_run(gate, 1.0)
	_verify(gate.opening > 0.0, "once released it opens")

	# A sector lockdown: sealed, the open gate shuts and will not be worked.
	_run(gate, GateDoor.MOTION_SECONDS)
	gate.set_lockdown("SEALED")
	_run(gate, GateDoor.MOTION_SECONDS + 0.5)
	_verify(gate.opening == 0.0, "sealed, the gate shuts")
	gate.press()
	_run(gate, 1.0)
	_verify(gate.opening == 0.0, "sealed, it will not open")
	gate.set_lockdown("")
	gate.press()
	_run(gate, 1.0)
	_verify(gate.opening > 0.0, "the lockdown over, it opens")
	print("GATE DOOR TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


## Steps the door's motion by hand, a sixtieth of a second at a time.
func _run(gate: GateDoor, seconds: float) -> void:
	for i in int(seconds * 60.0):
		gate._physics_process(1.0 / 60.0)


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
