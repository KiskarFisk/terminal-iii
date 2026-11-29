class_name AreaLayout
extends RefCounted
## Layout of one area, generated deterministically from a seed.
## Plain data only: no scene nodes, so it can be verified headless.
##
## Every carving method produces the same description: a grid of open and solid cells,
## rooms (for the plan), light fixtures, props, exits, the base terminal and the
## player's start. AreaBuilder builds the scene from that description alone.
##
## Carving methods:
##   generate()               corridor maze on a node lattice (below)
##   generate_control_suite() the control room suite (design: docs/area_design.md section 5)
##
## Maze: corridors are laid on a lattice of nodes:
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
var floor_colour := Color(0.42, 0.41, 0.38)
## Side of a floor tile in metres; 0.6 is the raised access floor of equipment spaces.
var floor_tile_size := 0.5
var cells := PackedByteArray()
var central_room := Rect2i()
var rooms: Array[Rect2i] = []
## Each exit: { "position": Vector3 (floor point on the inside face of the outer wall),
## "side": Vector2i (outward), "kind": ExitKind }; maze exits also carry "node".
var exits: Array[Dictionary] = []
## Rooms in cell coordinates, for the plan.
var room_cells: Array[Rect2i] = []
## Each fixture: { "position": Vector3 (centre, on the floor below it), "energy": float }.
var fixtures: Array[Dictionary] = []
## Each prop: { "kind": String, "position": Vector3, "yaw": float }, plus kind-specific keys.
## Local +Z of a prop is its front.
var props: Array[Dictionary] = []
## The base terminal; its screen (local +Z) faces along the yaw.
var terminal_position := Vector3.ZERO
var terminal_yaw := 0.0
var player_position := Vector3.ZERO
## The player looks along local -Z.
var player_yaw := 0.0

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
	layout._describe_maze()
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


func _describe_maze() -> void:
	for room in rooms:
		var from := node_origin_cell(room.position)
		room_cells.append(Rect2i(from, node_origin_cell(room.end - Vector2i(1, 1)) + Vector2i(2, 2) - from))
	for node: Vector2i in _nodes:
		fixtures.append({"position": node_centre(node), "energy": 1.0})
	for exit in exits:
		var side: Vector2i = exit["side"]
		exit["position"] = node_centre(exit["node"]) + Vector3(side.x, 0.0, side.y) * cell_size
	terminal_position = node_centre(central_node())
	player_position = terminal_position + Vector3(0.0, 0.0, 2.2)


# ---------------------------------------------------------------------------
# Control room suite
# ---------------------------------------------------------------------------
#
# Cell plan before mirroring (north is negative Z):
#
#   border wall
#   corridor ring, 2 cells wide, all round
#   wall, 1 cell
#   +-------------------------------+
#   | equipment room (4 cells deep) |
#   +--- opening -------------------+
#   | control room      |w| office  |
#   |  arc of consoles  |a| (4 wide)|
#   |  facing north     |l|         |
#   +---- opening (2) --+-+---------+
#   wall, 1 cell; corridor ring; border wall
#
# The seed sets the overall size, mirrors the plan east-west and north-south,
# and chooses the exits on the outer wall of the ring.

const SUITE_CONSOLE_COUNT := 5
const SUITE_ARC_RADIUS := 3.2
const SUITE_ARC_SPREAD_DEGREES := 50.0
const SUITE_RACK_WIDTH := 0.6
const SUITE_RACK_DEPTH := 1.0


static func generate_control_suite(seed_value: int) -> AreaLayout:
	var layout := AreaLayout.new()
	layout.seed_value = seed_value
	layout._rng.seed = seed_value
	layout._carve_control_suite()
	return layout


## Point in continuous cell coordinates to a floor position in metres.
func _metres(cell_point: Vector2) -> Vector3:
	return Vector3(cell_point.x * cell_size, 0.0, cell_point.y * cell_size)


func _open_cells(from: Vector2i, to: Vector2i) -> void:
	_set_open(Vector2i(mini(from.x, to.x), mini(from.y, to.y)), Vector2i(maxi(from.x, to.x), maxi(from.y, to.y)))


