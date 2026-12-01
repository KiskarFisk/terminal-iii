extends SceneTree
## Verifies the interlocked pair of doors (the media handling anteroom): while one is open the
## other does not open, and once it has shut the other does.
## Run: godot --headless --path . -s res://tests/door_interlock_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	var player := Node3D.new()
	root.add_child(player)
	var outer := SlidingDoor.new()
	var inner := SlidingDoor.new()
	outer.interlock = func() -> Variant: return inner
	inner.interlock = func() -> Variant: return outer
	for door in [outer, inner]:
		door.player = player
		root.add_child(door)
	outer.use()
	await process_frame
	inner.use()
	_verify(outer.is_open() and not inner.is_open(), "the inner door is held shut while the outer is open")
	# The player walks away; the outer door closes by itself.
	player.position = Vector3(10.0, 0.0, 0.0)
	await create_timer(SlidingDoor.HOLD_SECONDS + SlidingDoor.MOTION_SECONDS + 0.3).timeout
	_verify(not outer.is_open(), "the outer door shuts")
	await process_frame
	inner.use()
	_verify(inner.is_open(), "the inner door opens once the outer has shut")
	await process_frame
	outer.use()
	_verify(not outer._open, "the outer door is held shut while the inner is open")
	print("DOOR INTERLOCK TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
