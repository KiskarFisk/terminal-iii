class_name AreaLayout
extends RefCounted
## Cell layout of one area, generated deterministically from a seed.
## Plain data only: no scene nodes, so it can be verified headless.
##
## The area is a grid of cells. Corridors are laid on a lattice of nodes:
## each node is a 2 x 2 block of open cells, and adjacent nodes are joined
## by a 2-cell passage, giving corridors two cells wide with walls two cells
## thick between them. Rooms open whole rectangles of nodes.

enum ExitKind { DOORWAY, LOCKED_DOOR }

const CELL_SOLID := 0
const CELL_OPEN := 1
const NODE_PITCH := 4
const DIRECTIONS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var seed_value: int
var node_count: Vector2i
var size: Vector2i
var cell_size := 1.25
var ceiling_height := 2.7
var cells := PackedByteArray()
var central_room := Rect2i()
var rooms: Array[Rect2i] = []
## Each exit: { "node": Vector2i, "side": Vector2i, "kind": ExitKind }.
var exits: Array[Dictionary] = []

var _rng := RandomNumberGenerator.new()


static func generate(seed_value: int, node_count := Vector2i(10, 10)) -> AreaLayout:
	var layout := AreaLayout.new()
	layout.seed_value = seed_value
	layout.node_count = node_count
	layout.size = node_count * NODE_PITCH
	layout._rng.seed = seed_value
	layout.cells.resize(layout.size.x * layout.size.y)
	layout._carve_corridors()
	layout._open_loops(int(node_count.x * node_count.y / 8.0))
	layout._place_rooms(4)
	layout._place_exits()
	return layout


func is_open(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
		return false
	return cells[cell.y * size.x + cell.x] == CELL_OPEN


func node_centre(node: Vector2i) -> Vector3:
	return Vector3((NODE_PITCH * node.x + 2) * cell_size, 0.0, (NODE_PITCH * node.y + 2) * cell_size)


func central_node() -> Vector2i:
	return central_room.position + Vector2i(1, 1)


func open_cell_count() -> int:
	return cells.count(CELL_OPEN)


## Number of open cells reachable from the given cell (breadth-first search).
func reachable_cell_count(start: Vector2i) -> int:
	if not is_open(start):
		return 0
	var visited := {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		for direction in DIRECTIONS:
			var next := cell + direction
			if is_open(next) and not visited.has(next):
				visited[next] = true
				queue.append(next)
	return visited.size()


func _set_open(from: Vector2i, to: Vector2i) -> void:
	for z in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			cells[z * size.x + x] = CELL_OPEN


func _node_in_bounds(node: Vector2i) -> bool:
	return node.x >= 0 and node.y >= 0 and node.x < node_count.x and node.y < node_count.y


func _open_node(node: Vector2i) -> void:
	var origin := node * NODE_PITCH + Vector2i(1, 1)
	_set_open(origin, origin + Vector2i(1, 1))


func _open_passage(a: Vector2i, b: Vector2i) -> void:
	var low := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var origin := low * NODE_PITCH + Vector2i(1, 1)
	if a.x != b.x:
		_set_open(origin + Vector2i(2, 0), origin + Vector2i(3, 1))
	else:
		_set_open(origin + Vector2i(0, 2), origin + Vector2i(1, 3))


func _shuffled_directions() -> Array[Vector2i]:
	# Fisher-Yates with the area's own generator; Array.shuffle() would use the global one.
	var result := DIRECTIONS.duplicate()
	for i in range(result.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var held: Vector2i = result[i]
		result[i] = result[j]
		result[j] = held
	return result


## Recursive backtracker over the node lattice: every node is joined, so
## every open cell is reachable.
func _carve_corridors() -> void:
	var start := Vector2i(_rng.randi_range(0, node_count.x - 1), _rng.randi_range(0, node_count.y - 1))
	var visited := {start: true}
	var stack: Array[Vector2i] = [start]
	_open_node(start)
	while not stack.is_empty():
		var node: Vector2i = stack.back()
		var advanced := false
		for direction in _shuffled_directions():
			var next := node + direction
			if _node_in_bounds(next) and not visited.has(next):
				visited[next] = true
				_open_node(next)
				_open_passage(node, next)
				stack.append(next)
				advanced = true
				break
		if not advanced:
			stack.pop_back()


func _open_loops(count: int) -> void:
	for i in count:
		var node := Vector2i(_rng.randi_range(0, node_count.x - 1), _rng.randi_range(0, node_count.y - 1))
		var next := node + DIRECTIONS[_rng.randi_range(0, 3)]
		if _node_in_bounds(next):
			_open_passage(node, next)


func _open_room(room: Rect2i) -> void:
	var from := room.position * NODE_PITCH + Vector2i(1, 1)
	var to := (room.end - Vector2i(1, 1)) * NODE_PITCH + Vector2i(2, 2)
	_set_open(from, to)


func _place_rooms(side_room_attempts: int) -> void:
	central_room = Rect2i((node_count - Vector2i(3, 3)) / 2, Vector2i(3, 3))
	rooms.append(central_room)
	_open_room(central_room)
	for i in side_room_attempts:
		var room_size := Vector2i(_rng.randi_range(2, 3), _rng.randi_range(2, 3))
		var room := Rect2i(
			Vector2i(_rng.randi_range(0, node_count.x - room_size.x), _rng.randi_range(0, node_count.y - room_size.y)),
			room_size)
		var separate := true
		for existing in rooms:
			if existing.grow(1).intersects(room):
				separate = false
				break
		if separate:
			rooms.append(room)
			_open_room(room)


func _border_positions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for x in node_count.x:
		result.append({"node": Vector2i(x, 0), "side": Vector2i(0, -1)})
		result.append({"node": Vector2i(x, node_count.y - 1), "side": Vector2i(0, 1)})
	for z in node_count.y:
		result.append({"node": Vector2i(0, z), "side": Vector2i(-1, 0)})
		result.append({"node": Vector2i(node_count.x - 1, z), "side": Vector2i(1, 0)})
	return result


func _place_exits() -> void:
	var positions := _border_positions()
	var doorway: Dictionary = positions[_rng.randi_range(0, positions.size() - 1)]
	doorway["kind"] = ExitKind.DOORWAY
	exits.append(doorway)
	var other_sides := positions.filter(func(entry: Dictionary) -> bool: return entry["side"] != doorway["side"])
	var locked: Dictionary = other_sides[_rng.randi_range(0, other_sides.size() - 1)]
	locked["kind"] = ExitKind.LOCKED_DOOR
	exits.append(locked)
