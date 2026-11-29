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
## Ceiling colour and tile size; a tile size of zero is a plain concrete soffit, without tiles.
var ceiling_colour := Color(0.82, 0.82, 0.79)
var ceiling_tile_size := 0.6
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
## Fog density added by a fog volume over the whole area, on top of the building's own.
var fog_density := 0.0
## Distance from the player at which the fixtures' lights fade out.
var light_fade_distance := 22.0

var _rng := RandomNumberGenerator.new()
## Open nodes, as a set.
var _nodes := {}
## Node -> Array[Vector2i] of nodes joined to it by a passage.
var _passages := {}


## With `with_exits` the maze is a stand-alone area: it places its own doorway, locked door and
## base terminal. Without, the caller applies the plan's doorways.
static func generate(seed_value: int, node_count := Vector2i(10, 10), with_exits := true) -> AreaLayout:
	var layout := AreaLayout.new()
	layout.seed_value = seed_value
	layout.node_count = node_count
	layout.size = node_count * NODE_PITCH
	layout._rng.seed = seed_value
	layout._carve_corridors()
	layout._open_loops(int(node_count.x * node_count.y / 8.0))
	layout._place_rooms(4)
	layout._remove_short_dead_ends()
	if with_exits:
		layout._place_exits()
		layout.has_terminal = true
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
	if has_terminal:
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


## Without a size the suite chooses its own; without wanted doorways it places its own
## doorway and locked door on the ring.
static func generate_control_suite(seed_value: int, area_size := Vector2i.ZERO, wanted: Array = []) -> AreaLayout:
	var layout := AreaLayout.new()
	layout.seed_value = seed_value
	layout._rng.seed = seed_value
	layout.has_terminal = true
	layout._carve_control_suite(area_size)
	if wanted.is_empty():
		layout._place_suite_exits()
	else:
		layout._apply_exits(wanted)
	return layout


## Point in continuous cell coordinates to a floor position in metres.
func _metres(cell_point: Vector2) -> Vector3:
	return Vector3(cell_point.x * cell_size, 0.0, cell_point.y * cell_size)


func _open_cells(from: Vector2i, to: Vector2i) -> void:
	_set_open(Vector2i(mini(from.x, to.x), mini(from.y, to.y)), Vector2i(maxi(from.x, to.x), maxi(from.y, to.y)))


func _carve_control_suite(area_size: Vector2i) -> void:
	floor_colour = Color(0.36, 0.38, 0.4)
	floor_tile_size = 0.6
	size = Vector2i(_rng.randi_range(20, 24), _rng.randi_range(18, 22))
	if area_size != Vector2i.ZERO:
		size = area_size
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


# ---------------------------------------------------------------------------
# Areas of the building plan
# ---------------------------------------------------------------------------
#
# for_area() generates the interior of one area of a BuildingPlan on one level, sized to
# its footprint and with its doorways where the plan put them. Each doorway is the area's
# own wall cell, opened; a short passage joins it to the nearest open cell of the interior.
# Kinds without a design of their own yet use the corridor maze as a stand-in, and the plant
# room and cores a plain hall (docs/area_design.md).

const OFFICE_CEILING := 2.4
const HALL_FIXTURE_SPACING := 4

## Door cells: Vector2i -> outward side. Their outer face is the doorway, so no wall is built there.
var door_cells := {}
## Whether the area holds the base terminal (and so the player's start).
var has_terminal := false


static func for_area(plan: BuildingPlan, area: Dictionary, level: int) -> AreaLayout:
	var seed_value := hash([plan.seed_value, area["id"], level])
	var size: Vector2i = area["footprint"].size
	var exits_wanted := plan.exits_for(area, level)
	var layout: AreaLayout
	match area["kind"]:
		"control_room":
			layout = generate_control_suite(seed_value, size, exits_wanted)
		"office_corridors":
			layout = generate_offices(seed_value, size, exits_wanted)
		"stair_core":
			layout = generate_core(plan, area, level)
		"service_tunnel":
			layout = generate_tunnel(plan, area)
		"storage_set":
			layout = generate_storage_set(seed_value, size, exits_wanted)
		"plant_room":
			layout = generate_hall(seed_value, size, exits_wanted, area["levels"] * BuildingPlan.STOREY_HEIGHT - 0.6)
		_:
			layout = generate_maze_to_fit(seed_value, size, exits_wanted)
	return layout


