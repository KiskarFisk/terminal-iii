extends SceneTree
## Verifies area generation: determinism, connectivity, and exit placement.
## Run: godot --headless --path . -s res://tests/generation_test.gd

var failures := 0


func _init() -> void:
	for seed_value in [1, 2, 12345, 987654321, -42]:
		var layout := AreaLayout.generate(seed_value)
		var repeat := AreaLayout.generate(seed_value)
		_verify(layout.cells == repeat.cells and layout.exits == repeat.exits and layout.rooms == repeat.rooms,
			"seed %d: identical output on repetition" % seed_value)

		var terminal_cell := layout.central_node() * AreaLayout.NODE_PITCH + Vector2i(1, 1)
		_verify(layout.reachable_cell_count(terminal_cell) == layout.open_cell_count(),
			"seed %d: every open cell reachable from the base terminal" % seed_value)

		_verify(layout.exits.size() == 2 and layout.exits[0]["side"] != layout.exits[1]["side"],
			"seed %d: doorway and locked door on different sides" % seed_value)
		for exit in layout.exits:
			var node_cell: Vector2i = exit["node"] * AreaLayout.NODE_PITCH + Vector2i(1, 1)
			var side: Vector2i = exit["side"]
			var beyond := node_cell + side * 2 if side.x > 0 or side.y > 0 else node_cell + side
			_verify(layout.is_open(node_cell) and not layout.is_open(beyond),
				"seed %d: exit at open node against the border wall" % seed_value)

	_verify(AreaLayout.generate(1).cells != AreaLayout.generate(2).cells, "different seeds give different layouts")

	print("GENERATION TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
