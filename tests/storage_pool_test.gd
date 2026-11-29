extends Node
## Verifies the storage set's pool of live screens: taking a storage terminal brings a pool terminal
## to it under its designation, the nearest terminals are covered, and the terminal in use is never
## moved however many others are taken. A scene: godot --headless --path . res://tests/storage_pool_test.tscn

var failures := 0


func _ready() -> void:
	var main: Node3D = load("res://source/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var storage: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "storage_set")[0]
	var layout := AreaLayout.for_area(main.plan, storage, storage["level"])
	var first: Dictionary = layout.storage_terminals[0]
	main.player.global_position = main.building.area_origin(storage, storage["level"]) + first["position"]
	main.building.update_now()
	var area: Area = main.building.built["%d:%d" % [storage["id"], storage["level"]]]
	var pool: StoragePool = area.storage_pool
	for i in 30:
		await get_tree().process_frame

	var used := pool.take(first["number"])
	_verify(used.designation == "S%04d" % first["number"] and used.position.distance_to(first["position"]) < 0.01, "pool terminal brought to the first storage terminal")
	_verify(used.interpreter.commands.has("DIR"), "archive commands attached")
	main.player.terminal = used
	for terminal in layout.storage_terminals.slice(1, 20):
		var taken := pool.take(terminal["number"])
		_verify(taken != used and taken.designation == "S%04d" % terminal["number"], "S%04d taken without moving the one in use" % terminal["number"])
	_verify(used.designation == "S%04d" % first["number"], "the terminal in use stayed put")
	print("STORAGE POOL TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(failures)


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