func _carve_control_suite() -> void:
	floor_colour = Color(0.36, 0.38, 0.4)
	floor_tile_size = 0.6
	size = Vector2i(_rng.randi_range(20, 24), _rng.randi_range(18, 22))
	cells.resize(size.x * size.y)
	cells.fill(CELL_SOLID)
	var w := size.x
	var d := size.y

	# Corridor ring.
	_open_cells(Vector2i(1, 1), Vector2i(w - 2, 2))
	_open_cells(Vector2i(1, d - 3), Vector2i(w - 2, d - 2))
	_open_cells(Vector2i(1, 1), Vector2i(2, d - 2))
	_open_cells(Vector2i(w - 3, 1), Vector2i(w - 2, d - 2))

	# Rooms inside the ring, with one wall cell between them and the ring.
	var x0 := 4
	var z0 := 4
	var x1 := w - 5
	var z1 := d - 5
	var office_x := x1 - 3
	var equipment := Rect2i(x0, z0, x1 - x0 + 1, 4)
	var control := Rect2i(x0, z0 + 5, office_x - 1 - x0, z1 - z0 - 4)
	var office := Rect2i(office_x, z0 + 5, x1 - office_x + 1, z1 - z0 - 4)
	for room: Rect2i in [equipment, control, office]:
		_open_cells(room.position, room.end - Vector2i.ONE)
		room_cells.append(room)

	# Openings: control room to the ring (2 cells), to the equipment room and to the office (1 cell each).
	var entrance_x := control.position.x + control.size.x / 2 - 1
	_open_cells(Vector2i(entrance_x, z1 + 1), Vector2i(entrance_x + 1, z1 + 1))
	_open_cells(Vector2i(x0 + 1, z0 + 4), Vector2i(x0 + 1, z0 + 4))
	_open_cells(Vector2i(office_x - 1, z1 - 1), Vector2i(office_x - 1, z1 - 1))

	# Arc of consoles facing the north wall of the control room. The centre one is the base terminal.
	var arc_centre := _metres(Vector2(control.position.x + control.size.x * 0.5, control.position.y))
	for i in SUITE_CONSOLE_COUNT:
		var angle := deg_to_rad(lerpf(-SUITE_ARC_SPREAD_DEGREES, SUITE_ARC_SPREAD_DEGREES, i / float(SUITE_CONSOLE_COUNT - 1)))
		var position := arc_centre + Vector3(sin(angle), 0.0, cos(angle)) * SUITE_ARC_RADIUS
		if i == SUITE_CONSOLE_COUNT / 2:
			terminal_position = position
			terminal_yaw = angle
		else:
			props.append({"kind": "dead_console", "position": position, "yaw": angle})
	player_position = arc_centre + Vector3(0.0, 0.0, SUITE_ARC_RADIUS + 1.3)
	player_yaw = 0.0
	props.append({"kind": "clock", "position": arc_centre + Vector3(0.0, 2.1, 0.02), "yaw": 0.0,
		"start_seconds": _rng.randi_range(0, 43199)})

	# Racks along the north wall of the equipment room, fronts facing south.
	var rack_wall := _metres(Vector2(equipment.position.x, equipment.position.y))
	var rack_span := equipment.size.x * cell_size
	var rack_count := int((rack_span - 0.4) / (SUITE_RACK_WIDTH + 0.1))
	for i in rack_count:
		var along := 0.2 + SUITE_RACK_WIDTH * 0.5 + i * (SUITE_RACK_WIDTH + 0.1)
		props.append({"kind": "rack", "position": rack_wall + Vector3(along, 0.0, SUITE_RACK_DEPTH * 0.5), "yaw": 0.0})
	props.append({"kind": "desk", "position": _metres(Vector2(office.position.x + office.size.x * 0.5, office.position.y + 1.2)), "yaw": 0.0})

	# Light: dim over the consoles and at the entrance, as control rooms are kept; normal elsewhere.
	fixtures.append({"position": arc_centre + Vector3(-1.6, 0.0, 2.4), "energy": 0.5})
	fixtures.append({"position": arc_centre + Vector3(1.6, 0.0, 2.4), "energy": 0.5})
	fixtures.append({"position": _metres(Vector2(entrance_x + 1, z1 - 0.5)), "energy": 0.3})
	for i in 2:
		fixtures.append({"position": _metres(Vector2(equipment.position.x + equipment.size.x * (0.25 + 0.5 * i), equipment.position.y + 2.5)), "energy": 0.8})
	fixtures.append({"position": _metres(Vector2(office.position.x + office.size.x * 0.5, office.position.y + office.size.y * 0.5)), "energy": 0.8})
	var x := 2
	while x <= w - 2:
		fixtures.append({"position": _metres(Vector2(x, 2)), "energy": 1.0})
		fixtures.append({"position": _metres(Vector2(x, d - 2)), "energy": 1.0})
		x += 4
	var z := 6
	while z <= d - 6:
		fixtures.append({"position": _metres(Vector2(2, z)), "energy": 1.0})
		fixtures.append({"position": _metres(Vector2(w - 2, z)), "energy": 1.0})
		z += 4

	_mirror(_rng.randi_range(0, 1) == 1, _rng.randi_range(0, 1) == 1)
	_place_suite_exits()


