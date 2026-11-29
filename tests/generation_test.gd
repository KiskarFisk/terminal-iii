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

	for seed_value in range(40):
		_verify_control_suite(seed_value)
	_verify(AreaLayout.generate_control_suite(1).cells != AreaLayout.generate_control_suite(2).cells,
		"control suite: different seeds give different layouts")

	print("GENERATION TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify_control_suite(seed_value: int) -> void:
	var layout := AreaLayout.generate_control_suite(seed_value)
	var repeat := AreaLayout.generate_control_suite(seed_value)
	var label := "control suite seed %d" % seed_value
	_verify(layout.cells == repeat.cells and layout.exits == repeat.exits and layout.props == repeat.props
		and layout.fixtures == repeat.fixtures and layout.terminal_position == repeat.terminal_position,
		label + ": identical output on repetition")

	var cell_of := func(position: Vector3) -> Vector2i:
		return Vector2i(floori(position.x / layout.cell_size), floori(position.z / layout.cell_size))
	var start: Vector2i = cell_of.call(layout.player_position)
	_verify(layout.reachable_cell_count(start) == layout.open_cell_count(), label + ": every open cell reachable from the start")
	_verify(layout.is_open(cell_of.call(layout.terminal_position)), label + ": base terminal on an open cell")
	for prop in layout.props:
		if prop["kind"] != "clock":
			_verify(layout.is_open(cell_of.call(prop["position"])), label + ": %s on an open cell" % prop["kind"])
	for fixture in layout.fixtures:
		_verify(layout.is_open(cell_of.call(fixture["position"])), label + ": fixture on an open cell")

	_verify(layout.exits.size() == 2 and layout.exits[0]["side"] != layout.exits[1]["side"],
		label + ": doorway and locked door on different sides")
	for exit in layout.exits:
		var outward := Vector3(exit["side"].x, 0.0, exit["side"].y)
		var inside: Vector2i = cell_of.call(exit["position"] - outward * 0.2)
		var beyond: Vector2i = cell_of.call(exit["position"] + outward * 0.2)
		_verify(layout.is_open(inside) and not layout.is_open(beyond), label + ": exit on the outer wall")
		var on_border := beyond.x == 0 or beyond.y == 0 or beyond.x == layout.size.x - 1 or beyond.y == layout.size.y - 1
		_verify(on_border, label + ": exit leads out of the area")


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
