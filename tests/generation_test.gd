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
		_verify(_shortest_dead_end(layout) > AreaLayout.SHORT_DEAD_END_NODES,
			"seed %d: no dead end of %d nodes or fewer" % [seed_value, AreaLayout.SHORT_DEAD_END_NODES])
		for exit in layout.exits:
			var node_cell: Vector2i = exit["node"] * AreaLayout.NODE_PITCH + Vector2i(1, 1)
			var side: Vector2i = exit["side"]
			var beyond := node_cell + side * 2 if side.x > 0 or side.y > 0 else node_cell + side
			_verify(layout.is_open(node_cell) and not layout.is_open(beyond),
				"seed %d: exit at open node against the border wall" % seed_value)

	_verify(AreaLayout.generate(1).cells != AreaLayout.generate(2).cells, "different seeds give different layouts")

	print("GENERATION TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


## Length in nodes of the shortest dead end that leaves a junction (a node with three or more
## ways out, or a room); a large number when there is none.
func _shortest_dead_end(layout: AreaLayout) -> int:
	var shortest := 1 << 30
	for z in layout.node_count.y:
		for x in layout.node_count.x:
			var node := Vector2i(x, z)
			if not layout.is_node_open(node) or layout.is_room_node(node) or layout.passage_neighbours(node).size() != 1:
				continue
			var length := 1
			var previous := node
			var current: Vector2i = layout.passage_neighbours(node)[0]
			while not layout.is_room_node(current) and layout.passage_neighbours(current).size() == 2:
				var onward: Vector2i = layout.passage_neighbours(current)[0]
				if onward == previous:
					onward = layout.passage_neighbours(current)[1]
				previous = current
				current = onward
				length += 1
			if layout.is_room_node(current) or layout.passage_neighbours(current).size() >= 3:
				shortest = mini(shortest, length)
	return shortest


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
