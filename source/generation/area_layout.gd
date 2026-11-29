class_name AreaLayout
extends RefCounted
## Cell layout of one area, generated deterministically from a seed.
## Plain data only: no scene nodes, so it can be verified headless.
##
## The area is a grid of cells. Corridors are laid on a lattice of nodes:
## each node is a 2 x 2 block of open cells, and adjacent nodes are joined
## by a 2-cell passage, giving corridors two cells wide with walls two cells
## thick between them. Rooms open whole rectangles of nodes.
##
## Generation builds the node graph first (corridors, loops, rooms, removal of
## short dead ends, exits) and converts it to cells last.

enum ExitKind { DOORWAY, LOCKED_DOOR }

const CELL_SOLID := 0
const CELL_OPEN := 1
const NODE_PITCH := 4
const DIRECTIONS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## Dead ends this many nodes long or shorter, measured from the junction they leave, are removed.
const SHORT_DEAD_END_NODES := 2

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
## Open nodes, as a set.
var _nodes := {}
## Node -> Array[Vector2i] of nodes joined to it by a passage.
var _passages := {}


static func generate(seed_value: int, node_count := Vector2i(10, 10)) -> AreaLayout:
	var layout := AreaLayout.new()
	layout.seed_value = seed_value
	layout.node_count = node_count
	layout.size = node_count * NODE_PITCH
	layout._rng.seed = seed_value
	layout._carve_corridors()
	layout._open_loops(int(node_count.x * node_count.y / 8.0))
	layout._place_rooms(4)
	layout._remove_short_dead_ends()
	layout._place_exits()
	layout._rasterise()
	return layout