## Opens each wanted doorway: the wall cell, a passage from it to the interior, and for the
## first doorway the cell beside its inner face, where the breaker box stands.
func _apply_exits(wanted: Array) -> void:
	for index in wanted.size():
		var entry: Dictionary = wanted[index]
		var cell: Vector2i = entry["cell"]
		var side: Vector2i = entry["side"]
		var inward := -side
		cells[cell.y * size.x + cell.x] = CELL_OPEN
		door_cells[cell] = side
		var first_inside := cell + inward
		if not is_open(first_inside):
			_open_cells(first_inside, first_inside)
			_join_to_interior(first_inside, cell)
		# After the passage, so the passage is not satisfied by reaching this cell beside it.
		if index == 0:
			var right := Vector2i(-side.y, side.x)
			_open_cells(first_inside + right, first_inside + right)
		exits.append({
			"position": _metres(Vector2(cell) + Vector2(0.5, 0.5) - Vector2(side) * 0.5),
			"side": side,
			"kind": ExitKind.LOCKED_DOOR if entry["locked"] else ExitKind.DOORWAY,
			"doorway": entry["doorway"],
		})


## Carves the shortest passage of single cells from `start` to the nearest open cell that
## is not part of the doorway itself (breadth-first search over the whole interior).
func _join_to_interior(start: Vector2i, door_cell: Vector2i) -> void:
	var previous := {start: start}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		if cell != start and is_open(cell) and cell != door_cell:
			while cell != start:
				_open_cells(cell, cell)
				cell = previous[cell]
			return
		for direction in DIRECTIONS:
			var next := cell + direction
			if next.x < 1 or next.y < 1 or next.x > size.x - 2 or next.y > size.y - 2 or previous.has(next):
				continue
			previous[next] = cell
			queue.append(next)


func _begin(seed_value: int, area_size: Vector2i) -> void:
	self.seed_value = seed_value
	_rng.seed = seed_value
	size = area_size
	cells.resize(size.x * size.y)
	cells.fill(CELL_SOLID)


## Office corridors, double-loaded: a corridor two cells wide down the long axis, with a row
## of offices on each side, each behind a one-cell opening (docs/area_design.md section 3.2).
static func generate_offices(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area_size)
	layout.ceiling_height = OFFICE_CEILING
	layout.floor_colour = Color(0.33, 0.32, 0.36)
	layout.floor_tile_size = 0.5
	layout._carve_offices()
	layout._apply_exits(wanted)
	return layout


func _carve_offices() -> void:
	var across_x := size.x >= size.y
	var length := size.x if across_x else size.y
	var breadth := size.y if across_x else size.x
	var to_cell := func(along: int, across: int) -> Vector2i:
		return Vector2i(along, across) if across_x else Vector2i(across, along)
	var middle := breadth / 2
	# Corridor on the two middle rows, from end wall to end wall.
	for along in range(1, length - 1):
		for across in [middle - 1, middle]:
			var cell: Vector2i = to_cell.call(along, across)
			_open_cells(cell, cell)
	for along in range(2, length - 2, 4):
		fixtures.append({"position": _metres(Vector2(to_cell.call(along, middle))), "energy": 0.8})
	# Offices: three cells wide with a wall cell between, on both sides of the corridor.
	var bands := [[1, middle - 3, middle - 2], [middle + 2, breadth - 2, middle + 1]]
	for band in bands:
		var first: int = band[0]
		var last: int = band[1]
		var opening_row: int = band[2]
		if last < first:
			continue
		var along := 1
		while along + 2 <= length - 2:
			var from: Vector2i = to_cell.call(along, first)
			var to: Vector2i = to_cell.call(along + 2, last)
			_open_cells(from, to)
			var opening: Vector2i = to_cell.call(along + 1, opening_row)
			_open_cells(opening, opening)
			room_cells.append(Rect2i(Vector2i(mini(from.x, to.x), mini(from.y, to.y)), (from - to).abs() + Vector2i.ONE))
			var centre := (Vector2(from) + Vector2(to) + Vector2.ONE) * 0.5
			fixtures.append({"position": _metres(centre), "energy": 0.7})
			along += 4