## Mirrors the whole plan east-west and/or north-south. The ring is symmetric, so only
## the rooms, props, fixtures, terminal and start move.
func _mirror(east_west: bool, north_south: bool) -> void:
	if not east_west and not north_south:
		return
	var extent := Vector3(size.x * cell_size, 0.0, size.y * cell_size)
	var mirrored := PackedByteArray()
	mirrored.resize(cells.size())
	for z in size.y:
		for x in size.x:
			var source := Vector2i(size.x - 1 - x if east_west else x, size.y - 1 - z if north_south else z)
			mirrored[z * size.x + x] = cells[source.y * size.x + source.x]
	cells = mirrored
	var mirror_point := func(point: Vector3) -> Vector3:
		return Vector3(extent.x - point.x if east_west else point.x, point.y, extent.z - point.z if north_south else point.z)
	var mirror_yaw := func(yaw: float) -> float:
		var facing := Vector2(sin(yaw), cos(yaw))
		facing = Vector2(-facing.x if east_west else facing.x, -facing.y if north_south else facing.y)
		return atan2(facing.x, facing.y)
	for i in room_cells.size():
		var room := room_cells[i]
		var origin := Vector2i(size.x - room.end.x if east_west else room.position.x, size.y - room.end.y if north_south else room.position.y)
		room_cells[i] = Rect2i(origin, room.size)
	for fixture in fixtures:
		fixture["position"] = mirror_point.call(fixture["position"])
	for prop in props:
		prop["position"] = mirror_point.call(prop["position"])
		prop["yaw"] = mirror_yaw.call(prop["yaw"])
	terminal_position = mirror_point.call(terminal_position)
	terminal_yaw = mirror_yaw.call(terminal_yaw)
	player_position = mirror_point.call(player_position)
	player_yaw = mirror_yaw.call(player_yaw)


## A doorway and a locked door on the outer wall of the ring, on different sides, kept
## three cells clear of the corners so the breaker box fits beside the doorway.
func _place_suite_exits() -> void:
	var candidates: Array[Dictionary] = []
	for x in range(4, size.x - 4):
		candidates.append({"cell": Vector2i(x, 1), "side": Vector2i(0, -1)})
		candidates.append({"cell": Vector2i(x, size.y - 2), "side": Vector2i(0, 1)})
	for z in range(4, size.y - 4):
		candidates.append({"cell": Vector2i(1, z), "side": Vector2i(-1, 0)})
		candidates.append({"cell": Vector2i(size.x - 2, z), "side": Vector2i(1, 0)})
	var doorway: Dictionary = candidates[_rng.randi_range(0, candidates.size() - 1)]
	var others := candidates.filter(func(entry: Dictionary) -> bool: return entry["side"] != doorway["side"])
	var locked: Dictionary = others[_rng.randi_range(0, others.size() - 1)]
	for pair in [[doorway, ExitKind.DOORWAY], [locked, ExitKind.LOCKED_DOOR]]:
		var entry: Dictionary = pair[0]
		var cell: Vector2i = entry["cell"]
		var side: Vector2i = entry["side"]
		exits.append({
			"position": _metres(Vector2(cell) + Vector2(0.5, 0.5) + Vector2(side) * 0.5),
			"side": side,
			"kind": pair[1],
		})