func is_open(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
		return false
	return cells[cell.y * size.x + cell.x] == CELL_OPEN


func is_node_open(node: Vector2i) -> bool:
	return _nodes.has(node)


func is_room_node(node: Vector2i) -> bool:
	for room in rooms:
		if room.has_point(node):
			return true
	return false


## Nodes joined to the given node by a corridor passage (passages inside rooms are not listed).
func passage_neighbours(node: Vector2i) -> Array:
	return _passages.get(node, [])


func node_centre(node: Vector2i) -> Vector3:
	return Vector3((NODE_PITCH * node.x + 2) * cell_size, 0.0, (NODE_PITCH * node.y + 2) * cell_size)


## Top-left cell of a node's 2 x 2 block.
static func node_origin_cell(node: Vector2i) -> Vector2i:
	return node * NODE_PITCH + Vector2i(1, 1)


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


# ---------------------------------------------------------------------------
# Node graph
# ---------------------------------------------------------------------------

func _node_in_bounds(node: Vector2i) -> bool:
	return node.x >= 0 and node.y >= 0 and node.x < node_count.x and node.y < node_count.y


func _join(a: Vector2i, b: Vector2i) -> void:
	_nodes[a] = true
	_nodes[b] = true
	for pair in [[a, b], [b, a]]:
		var list: Array = _passages.get_or_add(pair[0], [])
		if not list.has(pair[1]):
			list.append(pair[1])


func _remove_node(node: Vector2i) -> void:
	for neighbour: Vector2i in passage_neighbours(node):
		_passages[neighbour].erase(node)
	_passages.erase(node)
	_nodes.erase(node)


func _shuffled_directions() -> Array[Vector2i]:
	# Fisher-Yates with the area's own generator; Array.shuffle() would use the global one.
	var result := DIRECTIONS.duplicate()
	for i in range(result.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var held: Vector2i = result[i]
		result[i] = result[j]
		result[j] = held
	return result


## Recursive backtracker over the node lattice: every node is joined.
func _carve_corridors() -> void:
	var start := Vector2i(_rng.randi_range(0, node_count.x - 1), _rng.randi_range(0, node_count.y - 1))
	var visited := {start: true}
	var stack: Array[Vector2i] = [start]
	_nodes[start] = true
	while not stack.is_empty():
		var node: Vector2i = stack.back()
		var advanced := false
		for direction in _shuffled_directions():
			var next := node + direction
			if _node_in_bounds(next) and not visited.has(next):
				visited[next] = true
				_join(node, next)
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
			_join(node, next)


func _place_rooms(side_room_attempts: int) -> void:
	central_room = Rect2i((node_count - Vector2i(3, 3)) / 2, Vector2i(3, 3))
	rooms.append(central_room)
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


## A node is a junction when three or more ways lead from it; a room counts as a junction.
func _is_junction(node: Vector2i) -> bool:
	return is_room_node(node) or passage_neighbours(node).size() >= 3


## Removes dead ends of SHORT_DEAD_END_NODES nodes or fewer that leave a junction, repeating
## until none remain (removing spurs can turn a junction into the end of a new short spur).
func _remove_short_dead_ends() -> void:
	var removed := true
	while removed:
		removed = false
		for z in node_count.y:
			for x in node_count.x:
				var node := Vector2i(x, z)
				if not is_node_open(node) or is_room_node(node) or passage_neighbours(node).size() != 1:
					continue
				var spur := _trace_dead_end(node)
				if not spur.is_empty() and spur.size() <= SHORT_DEAD_END_NODES:
					for spur_node in spur:
						_remove_node(spur_node)
					removed = true


## The nodes of the dead end that ends at the given node, up to (not including) the junction it
## leaves. Empty when the corridor reaches no junction.
func _trace_dead_end(end: Vector2i) -> Array[Vector2i]:
	var spur: Array[Vector2i] = [end]
	var previous := end
	var current: Vector2i = passage_neighbours(end)[0]
	while not _is_junction(current):
		var onward := passage_neighbours(current).filter(func(n: Vector2i) -> bool: return n != previous)
		if onward.is_empty():
			return []
		spur.append(current)
		previous = current
		current = onward[0]
	return spur


func _place_exits() -> void:
	var positions: Array[Dictionary] = []
	for x in node_count.x:
		positions.append({"node": Vector2i(x, 0), "side": Vector2i(0, -1)})
		positions.append({"node": Vector2i(x, node_count.y - 1), "side": Vector2i(0, 1)})
	for z in node_count.y:
		positions.append({"node": Vector2i(0, z), "side": Vector2i(-1, 0)})
		positions.append({"node": Vector2i(node_count.x - 1, z), "side": Vector2i(1, 0)})
	positions = positions.filter(func(entry: Dictionary) -> bool: return is_node_open(entry["node"]))

	var doorway: Dictionary = positions[_rng.randi_range(0, positions.size() - 1)]
	doorway["kind"] = ExitKind.DOORWAY
	exits.append(doorway)
	var other_sides := positions.filter(func(entry: Dictionary) -> bool: return entry["side"] != doorway["side"])
	var locked: Dictionary = other_sides[_rng.randi_range(0, other_sides.size() - 1)]
	locked["kind"] = ExitKind.LOCKED_DOOR
	exits.append(locked)


# ---------------------------------------------------------------------------
# Cells
# ---------------------------------------------------------------------------

func _set_open(from: Vector2i, to: Vector2i) -> void:
	for z in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			cells[z * size.x + x] = CELL_OPEN


func _rasterise() -> void:
	cells.resize(size.x * size.y)
	cells.fill(CELL_SOLID)
	for node: Vector2i in _nodes:
		var origin := node_origin_cell(node)
		_set_open(origin, origin + Vector2i(1, 1))
		for neighbour: Vector2i in passage_neighbours(node):
			if neighbour.x > node.x:
				_set_open(origin + Vector2i(2, 0), origin + Vector2i(3, 1))
			elif neighbour.y > node.y:
				_set_open(origin + Vector2i(0, 2), origin + Vector2i(1, 3))
	for room in rooms:
		_set_open(node_origin_cell(room.position), node_origin_cell(room.end - Vector2i(1, 1)) + Vector2i(1, 1))