## A plain hall: the whole interior open, with a grid of fixtures. Stand-in for the plant room
## and the cores until they are built to their designs.
static func generate_hall(seed_value: int, area_size: Vector2i, wanted: Array, ceiling: float) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area_size)
	layout.ceiling_height = ceiling
	layout._open_cells(Vector2i(1, 1), area_size - Vector2i(2, 2))
	layout.room_cells.append(Rect2i(Vector2i.ONE, area_size - Vector2i(2, 2)))
	for z in range(3, area_size.y - 1, HALL_FIXTURE_SPACING):
		for x in range(3, area_size.x - 1, HALL_FIXTURE_SPACING):
			layout.fixtures.append({"position": layout._metres(Vector2(x, z)), "energy": 1.0})
	layout._apply_exits(wanted)
	return layout


## The corridor maze sized to a footprint: as many lattice nodes as fit, the remainder solid.
static func generate_maze_to_fit(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := generate(seed_value, Vector2i(maxi(area_size.x / NODE_PITCH, 2), maxi(area_size.y / NODE_PITCH, 2)), false)
	if layout.size != area_size:
		var fitted := PackedByteArray()
		fitted.resize(area_size.x * area_size.y)
		for z in mini(layout.size.y, area_size.y):
			for x in mini(layout.size.x, area_size.x):
				fitted[z * area_size.x + x] = layout.cells[z * layout.size.x + x]
		layout.size = area_size
		layout.cells = fitted
	layout._apply_exits(wanted)
	return layout


# ---------------------------------------------------------------------------
# Stair core (docs/area_design.md section 6)
# ---------------------------------------------------------------------------
#
# A dog-leg stair in an enclosed well, two cells wide and four long, laid out here in a
# canonical frame and turned into place:
#
#   z 0.00 - 1.25   half landing (against a wall of the core), at half a storey
#   z 1.25 - 5.00   lane A (x 0 - 1.25): rises from the floor at z 5 to the landing
#                   lane B (x 1.25 - 2.5): rises from the landing to the next floor at z 5
#   z 5.00          near end: both lanes open onto the lobby
#
# The flights of each storey sit directly above those of the storey below, a storey higher,
# so the stair repeats level after level. Each level of the core is built separately: its
# floor has a hole over the well (except the lowest), its ceiling is open over the well
# (except the top), and it holds the flights rising to the next level (except the top).
# The well is enclosed by walls on its two long sides and divided down the middle, so the
# hole can be entered only at the near end, where the flights begin and end.

const STAIR_RISERS_PER_FLIGHT := 13
const STAIR_LANE := 1.25
const STAIR_RUN := 3.75
const STAIR_LANDING := 1.25
const STAIR_WELL := Vector2(2.5, 5.0)
## Thickness of the floor slab between storeys.
const SLAB := 0.3

## Cells with no floor (the well, above the lowest level) and no ceiling (below the top).
var open_below := {}
var open_above := {}
## Height of the walls; above the ceiling where the walls rise to meet the floor above.
var wall_height := -1.0
var wall_colour := Color(0.74, 0.73, 0.68)
## Each flight: { "start": Vector3 (centre of the lowest edge, at floor height: its own height is
## "base"), "direction": Vector3 (horizontal,
## up the flight), "base": float (height of the start), "rise", "run", "width", "risers" }.
var flights: Array[Dictionary] = []
## Solid boxes with collision: { "centre": Vector3, "size": Vector3, "yaw": float, "colour": Color }.
var solids: Array[Dictionary] = []
## Signs: { "text", "position" (centre of the face), "yaw" (the face looks along local +Z),
## "glyph_height", "ink", "background", "board": bool (mounted on a plate) }.
var signs: Array[Dictionary] = []
## Wall lamps: { "position" (on the wall face), "yaw" (facing out of the wall), "energy" }.
var wall_lamps: Array[Dictionary] = []


static func generate_core(plan: BuildingPlan, core: Dictionary, level: int) -> AreaLayout:
	var layout := AreaLayout.new()
	var size: Vector2i = core["footprint"].size
	layout._begin(hash([plan.seed_value, core["id"], level]), size)
	var index: int = level - core["level"]
	var count: int = core["levels"]
	var top := index == count - 1
	layout.ceiling_height = BuildingPlan.STOREY_HEIGHT - SLAB
	layout.ceiling_colour = Color(0.5, 0.5, 0.48)
	layout.ceiling_tile_size = 0.0
	layout.wall_height = layout.ceiling_height if top else BuildingPlan.STOREY_HEIGHT
	layout.floor_colour = Color(0.45, 0.45, 0.43)
	layout.floor_tile_size = 1.25
	layout.wall_colour = Color(0.55, 0.55, 0.53)
	layout._open_cells(Vector2i(1, 1), size - Vector2i(2, 2))
	layout.room_cells.append(Rect2i(Vector2i.ONE, size - Vector2i(2, 2)))

	# The stair is placed the same way on every level, from the core alone, clear of every
	# doorway on every level the core serves.
	var keep_clear := {}
	for core_level in range(core["level"], core["level"] + count):
		var wanted := plan.exits_for(core, core_level)
		for i in wanted.size():
			var inside: Vector2i = wanted[i]["cell"] - wanted[i]["side"]
			keep_clear[inside] = true
			if i == 0:
				keep_clear[inside + Vector2i(-wanted[i]["side"].y, wanted[i]["side"].x)] = true
	var placement := layout._choose_stair_placement(hash([plan.seed_value, core["id"], "stair"]), keep_clear)
	layout._build_stair(placement, index, count, level, core["designation"])

	var well: Dictionary = placement["cells"]
	for z in range(3, size.y - 1, HALL_FIXTURE_SPACING):
		for x in range(3, size.x - 1, HALL_FIXTURE_SPACING):
			if not well.has(Vector2i(x, z)) and not well.has(Vector2i(x - 1, z - 1)):
				layout.fixtures.append({"position": layout._metres(Vector2(x, z)), "energy": 0.9})
	layout._apply_exits(plan.exits_for(core, level))
	return layout


## Canonical frame to the core: rotation by quarter turns, then shifted so the well's corner is
## at `origin` (metres). Yaw of the matching node rotation is -quarter_turns * 90 degrees.
static func _stair_rotate(point: Vector2, quarter_turns: int) -> Vector2:
	match quarter_turns:
		1:
			return Vector2(-point.y, point.x)
		2:
			return Vector2(-point.x, -point.y)
		3:
			return Vector2(point.y, -point.x)
	return point


func _stair_point(placement: Dictionary, canonical: Vector2) -> Vector2:
	var turns: int = placement["turns"]
	var low := Vector2(INF, INF)
	for corner in [Vector2.ZERO, Vector2(STAIR_WELL.x, 0.0), Vector2(0.0, STAIR_WELL.y), STAIR_WELL]:
		low = low.min(_stair_rotate(corner, turns))
	return placement["origin"] + _stair_rotate(canonical, turns) - low


func _stair_cell(placement: Dictionary, canonical: Vector2) -> Vector2i:
	var point := _stair_point(placement, canonical)
	return Vector2i(floori(point.x / cell_size), floori(point.y / cell_size))


## Every placement of the well inside the core with its half landing against a wall of the core,
## its near end opening onto the lobby, and no cell to be kept clear inside it. One is chosen.
func _choose_stair_placement(seed_value: int, keep_clear: Dictionary) -> Dictionary:
	var candidates: Array[Dictionary] = []
	for turns in 4:
		var footprint := Vector2i(2, 4) if turns % 2 == 0 else Vector2i(4, 2)
		for z in range(1, size.y - 1 - footprint.y + 1):
			for x in range(1, size.x - 1 - footprint.x + 1):
				var placement := {"turns": turns, "origin": Vector2(x, z) * cell_size}
				var cells := {}
				for i in 2:
					for j in 4:
						cells[_stair_cell(placement, Vector2(0.625 + 1.25 * i, 0.625 + 1.25 * j))] = true
				var outward := Vector2i(_stair_rotate(Vector2(0, -1), turns).round())
				var valid := true
				for i in 2:
					var landing := _stair_cell(placement, Vector2(0.625 + 1.25 * i, 0.625))
					var beyond := landing + outward
					var near := _stair_cell(placement, Vector2(0.625 + 1.25 * i, 5.625))
					var near_interior := near.x >= 1 and near.y >= 1 and near.x <= size.x - 2 and near.y <= size.y - 2
					var against_wall := beyond.x == 0 or beyond.y == 0 or beyond.x == size.x - 1 or beyond.y == size.y - 1
					if not against_wall or not near_interior or keep_clear.has(near):
						valid = false
				for cell: Vector2i in cells:
					if keep_clear.has(cell):
						valid = false
				if valid:
					placement["cells"] = cells
					candidates.append(placement)
	var chooser := RandomNumberGenerator.new()
	chooser.seed = seed_value
	return candidates[chooser.randi_range(0, candidates.size() - 1)]


func _build_stair(placement: Dictionary, index: int, count: int, level: int, designation: String) -> void:
	var well: Dictionary = placement["cells"]
	var top := index == count - 1
	if index > 0:
		open_below = well.duplicate()
	if not top:
		open_above = well.duplicate()
	var yaw: float = -placement["turns"] * PI / 2.0
	var at := func(canonical: Vector2, height: float) -> Vector3:
		var point := _stair_point(placement, canonical)
		return Vector3(point.x, height, point.y)
	var along := func(canonical: Vector2) -> Vector3:
		var direction := _stair_rotate(canonical, placement["turns"])
		return Vector3(direction.x, 0.0, direction.y)
	var half := BuildingPlan.STOREY_HEIGHT * 0.5
	var concrete := Color(0.5, 0.5, 0.48)
	var height := wall_height

	if not top:
		flights.append({"start": at.call(Vector2(0.625, STAIR_WELL.y), 0.0), "direction": along.call(Vector2(0, -1)),
			"base": 0.0, "rise": half, "run": STAIR_RUN, "width": STAIR_LANE, "risers": STAIR_RISERS_PER_FLIGHT})
		flights.append({"start": at.call(Vector2(1.875, STAIR_LANDING), 0.0), "direction": along.call(Vector2(0, 1)),
			"base": half, "rise": half, "run": STAIR_RUN, "width": STAIR_LANE, "risers": STAIR_RISERS_PER_FLIGHT})
		solids.append({"centre": at.call(Vector2(1.25, STAIR_LANDING * 0.5), half - 0.125),
			"size": Vector3(STAIR_WELL.x, 0.25, STAIR_LANDING), "yaw": yaw, "colour": concrete})
	# Walls on the well's long sides and down its middle, so the hole is entered only at the near end.
	for x in [0.0, STAIR_WELL.x]:
		solids.append({"centre": at.call(Vector2(x, STAIR_WELL.y * 0.5), height * 0.5),
			"size": Vector3(0.1, height, STAIR_WELL.y), "yaw": yaw, "colour": wall_colour})
	solids.append({"centre": at.call(Vector2(STAIR_LANE, STAIR_LANDING + STAIR_RUN * 0.5), height * 0.5),
		"size": Vector3(0.1, height, STAIR_RUN), "yaw": yaw, "colour": wall_colour})
	if top:
		# At the top the flight below ends in lane B; lane A is a drop, so it is railed off.
		solids.append({"centre": at.call(Vector2(0.625, STAIR_WELL.y - 0.05), 0.55),
			"size": Vector3(STAIR_LANE, 1.1, 0.1), "yaw": yaw, "colour": Color(0.75, 0.6, 0.1)})
	# Lamps: over the half landing, and on the outer wall halfway up each flight.
	if not top:
		wall_lamps.append({"position": at.call(Vector2(STAIR_LANE, 0.0), half + 2.0), "yaw": yaw, "energy": 0.7})
		wall_lamps.append({"position": at.call(Vector2(0.05, STAIR_LANDING + STAIR_RUN * 0.5), half * 0.5 + 1.9),
			"yaw": yaw + PI / 2.0, "energy": 0.5})
		wall_lamps.append({"position": at.call(Vector2(STAIR_WELL.x - 0.05, STAIR_LANDING + STAIR_RUN * 0.5), half * 1.5 + 1.9),
			"yaw": yaw - PI / 2.0, "energy": 0.5})

	# The level sign, on a board at eye height on the outside of the well, on whichever long
	# side faces the lobby, beside the foot of the stair.
	for side in [[-0.625, -0.06, -PI / 2.0], [STAIR_WELL.x + 0.625, STAIR_WELL.x + 0.06, PI / 2.0]]:
		var beside := _stair_cell(placement, Vector2(side[0], STAIR_WELL.y - 0.625))
		var interior := beside.x >= 1 and beside.y >= 1 and beside.x <= size.x - 2 and beside.y <= size.y - 2
		if interior and not well.has(beside):
			signs.append({"text": "LEVEL %d\n%s" % [level, designation], "position": at.call(Vector2(side[1], STAIR_WELL.y - 0.9), 1.65),
				"yaw": yaw + side[2], "glyph_height": 0.16, "ink": Color(0.92, 0.8, 0.2), "background": Color(0.1, 0.1, 0.1), "board": true})
			break


# ---------------------------------------------------------------------------
# Service tunnel (docs/area_design.md section 7)
# ---------------------------------------------------------------------------
#
# The corridor follows the plan's centre line, one cell wide between wall cells. Along its
# straight lengths it carries a cable tray with cables high on one wall and a pipe low on the
# other; caged lamps on the walls at long intervals, with dark stretches between; chainage
# (distance along the tunnel, in metres) painted on the wall; and its designation on a board
# at each end.

const TUNNEL_CEILING := 2.2
const TUNNEL_LAMP_SPACING := 6
const TUNNEL_CHAINAGE_SPACING := 8


static func generate_tunnel(plan: BuildingPlan, tunnel: Dictionary) -> AreaLayout:
	var layout := AreaLayout.new()
	var origin: Vector2i = tunnel["footprint"].position
	layout._begin(hash([plan.seed_value, tunnel["id"]]), tunnel["footprint"].size)
	layout.ceiling_height = TUNNEL_CEILING
	layout.ceiling_colour = Color(0.46, 0.46, 0.44)
	layout.ceiling_tile_size = 0.0
	layout.floor_colour = Color(0.4, 0.4, 0.38)
	layout.floor_tile_size = 1.25
	layout.wall_colour = Color(0.5, 0.5, 0.48)
	var path: Array[Vector2i] = []
	for cell: Vector2i in tunnel["path"]:
		path.append(cell - origin)
	for i in range(1, path.size() - 1):
		layout._open_cells(path[i], path[i])
	layout._apply_exits(plan.exits_for(tunnel, tunnel["level"]))
	layout._fit_tunnel(path, tunnel["designation"])
	return layout


func _fit_tunnel(path: Array[Vector2i], designation: String) -> void:
	var tray := Color(0.62, 0.62, 0.6)
	var cable := Color(0.12, 0.12, 0.13)
	var pipe := Color(0.28, 0.34, 0.3)
	var paint := Color(0.86, 0.86, 0.8)
	var half := cell_size * 0.5
	var straight_index := 0
	for i in range(1, path.size() - 1):
		var axis := path[i + 1] - path[i]
		if path[i] - path[i - 1] != axis:
			continue
		var perp := Vector2i(-axis.y, axis.x)
		var centre := _metres(Vector2(path[i]) + Vector2(0.5, 0.5))
		var along := Vector3(axis.x, 0.0, axis.y)
		var out := Vector3(perp.x, 0.0, perp.y)
		var yaw := atan2(along.x, along.z)
		# Keep the ends clear: the doorways, and the breaker box beside the first.
		if i >= 3 and i <= path.size() - 4:
			solids.append({"centre": centre + out * (half - 0.17) + Vector3.UP * 2.0, "size": Vector3(0.3, 0.04, cell_size), "yaw": yaw, "colour": tray})
			solids.append({"centre": centre + out * (half - 0.17) + Vector3.UP * 2.05, "size": Vector3(0.22, 0.06, cell_size), "yaw": yaw, "colour": cable})
			solids.append({"centre": centre - out * (half - 0.08) + Vector3.UP * 0.3, "size": Vector3(0.12, 0.12, cell_size), "yaw": yaw, "colour": pipe})
			if straight_index % TUNNEL_LAMP_SPACING == 0:
				wall_lamps.append({"position": centre - out * (half - 0.01) + Vector3.UP * 1.85, "yaw": atan2(out.x, out.z), "energy": 0.6})
			if straight_index % TUNNEL_CHAINAGE_SPACING == 4:
				signs.append({"text": "%03d" % roundi(i * cell_size), "position": centre + out * (half - 0.01) + Vector3.UP * 1.2,
					"yaw": atan2(-out.x, -out.z), "glyph_height": 0.12, "ink": paint, "background": Color(0, 0, 0, 0)})
			straight_index += 1
	# The designation on a board just inside each end.
	for index in [2, path.size() - 3]:
		if index < 1 or index >= path.size() - 1:
			continue
		var axis := path[index + 1] - path[index] if index + 1 < path.size() else path[index] - path[index - 1]
		var perp := Vector2i(-axis.y, axis.x)
		var out := Vector3(perp.x, 0.0, perp.y)
		if is_open(path[index] + perp):
			out = -out
		signs.append({"text": designation, "position": _metres(Vector2(path[index]) + Vector2(0.5, 0.5)) + out * (half - 0.03) + Vector3.UP * 1.65,
			"yaw": atan2(-out.x, -out.z), "glyph_height": 0.14, "ink": Color(0.92, 0.8, 0.2), "background": Color(0.1, 0.1, 0.1), "board": true})


# ---------------------------------------------------------------------------
# Storage set (docs/area_design.md section 2)
# ---------------------------------------------------------------------------
#
# Halls stand in columns along the long axis of the set, with a junction across the whole set
# at each end of every row of halls. In cells, along the long axis:
#
#   border wall | junction (4) | wall | hall (50) | wall | junction (4) | ... | border wall
#
# and across it: border wall, a gap of 2, then each column (a hall 8 wide followed by a gap of 2),
# then the border wall. A hall opens into the junction at each end through its aisle, 4 cells
# wide, so a column of halls is one long sightline. Storage terminals stand along both side
# walls, 20 a side at 3 m, numbered on through the halls of the set.

const STORAGE_HALL_LENGTH := 50
const STORAGE_HALL_WIDTH := 8
const STORAGE_AISLE := 4
const STORAGE_JUNCTION := 4
const STORAGE_GAP := 2
const STORAGE_ROW_PITCH := STORAGE_JUNCTION + STORAGE_HALL_LENGTH + 2
const STORAGE_TERMINALS_PER_SIDE := 20
const STORAGE_TERMINAL_PITCH := 3.0
## Distance from the side wall to a storage terminal's origin, the middle of its desk.
const STORAGE_TERMINAL_SETBACK := 0.45
const STORAGE_CEILING := 3.0
## Added to the building's 0.012, for about 0.04: the view ends at roughly 80 to 100 m.
const STORAGE_FOG_DENSITY := 0.028
const STORAGE_LIGHT_FADE := 85.0
const STORAGE_FIXTURE_SPACING := 5

## Each storage terminal: { "position": Vector3, "yaw": float (its screen faces local +Z),
## "number": int, "hall": int }.
var storage_terminals: Array[Dictionary] = []


## Size of a storage set with the given grid of halls: across the halls in x, along them in y.
static func storage_set_size(columns: int, rows: int) -> Vector2i:
	return Vector2i(2 + STORAGE_GAP + columns * (STORAGE_HALL_WIDTH + STORAGE_GAP),
		2 + STORAGE_JUNCTION + rows * STORAGE_ROW_PITCH)


## Cells along one wall of a storage set, counted from its corner, where a doorway may open. A
## short wall is the end of a junction along its whole length; a long wall only at the ends of the
## junctions, on their two middle cells, so the breaker box beside the doorway stands in the
## junction too.
static func storage_doorway_cells(area_size: Vector2i, wall_runs_along_x: bool) -> Array:
	var length := area_size.x if wall_runs_along_x else area_size.y
	if length < maxi(area_size.x, area_size.y):
		return range(1, length - 1)
	var result := []
	for start in range(1, length - STORAGE_JUNCTION, STORAGE_ROW_PITCH):
		result.append_array([start + 1, start + 2])
	return result


static func generate_storage_set(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area_size)
	layout.ceiling_height = STORAGE_CEILING
	layout.floor_colour = Color(0.36, 0.37, 0.38)
	layout.floor_tile_size = 0.6
	layout.fog_density = STORAGE_FOG_DENSITY
	layout.light_fade_distance = STORAGE_LIGHT_FADE
	layout._carve_storage_set()
	layout._apply_exits(wanted)
	return layout


func _carve_storage_set() -> void:
	var along_z := size.y > size.x
	var length := maxi(size.x, size.y)
	var breadth := mini(size.x, size.y)
	var columns := (breadth - 2 - STORAGE_GAP) / (STORAGE_HALL_WIDTH + STORAGE_GAP)
	var rows := (length - 2 - STORAGE_JUNCTION) / STORAGE_ROW_PITCH
	var to_cell := func(along: int, across: int) -> Vector2i:
		return Vector2i(across, along) if along_z else Vector2i(along, across)
	var to_point := func(along: float, across: float) -> Vector3:
		return Vector3(across, 0.0, along) if along_z else Vector3(along, 0.0, across)
	var open_block := func(along: int, across: int, along_count: int, across_count: int) -> Rect2i:
		var a: Vector2i = to_cell.call(along, across)
		var b: Vector2i = to_cell.call(along + along_count - 1, across + across_count - 1)
		_open_cells(a, b)
		return Rect2i(a.min(b), (b - a).abs() + Vector2i.ONE)
	var yaw_of := func(direction: Vector3) -> float:
		return atan2(direction.x, direction.z)
	var s := cell_size
	var along_direction: Vector3 = to_point.call(1.0, 0.0)
	var across_direction: Vector3 = to_point.call(0.0, 1.0)
	var plate := {"glyph_height": 0.1, "ink": Color(0.92, 0.8, 0.2), "background": Color(0.1, 0.1, 0.1), "board": true}
	var per_hall := 2 * STORAGE_TERMINALS_PER_SIDE

	for row in rows + 1:
		var start := 1 + row * STORAGE_ROW_PITCH
		room_cells.append(open_block.call(start, 1, STORAGE_JUNCTION, breadth - 2))
		for across in range(3, breadth - 2, STORAGE_FIXTURE_SPACING):
			fixtures.append({"position": to_point.call((start + STORAGE_JUNCTION * 0.5) * s, (across + 0.5) * s), "energy": 0.8})

	for row in rows:
		var hall_start := 2 + STORAGE_JUNCTION + row * STORAGE_ROW_PITCH
		for column in columns:
			var hall := row * columns + column + 1
			var side_start := 1 + STORAGE_GAP + column * (STORAGE_HALL_WIDTH + STORAGE_GAP)
			room_cells.append(open_block.call(hall_start, side_start, STORAGE_HALL_LENGTH, STORAGE_HALL_WIDTH))
			var aisle_start := side_start + (STORAGE_HALL_WIDTH - STORAGE_AISLE) / 2
			for end in [hall_start - 1, hall_start + STORAGE_HALL_LENGTH]:
				open_block.call(end, aisle_start, 1, STORAGE_AISLE)
			var middle := (side_start + STORAGE_HALL_WIDTH * 0.5) * s
			for along in range(hall_start + 2, hall_start + STORAGE_HALL_LENGTH, STORAGE_FIXTURE_SPACING):
				fixtures.append({"position": to_point.call((along + 0.5) * s, middle), "energy": 1.0})

			# Now and then a terminal or two is missing: the only landmarks in the halls.
			var missing := {}
			if _rng.randf() < 0.5:
				for i in _rng.randi_range(1, 2):
					missing[_rng.randi_range(0, per_hall - 1)] = true
			var first_number := (hall - 1) * per_hall + 1
			var end_margin := (STORAGE_HALL_LENGTH * s - STORAGE_TERMINALS_PER_SIDE * STORAGE_TERMINAL_PITCH) * 0.5
			for index in per_hall:
				if missing.has(index):
					continue
				var far_side := index >= STORAGE_TERMINALS_PER_SIDE
				var along := hall_start * s + end_margin + STORAGE_TERMINAL_PITCH * (index % STORAGE_TERMINALS_PER_SIDE + 0.5)
				var across := (side_start + STORAGE_HALL_WIDTH) * s - STORAGE_TERMINAL_SETBACK if far_side else side_start * s + STORAGE_TERMINAL_SETBACK
				var facing: Vector3 = -across_direction if far_side else across_direction
				var position: Vector3 = to_point.call(along, across)
				storage_terminals.append({"position": position, "yaw": yaw_of.call(facing), "number": first_number + index, "hall": hall})
				# Its number, on a label on the front of the desk.
				signs.append({"text": "%04d" % (first_number + index), "position": position + facing * 0.352 + Vector3.UP * 0.62,
					"yaw": yaw_of.call(facing), "glyph_height": 0.07, "ink": Color(0.08, 0.08, 0.08), "background": Color(0.86, 0.85, 0.8)})

			# On the wall beside the aisle at each end: the hall's number inside, and on the junction
			# side its number and the terminals it holds.
			var stub := (side_start + 1) * s
			for end in [[hall_start * s, 1.0], [(hall_start + STORAGE_HALL_LENGTH) * s, -1.0]]:
				var face: Vector3 = to_point.call(end[0], stub)
				var inward: Vector3 = along_direction * end[1]
				signs.append(plate.merged({"text": "HALL %d" % hall, "position": face + inward * 0.035 + Vector3.UP * 2.0,
					"yaw": yaw_of.call(inward)}))
				signs.append(plate.merged({"text": "HALL %d\nTERMINALS %04d-%04d" % [hall, first_number, first_number + per_hall - 1],
					"position": face - inward * (s + 0.035) + Vector3.UP * 1.8, "yaw": yaw_of.call(-inward)}))
