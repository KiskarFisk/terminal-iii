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
const CELL_SIZE := 1.25
var cell_size := CELL_SIZE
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
# Every kind has a layout of its own
# (docs/area_design.md).

const OFFICE_CEILING := 2.4
const HALL_FIXTURE_SPACING := 4

## Door cells: Vector2i -> outward side. Their outer face is the doorway, so no wall is built there.
var door_cells := {}
## Whether the area holds the base terminal (and so the player's start).
var has_terminal := false
## Whether the area has a breaker box beside its first doorway. The plant room has none: it is
## on the station supply, always powered.
var has_breaker := true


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
		"goods_lift":
			layout = generate_goods_lift(plan, area, level)
		"service_tunnel":
			layout = generate_tunnel(plan, area)
		"storage_set":
			var sets := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "storage_set")
			layout = generate_storage_set(seed_value, size, exits_wanted, 1000 * sets.find(area))
		"plant_room":
			layout = generate_plant_room(seed_value, plan, area, exits_wanted)
		"climate_plant":
			layout = generate_climate_plant(seed_value, size, exits_wanted)
		"fire_suppression":
			layout = generate_fire_suppression(seed_value, plan, area, exits_wanted)
		"transmission_room":
			layout = generate_transmission_room(seed_value, size, exits_wanted)
		"index_room":
			layout = generate_index_room(seed_value, size, exits_wanted)
		"cable_vault":
			layout = generate_cable_vault(seed_value, size, exits_wanted)
		"media_vault":
			layout = generate_media_vault(seed_value, size, exits_wanted)
		"battery_room":
			layout = generate_battery_room(seed_value, plan, area, exits_wanted)
		"media_handling":
			layout = generate_media_handling(seed_value, size, exits_wanted)
		"maintenance_workshop":
			layout = generate_maintenance_workshop(seed_value, size, exits_wanted)
		"staff_facilities":
			layout = generate_staff_facilities(seed_value, size, exits_wanted)
		"sector_gate":
			layout = generate_sector_gate(seed_value, plan, area, exits_wanted)
		_:
			push_error("AreaLayout: no layout for kind %s" % area["kind"])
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


## Office corridors (docs/area_design.md section 3.2), in one of three layouts chosen by the seed:
## double-loaded, comb or open-plan. ponytail: the fourth, a ring round a core, needs the plan to
## put a stair core inside the area; it waits on that.
static func generate_offices(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area_size)
	layout.ceiling_height = OFFICE_CEILING
	layout.floor_colour = Color(0.33, 0.32, 0.36)
	layout.floor_tile_size = 0.5
	layout.office_layout = ["double_loaded", "comb", "open_plan"][layout._rng.randi_range(0, 2)]
	match layout.office_layout:
		"double_loaded":
			layout._carve_offices()
		"comb":
			layout._carve_comb()
		"open_plan":
			layout._carve_open_plan()
	layout._apply_exits(wanted)
	layout._place_application_terminals()
	if layout.office_layout == "open_plan":
		layout._furnish_open_plan()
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
			var back: int = first if opening_row > last else last
			var toward := 1 if opening_row > last else -1
			_offices.append({"cell": to_cell.call(along + 1, back), "facing": Vector2(to_cell.call(0, toward)) if across_x else Vector2(toward, 0)})
			var centre := (Vector2(from) + Vector2(to) + Vector2.ONE) * 0.5
			fixtures.append({"position": _metres(centre), "energy": 0.7})
			along += 4


## Office comb: a main corridor two cells wide along one long wall, and dead-end branch corridors
## off it across the area, each lined on both sides with offices three cells square behind a
## one-cell opening. A branch with its two rows of offices takes eleven cells of the length.
## Which of the office layouts was chosen (for office corridors only).
var office_layout := ""

const COMB_MODULE := 11


func _carve_comb() -> void:
	var frame := _mirrored_frame()
	var length: int = frame["length"]
	var breadth: int = frame["breadth"]
	var cell: Callable = frame["cell"]
	var modules := (length - 1) / COMB_MODULE
	var first := 1 + (length - 1 - modules * COMB_MODULE) / 2
	_open_cells(cell.call(1, 1), cell.call(length - 2, 2))
	room_cells.append(_rect_between(cell.call(1, 1), cell.call(length - 2, 2)))
	var lefts := range(4, breadth - 3, 4)
	for module in modules:
		var m := first + module * COMB_MODULE
		_open_cells(cell.call(m + 4, 3), cell.call(m + 5, lefts.back() + 2))
		for left: int in lefts:
			# [first row of the office, its opening's row, its back row]
			for office: Array in [[m, m + 3, m], [m + 7, m + 6, m + 9]]:
				var from: Vector2i = cell.call(office[0], left)
				var to: Vector2i = cell.call(office[0] + 2, left + 2)
				_open_cells(from, to)
				_open_cells(cell.call(office[1], left + 1), cell.call(office[1], left + 1))
				room_cells.append(_rect_between(from, to))
				var back: Vector2i = cell.call(office[2], left + 1)
				var toward: Vector2i = cell.call(office[2] + signi(office[1] - office[2]), left + 1)
				_offices.append({"cell": back, "facing": Vector2(toward - back)})
	_fixture_grid(0.75)


## Open-plan office floor: one large room of desk bays divided by partitions 1.2 m high, which the
## player sees over but cannot pass. Pods of two rows of bays back to back run along the area,
## with aisles two cells wide between them, along the long walls and across both ends; each bay
## is three cells square and opens onto its aisle.
const PARTITION_HEIGHT := 1.2
const PARTITION_THICKNESS := 0.05


func _carve_open_plan() -> void:
	var frame := _mirrored_frame()
	var length: int = frame["length"]
	var breadth: int = frame["breadth"]
	var cell: Callable = frame["cell"]
	var s := cell_size
	_open_cells(cell.call(1, 1), cell.call(length - 2, breadth - 2))
	room_cells.append(_rect_between(cell.call(1, 1), cell.call(length - 2, breadth - 2)))
	var pods := (breadth - 4) / 8
	var pod_first := 3 + (breadth - 4 - pods * 8) / 2
	var bays := (length - 6) / 3
	var bay_first := 3 + (length - 6 - bays * 3) / 2
	var grey := Color(0.5, 0.5, 0.52)
	var partition := func(along_from: float, across_from: float, along_to: float, across_to: float) -> void:
		var size_along := maxf(along_to - along_from, PARTITION_THICKNESS)
		var size_across := maxf(across_to - across_from, PARTITION_THICKNESS)
		solids.append({"centre": _at((along_from + along_to) * 0.5, (across_from + across_to) * 0.5, PARTITION_HEIGHT * 0.5),
			"size": Vector3(size_across, PARTITION_HEIGHT, size_along), "yaw": _lengthwise(), "colour": grey})
	for pod in pods:
		var p := pod_first + pod * 8
		var along_from := bay_first * s
		var along_to := (bay_first + bays * 3) * s
		# The spine between the two rows, and a divider at either side of every bay.
		partition.call(along_from, (p + 3) * s, along_to, (p + 3) * s)
		for bay in bays + 1:
			var along := (bay_first + bay * 3) * s
			partition.call(along, p * s, along, (p + 6) * s)
		for bay in bays:
			var middle := bay_first + bay * 3 + 1
			# Each row's back cell, against the spine, facing out to its aisle.
			for row: Array in [[p + 2, p + 1], [p + 3, p + 4]]:
				var back: Vector2i = cell.call(middle, row[0])
				_offices.append({"cell": back, "facing": Vector2(cell.call(middle, row[1]) - back)})
	_fixture_grid(0.75)


## A desk against the back of every bay without an application terminal.
func _furnish_open_plan() -> void:
	var taken := props.map(func(p: Dictionary) -> Vector3: return p["position"])
	for office: Dictionary in _offices:
		var facing: Vector2 = office["facing"]
		var at := (Vector2(office["cell"]) + Vector2(0.5, 0.5) - facing * 0.5) * cell_size + facing * 0.45
		var position := Vector3(at.x, 0.0, at.y)
		if not taken.has(position):
			props.append({"kind": "desk", "position": position, "yaw": atan2(facing.x, facing.y)})


static func _rect_between(a: Vector2i, b: Vector2i) -> Rect2i:
	return Rect2i(a.min(b), (a - b).abs() + Vector2i.ONE)


## Application terminals (design specification section 4.2): two offices of each office corridor
## hold one, against the office's back wall facing its opening, clear of the doorways. Which program
## each runs is the archive's to say.
const APPLICATION_TERMINALS := 2

## Each office: {"cell": its middle cell against the back wall, "facing": towards the corridor}.
var _offices: Array[Dictionary] = []


func _place_application_terminals() -> void:
	var clear := _exit_clearance()
	var candidates := _offices.filter(func(o: Dictionary) -> bool: return not clear.has(o["cell"]))
	for i in range(candidates.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var swap: Dictionary = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = swap
	for office: Dictionary in candidates.slice(0, APPLICATION_TERMINALS):
		var facing: Vector2 = office["facing"]
		var at := (Vector2(office["cell"]) + Vector2(0.5, 0.5) - facing * 0.5) * cell_size + facing * 0.45
		props.append({"kind": "terminal", "designation": "APPLICATION TERMINAL", "position": Vector3(at.x, 0.0, at.y),
			"yaw": atan2(facing.x, facing.y), "lines": ["APPLICATION TERMINAL", "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""]})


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
## Doors between rooms of one area: { "position" (centre, on the floor), "yaw" (local Z through the
## door), "interlock": index of the plan doorway it is interlocked with, or -1 }.
var inner_doors: Array[Dictionary] = []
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

	# The stair and the lifts are placed the same way on every level, from the core alone.
	var placements := core_placements(plan, core)
	var placement: Dictionary = placements["stair"]
	for lift: Dictionary in placements["lifts"]:
		for cell in _rect_cells(lift["cells"]):
			layout._lift_cells[cell] = true
	layout._build_stair(placement, index, count, level, core["designation"])
	layout._build_lift_shafts(placements["lifts"], index, count, level)

	var well: Dictionary = placement["cells"]
	for z in range(3, size.y - 1, HALL_FIXTURE_SPACING):
		for x in range(3, size.x - 1, HALL_FIXTURE_SPACING):
			var corner_cells := [Vector2i(x, z), Vector2i(x - 1, z - 1)]
			if not corner_cells.any(func(c: Vector2i) -> bool: return well.has(c) or layout._lift_cells.has(c)):
				layout.fixtures.append({"position": layout._metres(Vector2(x, z)), "energy": 0.9})
	layout._apply_exits(plan.exits_for(core, level))
	return layout


## A goods lift (docs/area_design.md section 6.4): a shaft of 4 x 4 cells (5 m square) in the
## middle of its area, a lobby two cells wide round it, and the landing opening, closed by the
## lift's own gate, on one side, the same on every level. It stops where it has a doorway.
const GOODS_LIFT_OPENING := Vector2(3.0, 2.5)


static func goods_shaft(plan: BuildingPlan, area: Dictionary) -> Dictionary:
	var stops: Array[int] = []
	for level in range(area["level"], area["level"] + area["levels"]):
		if not plan.exits_for(area, level).is_empty():
			stops.append(level)
	var front: Vector2i = DIRECTIONS[absi(hash([plan.seed_value, area["id"], "gate"])) % 4]
	return {"cells": Rect2i(Vector2i(3, 3), Vector2i(4, 4)), "front": front, "stops": stops, "opening": GOODS_LIFT_OPENING}


static func generate_goods_lift(plan: BuildingPlan, area: Dictionary, level: int) -> AreaLayout:
	var layout := AreaLayout.new()
	var size: Vector2i = area["footprint"].size
	layout._begin(hash([plan.seed_value, area["id"], level]), size)
	var index: int = level - area["level"]
	var count: int = area["levels"]
	layout.ceiling_height = BuildingPlan.STOREY_HEIGHT - SLAB
	layout.ceiling_colour = Color(0.5, 0.5, 0.48)
	layout.ceiling_tile_size = 0.0
	layout.wall_height = layout.ceiling_height if index == count - 1 else BuildingPlan.STOREY_HEIGHT
	layout.floor_colour = Color(0.45, 0.45, 0.43)
	layout.floor_tile_size = 1.25
	layout.wall_colour = Color(0.55, 0.55, 0.53)
	layout.has_breaker = false
	layout._open_cells(Vector2i(1, 1), size - Vector2i(2, 2))
	layout.room_cells.append(Rect2i(Vector2i.ONE, size - Vector2i(2, 2)))
	var shaft := goods_shaft(plan, area)
	for cell in _rect_cells(shaft["cells"]):
		layout._lift_cells[cell] = true
	layout._build_lift_shafts([shaft], index, count, level)
	for z in range(2, size.y - 1, HALL_FIXTURE_SPACING):
		for x in range(2, size.x - 1, HALL_FIXTURE_SPACING):
			if not layout._lift_cells.has(Vector2i(x, z)) and not layout._lift_cells.has(Vector2i(x - 1, z - 1)):
				layout.fixtures.append({"position": layout._metres(Vector2(x, z)), "energy": 0.9})
	if shaft["stops"].has(level):
		var front: Vector2i = shaft["front"]
		var at := (Vector2(shaft["cells"].get_center()) + Vector2(front) * 2.0) * layout.cell_size + Vector2(front) * 0.06
		var level_name := "PLANT LEVEL" if level == BuildingPlan.PLANT_LEVEL else "LEVEL %d" % level
		layout.signs.append({"text": "%s\n%s" % [level_name, area["designation"]], "position": Vector3(at.x, GOODS_LIFT_OPENING.y + 0.75, at.y),
			"yaw": atan2(front.x, front.y), "glyph_height": 0.16, "ink": Color(0.92, 0.8, 0.2), "background": Color(0.1, 0.1, 0.1), "board": true})
	layout._apply_exits(plan.exits_for(area, level))
	return layout


## Lifts (docs/area_design.md section 6.4). Some cores hold one or two lifts beside the stair:
## each a shaft of 2 x 2 cells with its back against a wall of the core and its doors facing the
## lobby, rising through every level of the core. A lift stops at the core's lowest and highest
## levels, and at each level between at a chance, but only where the core has a doorway; elsewhere
## its shaft front is a blank wall.
const LIFT_CHANCE := 0.5
const LIFT_PAIR_CHANCE := 0.3
const LIFT_STOP_CHANCE := 0.7
## Width and height of the landing opening in the shaft front.
const LIFT_OPENING := Vector2(1.1, 2.2)

## Cells of the lift shafts on this level of a core.
var _lift_cells := {}


## The keep-clear cells of a core (inside every doorway on every level, and beside the first
## doorway for the breaker box), its stair placement, and its lifts:
## {"stair": placement, "lifts": [{"cells": Rect2i, "front": Vector2i, "stops": [levels]}]}.
static func core_placements(plan: BuildingPlan, core: Dictionary) -> Dictionary:
	var layout := AreaLayout.new()
	layout._begin(0, core["footprint"].size)
	var count: int = core["levels"]
	var keep_clear := {}
	for core_level in range(core["level"], core["level"] + count):
		var wanted := plan.exits_for(core, core_level)
		for i in wanted.size():
			var inside: Vector2i = wanted[i]["cell"] - wanted[i]["side"]
			keep_clear[inside] = true
			if i == 0:
				keep_clear[inside + Vector2i(-wanted[i]["side"].y, wanted[i]["side"].x)] = true
	var stair := layout._choose_stair_placement(hash([plan.seed_value, core["id"], "stair"]), keep_clear)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.seed_value, core["id"], "lifts"])
	var lifts: Array[Dictionary] = []
	if count < 2 or rng.randf() >= LIFT_CHANCE:
		return {"stair": stair, "lifts": lifts}
	# The cells before the near end of the stair stay clear, two deep, as the way onto it.
	var blocked: Dictionary = stair["cells"].duplicate()
	for cell in keep_clear:
		blocked[cell] = true
	for i in 2:
		for j in 2:
			blocked[layout._stair_cell(stair, Vector2(0.625 + 1.25 * i, 5.625 + 1.25 * j))] = true
	var pair := rng.randf() < LIFT_PAIR_CHANCE
	var candidates := layout._lift_candidates(4 if pair else 2, blocked, stair["cells"])
	if candidates.is_empty() and pair:
		pair = false
		candidates = layout._lift_candidates(2, blocked, stair["cells"])
	if candidates.is_empty():
		return {"stair": stair, "lifts": lifts}
	var group: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
	var along := Vector2i(absi(group["front"].y), absi(group["front"].x))
	for k in (2 if pair else 1):
		var stops: Array[int] = []
		# Only where the core has a lobby: never at a level it passes without a doorway.
		for stop_level in range(core["level"], core["level"] + count):
			var chosen: bool = stop_level == core["level"] or stop_level == core["level"] + count - 1 or rng.randf() < LIFT_STOP_CHANCE
			if chosen and not plan.exits_for(core, stop_level).is_empty():
				stops.append(stop_level)
		if stops.size() < 2:
			continue
		lifts.append({"cells": Rect2i(group["cells"].position + along * 2 * k, Vector2i(2, 2)), "front": group["front"], "stops": stops})
	return {"stair": stair, "lifts": lifts}


## Every place for a group of shafts `width` cells along a wall of the core and two deep, its back
## against the wall, clear of the blocked cells, with a lobby row before it clear of the stair well.
func _lift_candidates(width: int, blocked: Dictionary, well: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var interior := Rect2i(Vector2i.ONE, size - Vector2i(2, 2))
	for front: Vector2i in DIRECTIONS:
		var extent := Vector2i(width, 2) if front.y != 0 else Vector2i(2, width)
		for z in range(1, size.y - 1 - extent.y + 1):
			for x in range(1, size.x - 1 - extent.x + 1):
				var rect := Rect2i(Vector2i(x, z), extent)
				var against_wall := (front == Vector2i(0, 1) and z == 1) or (front == Vector2i(0, -1) and rect.end.y == size.y - 1) \
					or (front == Vector2i(1, 0) and x == 1) or (front == Vector2i(-1, 0) and rect.end.x == size.x - 1)
				if not against_wall or _rect_cells(rect).any(func(c: Vector2i) -> bool: return blocked.has(c)):
					continue
				if _lobby_row(rect, front).all(func(c: Vector2i) -> bool: return interior.has_point(c) and not well.has(c)):
					result.append({"cells": rect, "front": front})
	return result


## The row of cells just before the front of a shaft group.
static func _lobby_row(rect: Rect2i, front: Vector2i) -> Array[Vector2i]:
	var row: Array[Vector2i] = []
	for cell in _rect_cells(rect):
		if not rect.has_point(cell + front):
			row.append(cell + front)
	return row


static func _rect_cells(rect: Rect2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			cells.append(Vector2i(x, z))
	return cells


## The shafts on this level: no floor (but in the pit, on the lowest level) and no ceiling (but at
## the top), walled off from the lobby and from each other; on a level where a lift stops, its
## front has the landing opening, where the lift's own doors stand.
func _build_lift_shafts(lifts: Array, index: int, count: int, level: int) -> void:
	var s := cell_size
	var height := wall_height
	var interior := Rect2i(Vector2i.ONE, size - Vector2i(2, 2))
	for lift: Dictionary in lifts:
		var rect: Rect2i = lift["cells"]
		var front: Vector2i = lift["front"]
		for cell in _rect_cells(rect):
			if index > 0:
				open_below[cell] = true
			if index < count - 1:
				open_above[cell] = true
			for direction: Vector2i in DIRECTIONS:
				var next := cell + direction
				# Ring walls are the core's own; between two shafts, one divider from the lower side.
				if rect.has_point(next) or not interior.has_point(next) or (_lift_cells.has(next) and direction.x + direction.y < 0):
					continue
				if direction == front and lift["stops"].has(level):
					continue
				var edge := (Vector2(cell) + Vector2(0.5, 0.5) + Vector2(direction) * 0.5) * s
				solids.append({"centre": Vector3(edge.x, height * 0.5, edge.y), "size": Vector3(s + 0.1, height, 0.1),
					"yaw": PI / 2.0 if direction.x != 0 else 0.0, "colour": wall_colour})
		if not lift["stops"].has(level):
			continue
		# The front at a stop: a wall either side of the opening and a header above it.
		var opening: Vector2 = lift.get("opening", LIFT_OPENING)
		var cells_across := rect.size.x if front.y != 0 else rect.size.y
		var cells_deep := rect.size.y if front.y != 0 else rect.size.x
		var centre := (Vector2(rect.get_center()) + Vector2(front) * cells_deep * 0.5) * s
		var across := Vector2(absi(front.y), absi(front.x))
		var yaw := PI / 2.0 if front.x != 0 else 0.0
		var side_width := (cells_across * s - opening.x) * 0.5
		for sign_of in [-1.0, 1.0]:
			var middle: Vector2 = centre + across * sign_of * (opening.x + side_width) * 0.5
			solids.append({"centre": Vector3(middle.x, height * 0.5, middle.y), "size": Vector3(side_width + 0.05, height, 0.1), "yaw": yaw, "colour": wall_colour})
		solids.append({"centre": Vector3(centre.x, (opening.y + height) * 0.5, centre.y), "size": Vector3(opening.x, height - opening.y, 0.1), "yaw": yaw, "colour": wall_colour})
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
		if interior and not well.has(beside) and not _lift_cells.has(beside):
			var level_name := "PLANT LEVEL" if level == BuildingPlan.PLANT_LEVEL else "LEVEL %d" % level
			signs.append({"text": "%s\n%s" % [level_name, designation], "position": at.call(Vector2(side[1], STAIR_WELL.y - 0.9), 1.65),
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
## Each hall's breaker box, on its own circuit: { "hall": int, "position": Vector3 (on the wall face,
## floor height), "outward": Vector3 (into the wall) }. Fixtures of a hall carry "section": its number.
var storage_breakers: Array[Dictionary] = []
## Added to every storage terminal number of the set: a thousand for each set before it, so the
## second set's terminals are 1001 on.
var storage_number_base := 0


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


static func generate_storage_set(seed_value: int, area_size: Vector2i, wanted: Array, number_base := 0) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area_size)
	layout.storage_number_base = number_base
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
				fixtures.append({"position": to_point.call((along + 0.5) * s, middle), "energy": 1.0, "section": hall})
			# The hall's breaker box, on the wall beside the aisle at its first end, opposite its sign.
			var box_face: Vector3 = to_point.call(hall_start * s, (side_start + STORAGE_HALL_WIDTH - 1) * s)
			storage_breakers.append({"hall": hall, "position": box_face, "outward": -along_direction})

			# Now and then a terminal or two is missing: the only landmarks in the halls.
			var missing := {}
			if _rng.randf() < 0.5:
				for i in _rng.randi_range(1, 2):
					missing[_rng.randi_range(0, per_hall - 1)] = true
			var first_number := storage_number_base + (hall - 1) * per_hall + 1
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
				signs.append({"text": "%04d" % (first_number + index), "number": first_number + index, "position": position + facing * 0.352 + Vector3.UP * 0.62,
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


# ---------------------------------------------------------------------------
# Plant room (docs/area_design.md section 4)
# ---------------------------------------------------------------------------
#
# Canonical plan, in cells along the long axis and across it; the seed mirrors it either way:
#
#   border wall
#   band, 6 cells:  control room (6 long) | wall | switchgear room (the rest)     ceiling 3 m
#   wall, with an opening from each room into the hall
#   generator hall: the units in a row, a walkway on the band side               ceiling 8 m
#   border wall
#
# The rooms of the band have a slab at 3 m for their ceiling; the hall rises to 8 m. The plant
# room is on the station supply, so it is always powered and has no breaker box.

const PLANT_CEILING := 8.0
const PLANT_ROOM_CEILING := 3.0
const PLANT_BAND := 6
const PLANT_CONTROL_LENGTH := 6
## Six units in every plant room (docs/area_design.md section 4.2), numbered through the building.
const PLANT_UNITS := 6
const PLANT_UNITS_RUNNING := 2
## Clear floor between the band wall and the fronts of the units' control cabinets.
const PLANT_WALKWAY := 3.5
## From a generating set's origin to the front of its control cabinet.
const GENERATOR_FRONT := 3.65
const PLANT_CABINET_PITCH := 0.9
const OPENING_HEAD := 2.4
const MERCURY_COLOUR := Color(0.78, 0.95, 0.92)
const HAZARD_YELLOW := Color(0.85, 0.7, 0.1)


static func generate_plant_room(seed_value: int, plan: BuildingPlan, area: Dictionary, wanted: Array) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area["footprint"].size)
	layout.ceiling_height = PLANT_CEILING
	layout.ceiling_colour = Color(0.5, 0.5, 0.48)
	layout.ceiling_tile_size = 0.0
	# Painted concrete: the joints are set too far apart to show.
	layout.floor_colour = Color(0.42, 0.43, 0.42)
	layout.floor_tile_size = 1000.0
	layout.light_fade_distance = 40.0
	layout.has_breaker = false
	var frame := layout._carve_plant_room()
	layout._apply_exits(wanted)
	layout._furnish_plant_room(frame, plan, area)
	return layout


## The cells inside each doorway and around them, and around the openings between rooms, as a
## set: where nothing is to stand.
func _exit_clearance() -> Dictionary:
	var clear := {}
	for exit in exits:
		var side: Vector2i = exit["side"]
		var inside_point: Vector3 = exit["position"] - Vector3(side.x, 0.0, side.y) * cell_size * 0.5
		var inside := Vector2i(floori(inside_point.x / cell_size), floori(inside_point.z / cell_size))
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				clear[inside + Vector2i(dx, dz)] = true
	for opening in _openings:
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				clear[opening + Vector2i(dx, dz)] = true
	return clear


## Canonical cells and metres (along the long axis, across it) to the area's own, with the
## seed's mirroring either way. Given the outward side of a doorway, the frame starts (along 0) at
## that wall instead, whichever axis is the longer.
func _mirrored_frame(start_wall := Vector2i.ZERO) -> Dictionary:
	var along_x := size.x >= size.y if start_wall == Vector2i.ZERO else start_wall.x != 0
	var length := size.x if along_x else size.y
	var breadth := size.y if along_x else size.x
	var flip_along := _rng.randi_range(0, 1) == 1
	if start_wall != Vector2i.ZERO:
		flip_along = start_wall.x > 0 or start_wall.y > 0
	var flip_across := _rng.randi_range(0, 1) == 1
	var s := cell_size
	var cell := func(along: int, across: int) -> Vector2i:
		var a := length - 1 - along if flip_along else along
		var c := breadth - 1 - across if flip_across else across
		return Vector2i(a, c) if along_x else Vector2i(c, a)
	var point := func(along: float, across: float) -> Vector3:
		var a := length * s - along if flip_along else along
		var c := breadth * s - across if flip_across else across
		return Vector3(a, 0.0, c) if along_x else Vector3(c, 0.0, a)
	var direction := func(along: float, across: float) -> Vector3:
		var a := -along if flip_along else along
		var c := -across if flip_across else across
		return Vector3(a, 0.0, c) if along_x else Vector3(c, 0.0, a)
	_frame = {"length": length, "breadth": breadth, "cell": cell, "point": point, "direction": direction}
	return _frame


func _carve_plant_room() -> Dictionary:
	var frame := _mirrored_frame()
	var length: int = frame["length"]
	var breadth: int = frame["breadth"]
	var cell: Callable = frame["cell"]
	var open_rect := func(along_from: int, across_from: int, along_to: int, across_to: int) -> Rect2i:
		var a: Vector2i = cell.call(along_from, across_from)
		var b: Vector2i = cell.call(along_to, across_to)
		_open_cells(a, b)
		return Rect2i(a.min(b), (a - b).abs() + Vector2i.ONE)
	var wall_row := PLANT_BAND + 1
	room_cells.append(open_rect.call(1, wall_row + 1, length - 2, breadth - 2))
	room_cells.append(open_rect.call(1, 1, PLANT_CONTROL_LENGTH, PLANT_BAND))
	room_cells.append(open_rect.call(PLANT_CONTROL_LENGTH + 2, 1, length - 2, PLANT_BAND))
	# Each room opens into the hall through two cells; the rooms open into each other through one.
	var switchgear_middle := (PLANT_CONTROL_LENGTH + length) / 2
	var openings := [[3, wall_row], [4, wall_row], [switchgear_middle, wall_row], [switchgear_middle + 1, wall_row],
		[PLANT_CONTROL_LENGTH + 1, PLANT_BAND / 2]]
	for opening: Array in openings:
		open_rect.call(opening[0], opening[1], opening[0], opening[1])
	frame["openings"] = openings
	return frame


func _furnish_plant_room(frame: Dictionary, plan: BuildingPlan, area: Dictionary) -> void:
	var length: int = frame["length"]
	var breadth: int = frame["breadth"]
	var point: Callable = frame["point"]
	var direction: Callable = frame["direction"]
	var cell: Callable = frame["cell"]
	var s := cell_size
	var yaw_of := func(facing: Vector3) -> float:
		return atan2(facing.x, facing.z)
	var cell_of := func(position: Vector3) -> Vector2i:
		return Vector2i(floori(position.x / s), floori(position.z / s))
	var along_axis: Vector3 = direction.call(1.0, 0.0)
	var toward_band: Vector3 = direction.call(0.0, -1.0)
	var middle := length * s * 0.5
	var hall_from := (PLANT_BAND + 2) * s
	var hall_to := (breadth - 1) * s
	var band_middle := (PLANT_BAND * 0.5 + 1.0) * s

	# Nothing stands in front of a doorway or an opening.
	var clear := _exit_clearance()
	for opening: Array in frame["openings"]:
		for along in range(opening[0] - 1, opening[0] + 2):
			for across in range(opening[1] - 1, opening[1] + 2):
				clear[cell.call(along, across)] = true

	# Generating sets in a row down the hall, their control cabinets facing the walkway.
	# Two running in the first plant room only; the others start with every unit stopped.
	var count := PLANT_UNITS
	var plant_index := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "plant_room").find(area)
	var first_unit := plant_index * PLANT_UNITS
	var running := {}
	while plant_index == 0 and running.size() < PLANT_UNITS_RUNNING:
		running[_rng.randi_range(1, count)] = true
	var pitch := (length - 2) * s / count
	var unit_across := hall_from + PLANT_WALKWAY + GENERATOR_FRONT
	for i in count:
		var position: Vector3 = point.call(s + pitch * (i + 0.5), unit_across)
		props.append({"kind": "generator", "position": position, "yaw": yaw_of.call(toward_band), "number": first_unit + i + 1,
			"running": running.has(i + 1), "ceiling": PLANT_CEILING})
		signs.append({"text": "UNIT %d" % (first_unit + i + 1), "position": position + toward_band * (GENERATOR_FRONT + 0.01) + Vector3.UP * 1.72,
			"yaw": yaw_of.call(toward_band), "glyph_height": 0.08, "ink": Color(0.08, 0.08, 0.08), "background": Color(0.86, 0.85, 0.8)})
		# High-bay lamps between the units, and over the walkway.
		fixtures.append({"position": point.call(s + pitch * i, unit_across), "energy": 1.0, "high_bay": true})
	fixtures.append({"position": point.call(s + pitch * count, unit_across), "energy": 1.0, "high_bay": true})
	for along in range(3, length - 2, 6):
		fixtures.append({"position": point.call((along + 0.5) * s, hall_from + 1.8), "energy": 0.8, "high_bay": true})

	# Walkway lines on the floor; cable trays overhead along the walkway, pipework on the far wall.
	var run := (length - 2) * s
	var lengthwise: float = yaw_of.call(along_axis)
	for across in [hall_from + 0.3, hall_from + PLANT_WALKWAY - 0.3]:
		solids.append({"centre": point.call(middle, across) + Vector3.UP * 0.003, "size": Vector3(0.1, 0.006, run),
			"yaw": lengthwise, "colour": HAZARD_YELLOW})
	for tray in [[hall_from + 0.9, 6.2], [hall_from + 2.2, 6.6]]:
		solids.append({"centre": point.call(middle, tray[0]) + Vector3.UP * tray[1], "size": Vector3(0.6, 0.06, run),
			"yaw": lengthwise, "colour": Color(0.62, 0.62, 0.6)})
		solids.append({"centre": point.call(middle, tray[0]) + Vector3.UP * (tray[1] + 0.06), "size": Vector3(0.48, 0.06, run),
			"yaw": lengthwise, "colour": Color(0.12, 0.12, 0.13)})
	for pipe in [[4.6, 0.35], [5.3, 0.25]]:
		solids.append({"centre": point.call(middle, hall_to - 0.35) + Vector3.UP * pipe[0], "size": Vector3(pipe[1], pipe[1], run),
			"yaw": lengthwise, "colour": Color(0.28, 0.34, 0.3)})

	# The rooms' ceiling slab, and the wall over each opening up to the hall's ceiling.
	solids.append({"centre": point.call(middle, band_middle) + Vector3.UP * (PLANT_ROOM_CEILING + 0.1),
		"size": Vector3(PLANT_BAND * s, 0.2, run), "yaw": lengthwise, "colour": Color(0.78, 0.78, 0.75)})
	for opening: Array in frame["openings"]:
		var head := PLANT_CEILING - OPENING_HEAD
		solids.append({"centre": point.call((opening[0] + 0.5) * s, (opening[1] + 0.5) * s) + Vector3.UP * (OPENING_HEAD + head * 0.5),
			"size": Vector3(s, head, s), "yaw": 0.0, "colour": wall_colour})
	for along in range(PLANT_CONTROL_LENGTH + 4, length - 2, 4):
		fixtures.append({"position": point.call((along + 0.5) * s, band_middle), "energy": 0.9, "ceiling": PLANT_ROOM_CEILING})
	fixtures.append({"position": point.call((PLANT_CONTROL_LENGTH * 0.5 + 1.0) * s, band_middle), "energy": 0.7,
		"ceiling": PLANT_ROOM_CEILING})

	# Distribution cabinets down both sides of the switchgear room, one per circuit: every other
	# area of the building, each on its own circuit for now. Where there are more circuits than
	# cabinets, a cabinet feeds several; any left over are spares.
	var slots: Array[Dictionary] = []
	for wall in [[s, 1.0], [(PLANT_BAND + 1) * s, -1.0]]:
		var facing: Vector3 = direction.call(0.0, wall[1])
		var along: float = (PLANT_CONTROL_LENGTH + 2) * s + 0.6
		while along <= (length - 1) * s - 0.6:
			var position: Vector3 = point.call(along, wall[0] + wall[1] * 0.32)
			if not clear.has(cell_of.call(position)):
				slots.append({"position": position, "facing": facing})
			along += PLANT_CABINET_PITCH
	var circuits := plan.areas.filter(func(other: Dictionary) -> bool: return other["id"] != area["id"])
	var per_cabinet := ceili(circuits.size() / float(maxi(slots.size(), 1)))
	for i in slots.size():
		var slot: Dictionary = slots[i]
		var fed := circuits.slice(i * per_cabinet, (i + 1) * per_cabinet)
		var label := ["CIRCUIT %02d" % (i + 1)] if not fed.is_empty() else ["SPARE"]
		for other: Dictionary in fed:
			label.append("%s L%d" % [other["designation"], other["level"]])
		props.append({"kind": "switchgear_cabinet", "position": slot["position"], "yaw": yaw_of.call(slot["facing"])})
		signs.append({"text": "\n".join(label), "position": slot["position"] + slot["facing"] * 0.302 + Vector3.UP * 1.6,
			"yaw": yaw_of.call(slot["facing"]), "glyph_height": 0.04, "ink": Color(0.08, 0.08, 0.08), "background": Color(0.86, 0.85, 0.8)})

	# The power terminal, against a wall of the control room with no doorway before it.
	var lines := ["POWER TERMINAL", "TYPE UNITS OR LOAD FOR THE STATE OF THE PLANT.", "", "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""]
	var room_middle := (PLANT_CONTROL_LENGTH * 0.5 + 1.0) * s
	for place in [[point.call(s + 0.45, band_middle), direction.call(1.0, 0.0)],
			[point.call(room_middle, s + 0.45), direction.call(0.0, 1.0)],
			[point.call(room_middle - 1.5, s + 0.45), direction.call(0.0, 1.0)]]:
		if not clear.has(cell_of.call(place[0])):
			props.append({"kind": "terminal", "designation": "POWER TERMINAL", "position": place[0], "yaw": yaw_of.call(place[1]), "lines": lines})
			break


# ---------------------------------------------------------------------------
# Fire suppression plant (docs/area_design.md section 8)
# ---------------------------------------------------------------------------
#
# One room, mirrored by the seed. Along one long wall stand the selector valves, one per
# protected zone, fed from a header pipe and each sending its distribution pipe out through the
# wall; on a short wall, the zone panel; across the rest of the floor, banks of carbon dioxide
# cylinders in rows, each row's manifold joined to the header.

const SUPPRESSION_CEILING := 3.5
const CYLINDER_RADIUS := 0.135
const CYLINDER_HEIGHT := 1.65
const CYLINDER_PITCH := 0.3
## Cylinders across a bank; each bank is two deep.
const BANK_CYLINDERS := 10
const BANK_GAP := 1.0
const BANK_ROW_PITCH := 2.2
const BANK_PLINTH := 0.1
const VALVE_PITCH := 1.2
const HEADER_HEIGHT := 2.8
const MANIFOLD_HEIGHT := 2.0
const PIPE_GREY := Color(0.45, 0.46, 0.45)
const WARNING_YELLOW := Color(0.9, 0.75, 0.1)

## Each cylinder: { "position": Vector3 (the floor below it), "yaw": float }.
var cylinders: Array[Dictionary] = []


static func generate_fire_suppression(seed_value: int, plan: BuildingPlan, area: Dictionary, wanted: Array) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area["footprint"].size)
	layout.ceiling_height = SUPPRESSION_CEILING
	layout.ceiling_colour = Color(0.62, 0.62, 0.6)
	layout.ceiling_tile_size = 0.0
	layout.floor_colour = Color(0.4, 0.41, 0.41)
	layout.floor_tile_size = 1000.0
	layout.wall_colour = Color(0.6, 0.6, 0.58)
	layout._open_cells(Vector2i.ONE, layout.size - Vector2i(2, 2))
	layout.room_cells.append(Rect2i(Vector2i.ONE, layout.size - Vector2i(2, 2)))
	layout._apply_exits(wanted)
	layout._furnish_fire_suppression(plan, area)
	return layout


func _furnish_fire_suppression(plan: BuildingPlan, area: Dictionary) -> void:
	var frame := _mirrored_frame()
	var length: int = frame["length"]
	var breadth: int = frame["breadth"]
	var point: Callable = frame["point"]
	var direction: Callable = frame["direction"]
	var s := cell_size
	var yaw_of := func(facing: Vector3) -> float:
		return atan2(facing.x, facing.z)
	var cell_of := func(position: Vector3) -> Vector2i:
		return Vector2i(floori(position.x / s), floori(position.z / s))
	var clear := _exit_clearance()
	var lengthwise: float = yaw_of.call(direction.call(1.0, 0.0))
	var away_from_valves: Vector3 = direction.call(0.0, 1.0)
	var along_from := s
	var along_to := (length - 1) * s
	var across_to := (breadth - 1) * s
	var header_across := s + 0.3

	# Banks of cylinders in rows, each row's manifold rising at its start and running to the header.
	var bank_width := BANK_CYLINDERS * CYLINDER_PITCH
	var row_across := s + 3.2
	while row_across + 0.35 <= across_to - 1.5:
		var row_start := -1.0
		var row_end := -1.0
		var along := along_from + 2.5
		while along + bank_width <= along_to - 2.5:
			var free := true
			for corner in [along, along + bank_width]:
				for depth in [-0.35, 0.35]:
					if clear.has(cell_of.call(point.call(corner, row_across + depth))):
						free = false
			if free:
				for i in BANK_CYLINDERS:
					for depth in [-0.15, 0.15]:
						cylinders.append({"position": point.call(along + CYLINDER_PITCH * (i + 0.5), row_across + depth), "yaw": 0.0})
				var centre: Vector3 = point.call(along + bank_width * 0.5, row_across)
				solids.append({"centre": centre + Vector3.UP * BANK_PLINTH * 0.5, "size": Vector3(0.7, BANK_PLINTH, bank_width),
					"yaw": lengthwise, "colour": Color(0.25, 0.25, 0.25)})
				# The rack's strap, holding the cylinders upright.
				solids.append({"centre": centre + Vector3.UP * 1.25, "size": Vector3(0.72, 0.06, bank_width),
					"yaw": lengthwise, "colour": Color(0.2, 0.2, 0.2)})
				row_start = along if row_start < 0.0 else row_start
				row_end = along + bank_width
			along += bank_width + BANK_GAP
		if row_end > 0.0:
			var riser := row_start - 0.2
			solids.append({"centre": point.call((riser + row_end) * 0.5, row_across) + Vector3.UP * MANIFOLD_HEIGHT,
				"size": Vector3(0.1, 0.1, row_end - riser), "yaw": lengthwise, "colour": PIPE_GREY})
			solids.append({"centre": point.call(riser, row_across) + Vector3.UP * (MANIFOLD_HEIGHT + HEADER_HEIGHT) * 0.5,
				"size": Vector3(0.1, HEADER_HEIGHT - MANIFOLD_HEIGHT + 0.1, 0.1), "yaw": 0.0, "colour": PIPE_GREY})
			solids.append({"centre": point.call(riser, (header_across + row_across) * 0.5) + Vector3.UP * HEADER_HEIGHT,
				"size": Vector3(0.1, 0.1, row_across - header_across), "yaw": yaw_of.call(away_from_valves), "colour": PIPE_GREY})
		row_across += BANK_ROW_PITCH
	solids.append({"centre": point.call(length * s * 0.5, header_across) + Vector3.UP * HEADER_HEIGHT,
		"size": Vector3(0.14, 0.14, along_to - along_from - 1.0), "yaw": lengthwise, "colour": PIPE_GREY})

	# Selector valves along the valve wall, one per zone; where there are more zones than room for
	# valves, a valve serves several.
	var zones := plan.protected_zones(area)
	var slots: Array[Vector3] = []
	var along := along_from + 1.0
	while along <= along_to - 1.0:
		var position: Vector3 = point.call(along, s + 0.25)
		if not clear.has(cell_of.call(position)):
			slots.append(position)
		along += VALVE_PITCH
	var valve_count := mini(zones.size(), slots.size())
	var per_valve := maxi(ceili(zones.size() / float(maxi(valve_count, 1))), 1)
	valve_count = ceili(zones.size() / float(per_valve))
	var panel_rows: Array[String] = []
	for i in valve_count:
		var served := zones.slice(i * per_valve, (i + 1) * per_valve)
		var label := ["ZONE %02d" % (i + 1)]
		for zone: Dictionary in served:
			label.append("%s L%d" % [zone["designation"], zone["level"]])
		props.append({"kind": "selector_valve", "position": slots[i], "yaw": yaw_of.call(away_from_valves),
			"header": HEADER_HEIGHT, "ceiling": SUPPRESSION_CEILING})
		signs.append({"text": "\n".join(label), "position": slots[i] - away_from_valves * 0.24 + Vector3.UP * 1.0,
			"yaw": yaw_of.call(away_from_valves), "glyph_height": 0.04, "ink": Color(0.08, 0.08, 0.08), "background": Color(0.86, 0.85, 0.8)})
		panel_rows.append("ZONE %02d  %s%s" % [i + 1, served[0]["designation"], " ETC." if served.size() > 1 else ""])

	# The zone panel on whichever short wall has no doorway before it: a lamp per zone (armed,
	# released), indication only.
	var width := 0
	for row in panel_rows:
		width = maxi(width, row.length())
	for i in panel_rows.size():
		panel_rows[i] = panel_rows[i].rpad(width)
	var middle_across := breadth * s * 0.5
	for end in [[along_from + 0.04, 1.0], [along_to - 0.04, -1.0]]:
		var position: Vector3 = point.call(end[0], middle_across)
		if not panel_rows.is_empty() and not clear.has(cell_of.call(position + direction.call(end[1], 0.0) * 0.5)):
			props.append({"kind": "zone_panel", "position": position, "yaw": yaw_of.call(direction.call(end[1], 0.0)), "rows": panel_rows})
			break

	# A warning beside each doorway, on the side away from the breaker box.
	for exit in exits:
		var side: Vector2i = exit["side"]
		var right := Vector2i(-side.y, side.x)
		var inside: Vector2i = cell_of.call(exit["position"] - Vector3(side.x, 0.0, side.y) * s * 0.5)
		if is_open(inside + side - right) or not is_open(inside - right):
			continue
		var inward := Vector3(-side.x, 0.0, -side.y)
		signs.append({"text": "WARNING\nCARBON DIOXIDE\nDO NOT ENTER\nWHEN ALARM SOUNDS", "position": exit["position"] - Vector3(right.x, 0.0, right.y) * 1.0 + inward * 0.035 + Vector3.UP * 1.6,
			"yaw": yaw_of.call(inward), "glyph_height": 0.06, "ink": Color(0.05, 0.05, 0.05), "background": WARNING_YELLOW, "board": true})

	# Cold, bright light; the faint hiss of the plant.
	for x in range(2, size.x - 1, 4):
		for z in range(2, size.y - 1, 4):
			fixtures.append({"position": _metres(Vector2(x, z) + Vector2(0.5, 0.5)), "energy": 1.2})
	props.append({"kind": "sound", "position": point.call(length * s * 0.5, middle_across) + Vector3.UP * 2.0, "yaw": 0.0, "stream": "hiss", "powered": false, "volume": -22.0})


# ---------------------------------------------------------------------------
# Climate plant (docs/area_design.md section 9)
# ---------------------------------------------------------------------------
#
# One hall, mirrored by the seed, with the control booth walled off in one corner:
#
#   booth (5 x 3 cells) |  chillers, each with its pump  |  air handling units in rows,
#   opening to the hall  |  painted walkway                |  ducts rising into a main duct
#
# The air handling units are the size of shipping containers, lying along the long axis at the
# far end of the hall.

const CLIMATE_CEILING := 4.2
const CLIMATE_BOOTH := Vector2i(5, 3)
const AHU_SIZE := Vector3(2.44, 2.59, 12.2)
const AHU_PLINTH := 0.15
const AHU_ROW_PITCH := 4.6
const AHU_MAXIMUM := 4
const CHILLER_SIZE := Vector3(2.0, 1.8, 4.0)
const CHILLER_PITCH := 3.2
const CHILLER_MAXIMUM := 3


static func generate_climate_plant(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area_size)
	layout.ceiling_height = CLIMATE_CEILING
	layout.ceiling_colour = Color(0.55, 0.55, 0.53)
	layout.ceiling_tile_size = 0.0
	layout.floor_colour = Color(0.42, 0.43, 0.42)
	layout.floor_tile_size = 1000.0
	var frame := layout._carve_climate_plant()
	layout._apply_exits(wanted)
	layout._furnish_climate_plant(frame)
	return layout


func _carve_climate_plant() -> Dictionary:
	var frame := _mirrored_frame()
	var cell: Callable = frame["cell"]
	_open_cells(Vector2i.ONE, size - Vector2i(2, 2))
	# The booth's two inner walls, and the opening from it into the hall.
	for along in range(1, CLIMATE_BOOTH.x + 2):
		var wall: Vector2i = cell.call(along, CLIMATE_BOOTH.y + 1)
		cells[wall.y * size.x + wall.x] = CELL_SOLID
	for across in range(1, CLIMATE_BOOTH.y + 2):
		var wall: Vector2i = cell.call(CLIMATE_BOOTH.x + 1, across)
		cells[wall.y * size.x + wall.x] = CELL_SOLID
	var opening: Vector2i = cell.call(3, CLIMATE_BOOTH.y + 1)
	cells[opening.y * size.x + opening.x] = CELL_OPEN
	frame["opening"] = [3, CLIMATE_BOOTH.y + 1]
	var booth_a: Vector2i = cell.call(1, 1)
	var booth_b: Vector2i = cell.call(CLIMATE_BOOTH.x, CLIMATE_BOOTH.y)
	room_cells.append(Rect2i(booth_a.min(booth_b), (booth_a - booth_b).abs() + Vector2i.ONE))
	room_cells.append(Rect2i(Vector2i.ONE, size - Vector2i(2, 2)))
	return frame


func _furnish_climate_plant(frame: Dictionary) -> void:
	var length: int = frame["length"]
	var breadth: int = frame["breadth"]
	var point: Callable = frame["point"]
	var direction: Callable = frame["direction"]
	var cell: Callable = frame["cell"]
	var s := cell_size
	var yaw_of := func(facing: Vector3) -> float:
		return atan2(facing.x, facing.z)
	var cell_of := func(position: Vector3) -> Vector2i:
		return Vector2i(floori(position.x / s), floori(position.z / s))
	var clear := _exit_clearance()
	var opening: Array = frame["opening"]
	for along in range(opening[0] - 1, opening[0] + 2):
		for across in range(opening[1] - 1, opening[1] + 2):
			clear[cell.call(along, across)] = true
	# Whether a rectangle of floor (canonical metres) is open and clear of every doorway.
	var free := func(along_from: float, along_to: float, across_from: float, across_to: float) -> bool:
		var along := along_from
		while along <= along_to + 0.01:
			var across := across_from
			while across <= across_to + 0.01:
				var here: Vector2i = cell_of.call(point.call(along, across))
				if clear.has(here) or not is_open(here):
					return false
				across += minf(1.0, maxf(across_to - across, 0.01))
			along += minf(1.0, maxf(along_to - along, 0.01))
		return true
	var lengthwise: Vector3 = direction.call(1.0, 0.0)
	var crosswise: Vector3 = direction.call(0.0, 1.0)
	var along_end := (length - 1) * s
	var across_end := (breadth - 1) * s

	# Air handling units in rows at the far end, each with its duct rising into a main duct.
	var unit_along := along_end - 2.5 - AHU_SIZE.z * 0.5
	var riser_along := unit_along - AHU_SIZE.z * 0.5 + 0.9
	var units: Array[int] = []
	var first_across := -1.0
	var last_across := -1.0
	var across := s + 2.5 + AHU_SIZE.x * 0.5
	while across + AHU_SIZE.x * 0.5 <= across_end - 2.0 and units.size() < AHU_MAXIMUM:
		if free.call(unit_along - AHU_SIZE.z * 0.5, unit_along + AHU_SIZE.z * 0.5, across - AHU_SIZE.x * 0.5, across + AHU_SIZE.x * 0.5):
			var number := units.size() + 1
			var position: Vector3 = point.call(unit_along, across)
			props.append({"kind": "air_handling_unit", "position": position, "yaw": yaw_of.call(lengthwise), "number": number,
				"ceiling": CLIMATE_CEILING})
			for side in [1.0, -1.0]:
				signs.append({"text": "AIR HANDLING UNIT %d" % number, "position": position + crosswise * side * (AHU_SIZE.x * 0.5 + 0.01) + Vector3.UP * 2.0,
					"yaw": yaw_of.call(crosswise * side), "glyph_height": 0.1, "ink": Color(0.08, 0.08, 0.08), "background": Color(0.86, 0.85, 0.8)})
			units.append(number)
			first_across = across if first_across < 0.0 else first_across
			last_across = across
		across += AHU_ROW_PITCH
	if not units.is_empty():
		solids.append({"centre": point.call(riser_along, (first_across + last_across) * 0.5) + Vector3.UP * (CLIMATE_CEILING - 0.35),
			"size": Vector3(last_across - first_across + 1.6, 0.7, 1.6), "yaw": yaw_of.call(lengthwise), "colour": Color(0.6, 0.62, 0.62)})
		# The painted walkway along the ends of the units.
		for line_along in [unit_along - AHU_SIZE.z * 0.5 - 0.5, unit_along - AHU_SIZE.z * 0.5 - 2.3]:
			solids.append({"centre": point.call(line_along, breadth * s * 0.5) + Vector3.UP * 0.003, "size": Vector3(0.1, 0.006, across_end - s - 1.0),
				"yaw": yaw_of.call(crosswise), "colour": HAZARD_YELLOW})

	# Chillers, each with its pump, beside the booth, lying along the long axis.
	var chiller_along := s + 1.5 + CHILLER_SIZE.z * 0.5
	var chiller_reach := chiller_along + CHILLER_SIZE.z * 0.5 + 1.6
	var chillers := 0
	if chiller_reach <= unit_along - AHU_SIZE.z * 0.5 - 2.5:
		across = (CLIMATE_BOOTH.y + 2) * s + 1.5 + CHILLER_SIZE.x * 0.5
		while across + CHILLER_SIZE.x * 0.5 <= across_end - 1.5 and chillers < CHILLER_MAXIMUM:
			if free.call(chiller_along - CHILLER_SIZE.z * 0.5, chiller_reach, across - CHILLER_SIZE.x * 0.5, across + CHILLER_SIZE.x * 0.5):
				chillers += 1
				var position: Vector3 = point.call(chiller_along, across)
				props.append({"kind": "chiller", "position": position, "yaw": yaw_of.call(lengthwise), "number": chillers, "ceiling": CLIMATE_CEILING})
				signs.append({"text": "CHILLER %d" % chillers, "position": position + crosswise * (CHILLER_SIZE.x * 0.5 + 0.01) + Vector3.UP * 1.4,
					"yaw": yaw_of.call(crosswise), "glyph_height": 0.08, "ink": Color(0.08, 0.08, 0.08), "background": Color(0.86, 0.85, 0.8)})
			across += CHILLER_PITCH

	# The environmental terminal, in the booth against a wall with no doorway before it.
	var lines := ["GAS REPORTS THE DETECTORS, PURGE CLEARS AN AREA OF GAS.",
		"AIR REPORTS THE AIR HANDLING UNITS, TEMPERATURES EACH AREA.", "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""]
	var booth_middle := (CLIMATE_BOOTH.y * 0.5 + 1.0) * s
	for place in [[point.call(s + 0.45, booth_middle), direction.call(1.0, 0.0)],
			[point.call(3.5 * s, s + 0.45), direction.call(0.0, 1.0)],
			[point.call(1.8 * s, s + 0.45), direction.call(0.0, 1.0)]]:
		if not clear.has(cell_of.call(place[0])):
			props.append({"kind": "terminal", "designation": "ENVIRONMENTAL TERMINAL", "position": place[0], "yaw": yaw_of.call(place[1]), "lines": lines})
			break

	for x in range(2, size.x - 1, 4):
		for z in range(2, size.y - 1, 4):
			if is_open(Vector2i(x, z)):
				fixtures.append({"position": _metres(Vector2(x, z) + Vector2(0.5, 0.5)), "energy": 1.3})


# ---------------------------------------------------------------------------
# The smaller kinds (docs/area_design.md sections 10 to 17)
# ---------------------------------------------------------------------------
#
# Each is a hall divided along its long axis into rooms by walls, each wall with an opening two
# cells wide, and furnished in the frame of _mirrored_frame(): metres along the long axis and
# across it. The helpers place solids, lamps, lettering and instanced items in that frame.

const PLATE := Color(0.86, 0.85, 0.8)
const INK := Color(0.08, 0.08, 0.08)
const BOARD := Color(0.1, 0.1, 0.1)
const RACK_GREY := Color(0.2, 0.21, 0.22)
const CABINET_GREY := Color(0.42, 0.44, 0.42)
const LAMP_GREEN := Color(0.1, 0.9, 0.2)
const LAMP_AMBER := Color(0.95, 0.6, 0.1)
const LAMP_RED := Color(0.9, 0.1, 0.05)
const TAPE_SIZE := Vector3(0.025, 0.11, 0.125)

## Small lamps: { "position", "yaw", "colour", "lit": bool, "blink": bool }. Lit lamps are on the
## area's circuit; blinking ones flicker at random while it has power.
var indicators: Array[Dictionary] = []
## Instanced boxes without collision: { "size": Vector3, "colour": Color, "yaw": float,
## "positions": Array of Vector3 (centres) }.
var instanced: Array[Dictionary] = []
## The frame of _mirrored_frame().
var _frame := {}
## The rooms of a divided hall: each [from, to] in metres along; every room spans the breadth.
var _rooms: Array = []
## Cells where nothing is to stand (_exit_clearance()).
var _clear := {}
## The cells of the openings between rooms.
var _openings: Array[Vector2i] = []


## A hall divided into rooms at the given fractions of its length, with its doorways applied.
static func _divided(seed_value: int, area_size: Vector2i, wanted: Array, fractions: Array, ceiling: float) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area_size)
	layout.ceiling_height = ceiling
	layout._mirrored_frame()
	layout._carve_rooms(fractions)
	layout._apply_exits(wanted)
	layout._clear = layout._exit_clearance()
	return layout


func _carve_rooms(fractions: Array) -> void:
	var length: int = _frame["length"]
	var breadth: int = _frame["breadth"]
	var cell: Callable = _frame["cell"]
	_open_cells(Vector2i.ONE, size - Vector2i(2, 2))
	var walls: Array = []
	var start := 1
	for fraction: float in fractions:
		var wall := clampi(roundi(1 + (length - 2) * fraction), start + 3, length - 5)
		var opening := _rng.randi_range(2, breadth - 4)
		for across in range(1, breadth - 1):
			var here: Vector2i = cell.call(wall, across)
			cells[here.y * size.x + here.x] = CELL_OPEN if across == opening or across == opening + 1 else CELL_SOLID
		_openings.append(cell.call(wall, opening))
		_openings.append(cell.call(wall, opening + 1))
		walls.append(wall)
		start = wall + 1
	walls.append(length - 1)
	start = 1
	for wall: int in walls:
		_rooms.append([start * cell_size, wall * cell_size])
		var a: Vector2i = cell.call(start, 1)
		var b: Vector2i = cell.call(wall - 1, breadth - 2)
		room_cells.append(Rect2i(a.min(b), (a - b).abs() + Vector2i.ONE))
		start = wall + 1


func _at(along: float, across: float, height := 0.0) -> Vector3:
	var point: Vector3 = (_frame["point"] as Callable).call(along, across)
	return point + Vector3.UP * height


func _facing(along: float, across: float) -> Vector3:
	return (_frame["direction"] as Callable).call(along, across)


static func _yaw(facing: Vector3) -> float:
	return atan2(facing.x, facing.z)


func _lengthwise() -> float:
	return _yaw(_facing(1.0, 0.0))


func _across_end() -> float:
	return (_frame["breadth"] - 1) * cell_size


func _middle_across() -> float:
	return _frame["breadth"] * cell_size * 0.5


func _cell_at(along: float, across: float) -> Vector2i:
	var point := _at(along, across)
	return Vector2i(floori(point.x / cell_size), floori(point.z / cell_size))


## A solid box with collision, standing on `bottom`, its sides given along and across the frame.
func _put(along: float, across: float, bottom: float, size_along: float, size_up: float, size_across: float, colour: Color) -> void:
	solids.append({"centre": _at(along, across, bottom + size_up * 0.5), "size": Vector3(size_across, size_up, size_along),
		"yaw": _lengthwise(), "colour": colour})


func _label(along: float, across: float, height: float, facing: Vector3, text: String, glyph := 0.05, ink := INK, background := PLATE, board := false) -> void:
	signs.append({"text": text, "position": _at(along, across, height), "yaw": _yaw(facing), "glyph_height": glyph,
		"ink": ink, "background": background, "board": board})


func _lamp(along: float, across: float, height: float, facing: Vector3, colour: Color, lit := true, blink := false) -> void:
	indicators.append({"position": _at(along, across, height), "yaw": _yaw(facing), "colour": colour, "lit": lit, "blink": blink})


## A new group of instanced boxes, to be filled with _place().
func _group(size_along: float, size_up: float, size_across: float, colour: Color) -> Dictionary:
	var group := {"size": Vector3(size_across, size_up, size_along), "colour": colour, "yaw": _lengthwise(), "positions": []}
	instanced.append(group)
	return group


func _place(group: Dictionary, along: float, across: float, height: float) -> void:
	group["positions"].append(_at(along, across, height))


## Whether a rectangle of floor is open and clear of the doorways and openings.
func _floor_free(along_a: float, along_b: float, across_a: float, across_b: float) -> bool:
	var along := minf(along_a, along_b)
	while true:
		var across := minf(across_a, across_b)
		while true:
			var here := _cell_at(along, across)
			if _clear.has(here) or not is_open(here):
				return false
			if across >= maxf(across_a, across_b):
				break
			across = minf(across + 0.5, maxf(across_a, across_b))
		if along >= maxf(along_a, along_b):
			break
		along = minf(along + 0.5, maxf(along_a, along_b))
	return true


## Centres of as many items of the given pitch as fit between two positions, centred between them.
static func _spread(from: float, to: float, pitch: float) -> Array:
	var count := floori((to - from) / pitch)
	var result := []
	for i in count:
		result.append((from + to - (count - 1) * pitch) * 0.5 + i * pitch)
	return result


## Stretches of one long wall of a room, at least a metre long, with `depth` of floor clear in
## front of the wall: each [from, to] in metres along. `inward` is +1 for the wall at the near
## side (across = one cell), -1 for the far side.
func _wall_runs(room: Array, wall_across: float, inward: float, depth: float) -> Array:
	var runs := []
	var from := -1.0
	var along: float = room[0] + 0.3
	var last := along
	while along <= room[1] - 0.3:
		var free := _floor_free(along, along, wall_across + inward * 0.1, wall_across + inward * (depth + 0.5))
		if free and from < 0.0:
			from = along
		if not free and from >= 0.0:
			if last - from >= 1.0:
				runs.append([from, last])
			from = -1.0
		if free:
			last = along
		along += 0.5
	if from >= 0.0 and last - from >= 1.0:
		runs.append([from, last])
	return runs


## Shelving against a wall over a run: a solid carcass, and on each shelf a row of items showing
## at its front (instanced), each of `item` size (along, up, deep) at the given pitch, coloured at
## random from the colours given.
func _shelving(run: Array, wall_across: float, inward: float, depth: float, height: float, levels: int, item: Vector3, pitch: float, colours: Array, carcass: Color) -> void:
	_put((run[0] + run[1]) * 0.5, wall_across + inward * depth * 0.5, 0.0, run[1] - run[0], height, depth, carcass)
	var groups := []
	for colour in colours:
		groups.append(_group(item.x, item.y, item.z, colour))
	var boards := _group(run[1] - run[0], 0.025, 0.04, carcass.darkened(0.2))
	var front := wall_across + inward * (depth - item.z * 0.5 + 0.01)
	for level in levels:
		var bottom := 0.2 + level * (height - 0.3) / levels
		_place(boards, (run[0] + run[1]) * 0.5, wall_across + inward * (depth - 0.01), bottom - 0.0125)
		for along in _spread(run[0], run[1], pitch):
			_place(groups[_rng.randi_range(0, groups.size() - 1)], along, front, bottom + item.y * 0.5)


## A terminal at the first of the places ([along, across, facing]) not before a doorway.
func _place_terminal(designation: String, lines: Array, places: Array) -> void:
	for place: Array in places:
		if not _clear.has(_cell_at(place[0], place[1])) and is_open(_cell_at(place[0], place[1])):
			props.append({"kind": "terminal", "designation": designation, "position": _at(place[0], place[1]),
				"yaw": _yaw(place[2]), "lines": lines})
			return


func _fixture_grid(energy: float, colour := Color(0, 0, 0, 0), dead_chance := 0.0) -> void:
	for x in range(2, size.x - 1, 4):
		for z in range(2, size.y - 1, 4):
			if not is_open(Vector2i(x, z)):
				continue
			var fixture := {"position": _metres(Vector2(x, z) + Vector2(0.5, 0.5)), "energy": energy}
			if colour.a > 0.0:
				fixture["colour"] = colour
			if _rng.randf() < dead_chance:
				fixture["dead"] = true
			fixtures.append(fixture)


func _sound(stream: String, powered: bool, volume_db: float) -> void:
	props.append({"kind": "sound", "position": _at(_frame["length"] * cell_size * 0.5, _middle_across(), 2.0), "yaw": 0.0,
		"stream": stream, "powered": powered, "volume": volume_db})


## The point on the wall beside a doorway, on the side away from the breaker box, at the given
## height, and the direction into the area; empty where there is no wall there.
func _beside_doorway(exit: Dictionary, height: float) -> Array:
	var side: Vector2i = exit["side"]
	var right := Vector2i(-side.y, side.x)
	var inside_point: Vector3 = exit["position"] - Vector3(side.x, 0.0, side.y) * cell_size * 0.5
	var inside := Vector2i(floori(inside_point.x / cell_size), floori(inside_point.z / cell_size))
	if is_open(inside + side - right) or not is_open(inside - right):
		return []
	return [exit["position"] - Vector3(right.x, 0.0, right.y) * 1.0 + Vector3.UP * height, Vector3(-side.x, 0.0, -side.y)]


## The end of a room with no doorway before its middle: [wall position along, inward sign].
func _clear_end(room: Array) -> Array:
	if _clear.has(_cell_at(room[1] - 0.6, _middle_across())):
		return [room[0], 1.0]
	return [room[1], -1.0]


# --- Transmission room (section 10) ----------------------------------------
#
# One room: the operator desk with the transmission terminal at one end, the line status panel
# on the wall above it; rows of line equipment racks; the cable entry duct at the far end.

const MEDIA_PACKS := 4
const TRANSMISSION_LINES := [["1", "ASYNCHRONOUS SERIAL", "9600 BIT/S"], ["2", "ASYNCHRONOUS SERIAL", "9600 BIT/S"],
	["3", "ASYNCHRONOUS SERIAL", "9600 BIT/S"], ["4", "ASYNCHRONOUS SERIAL", "9600 BIT/S"], ["5", "LEASED DIGITAL", "180 KB/S"]]


static func generate_transmission_room(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := _divided(seed_value, area_size, wanted, [], 3.0)
	layout.floor_colour = Color(0.36, 0.38, 0.4)
	layout.floor_tile_size = 0.6
	layout._furnish_transmission_room()
	return layout


func _furnish_transmission_room() -> void:
	var room: Array = _rooms[0]
	var mid := _middle_across()
	var across_end := _across_end()
	var s := cell_size
	var end := _clear_end(room)
	var desk: float = end[0]
	var inward: float = end[1]
	var facing := _facing(inward, 0.0)
	var lines := ["OUTGOING LINES", "", "LINE  CLASS                RATE        STATE"]
	for line: Array in TRANSMISSION_LINES:
		lines.append("%-5s %-20s %-11s IDLE" % line)
	lines.append_array(["", "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""])
	_place_terminal("TRANSMISSION TERMINAL", lines, [[desk + inward * 0.45, mid, facing], [desk + inward * 0.45, mid + 2.5, facing],
		[desk + inward * 0.45, mid - 2.5, facing], [desk + inward * 2.5, mid, facing]])
	# The line status panel: a lamp each for idle, busy and fault on every line.
	var panel := desk + inward * 0.05
	var panel_grey := Color(0.3, 0.31, 0.3)
	_put(panel, mid, 1.55, 0.1, 0.75, 1.7, panel_grey)
	_label(panel + inward * 0.051, mid, 2.2, facing, "LINE STATUS", 0.035, PLATE, panel_grey)
	for i in TRANSMISSION_LINES.size():
		var across := mid - 0.6 + i * 0.3
		_lamp(panel + inward * 0.056, across, 2.0, facing, LAMP_GREEN)
		_lamp(panel + inward * 0.056, across, 1.92, facing, LAMP_AMBER, false)
		_lamp(panel + inward * 0.056, across, 1.84, facing, LAMP_RED, false)
		_label(panel + inward * 0.051, across, 1.7, facing, "%s\n%s" % [TRANSMISSION_LINES[i][0], "MODEM" if i < 4 else "LEASED"], 0.022, PLATE, panel_grey)
	# Racks of line equipment and modems, in rows across the room.
	var near: float = room[0] + (3.2 if inward > 0 else 4.4)
	var far: float = room[1] - (4.4 if inward > 0 else 3.2)
	for row in _spread(near, far, 2.4):
		for across in _spread(s + 1.2, across_end - 1.2, 0.62):
			if not _floor_free(row - 0.5, row + 0.5, across - 0.3, across + 0.3):
				continue
			_put(row, across, 0.0, 1.0, 2.0, 0.6, RACK_GREY)
			for side in [-1.0, 1.0]:
				for k in 3:
					_lamp(row + side * 0.506, across - 0.15 + k * 0.15, 1.75, _facing(side, 0.0), [LAMP_GREEN, LAMP_AMBER, LAMP_GREEN][k], _rng.randf() < 0.7, true)
	# The cable entry: the outside lines come up through a duct in the floor.
	var entry: float = room[1] - 2.0 if inward > 0 else room[0] + 2.0
	for across in [mid, mid + 3.0, mid - 3.0]:
		if not _floor_free(entry - 0.8, entry + 0.8, across - 1.5, across + 1.5):
			continue
		_put(entry, across, 0.0, 1.4, 0.12, 2.8, Color(0.5, 0.5, 0.48))
		_put(entry, across, 0.12, 1.1, 0.005, 2.5, Color(0.03, 0.03, 0.03))
		_put(entry, across, 0.12, 0.5, ceiling_height - 0.5, 0.8, Color(0.1, 0.1, 0.11))
		var rack_end := desk + inward * 3.2
		_put((entry + rack_end) * 0.5, across, ceiling_height - 0.4, absf(entry - rack_end), 0.06, 0.6, Color(0.62, 0.62, 0.6))
		_label(entry - inward * 0.26, across, 1.6, _facing(-inward, 0.0), "INCOMING LINES", 0.05)
		break
	_fixture_grid(1.0)
	_sound("hum", true, -22.0)


# --- Index and catalogue room (section 11) ---------------------------------
#
# The index equipment room (drive cabinets in rows), and the reading room: shelves of printed
# ledgers along both long walls, a reading table, and the index terminal at the far end.

static func generate_index_room(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := _divided(seed_value, area_size, wanted, [0.45], 2.8)
	layout.floor_colour = Color(0.38, 0.37, 0.36)
	layout.floor_tile_size = 0.6
	layout._furnish_index_room()
	return layout


func _furnish_index_room() -> void:
	var equipment: Array = _rooms[0]
	var reading: Array = _rooms[1]
	var s := cell_size
	var across_end := _across_end()
	var mid := _middle_across()
	for row in _spread(equipment[0] + 1.2, equipment[1] - 1.2, 2.2):
		for across in _spread(s + 1.0, across_end - 1.0, 0.85):
			if not _floor_free(row - 0.4, row + 0.4, across - 0.4, across + 0.4):
				continue
			_put(row, across, 0.0, 0.8, 1.6, 0.8, CABINET_GREY)
			_lamp(row - 0.406, across - 0.2, 1.4, _facing(-1.0, 0.0), LAMP_GREEN)
			_lamp(row - 0.406, across - 0.12, 1.4, _facing(-1.0, 0.0), LAMP_AMBER, true, true)
	_label((equipment[0] + equipment[1]) * 0.5, s + 0.035, 2.1, _facing(0.0, 1.0), "INDEX SYSTEM", 0.08, PLATE, BOARD, true)
	var spines := [Color(0.35, 0.1, 0.08), Color(0.1, 0.2, 0.35), Color(0.15, 0.3, 0.15), Color(0.4, 0.35, 0.2)]
	var bay_placed := false
	for wall in [[s, 1.0], [across_end, -1.0]]:
		for run: Array in _wall_runs(reading, wall[0], wall[1], 0.35):
			if not bay_placed and run[1] - run[0] >= LEDGER_BAY + 1.2:
				_ledger_bay(run[0], wall[0], wall[1])
				bay_placed = true
				run = [run[0] + LEDGER_BAY + 0.2, run[1]]
			_shelving(run, wall[0], wall[1], 0.35, 2.1, 5, Vector3(0.06, 0.3, 0.25), 0.07, spines, Color(0.3, 0.25, 0.18))
	var table: float = (reading[0] + reading[1]) * 0.5
	if _floor_free(table - 1.6, table + 1.6, mid - 1.2, mid + 1.2):
		var wood := Color(0.4, 0.3, 0.2)
		_put(table, mid, 0.0, 2.4, 0.75, 1.0, wood)
		for chair in [[-0.6, -1.0], [0.6, -1.0], [-0.6, 1.0], [0.6, 1.0]]:
			_put(table + chair[0], mid + chair[1] * 0.75, 0.0, 0.45, 0.45, 0.45, wood.darkened(0.2))
			_put(table + chair[0], mid + chair[1] * 0.95, 0.45, 0.45, 0.45, 0.05, wood.darkened(0.2))
	var end := _clear_end(reading)
	var wall_at: float = end[0]
	var inward: float = end[1]
	var facing := _facing(inward, 0.0)
	_place_terminal("INDEX TERMINAL", ["INDEX ONLINE", "", "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""],
		[[wall_at + inward * 0.45, mid, facing], [wall_at + inward * 0.45, mid + 2.5, facing], [wall_at + inward * 0.45, mid - 2.5, facing]])
	_label(wall_at + inward * 0.035, mid, 2.2, facing, "INDEX LEDGERS", 0.07, PLATE, BOARD, true)
	_fixture_grid(0.9)
	_sound("hum", true, -26.0)


## The bay of the current edition of the index ledgers (docs/area_design.md section 11.2): a low
## case of one shelf at reading height, its volumes standing on it ("ledger_volume" props, by
## number from 0, each facing out), and a board above for their ranges ("ledger_board").
const LEDGER_VOLUMES := 8
const LEDGER_BAY := 1.6
const LEDGER_SPINE := Vector3(0.12, 0.34, 0.26)


func _ledger_bay(start: float, wall_across: float, inward: float) -> void:
	var depth := 0.35
	_put(start + LEDGER_BAY * 0.5, wall_across + inward * depth * 0.5, 0.0, LEDGER_BAY, 1.1, depth, Color(0.3, 0.25, 0.18))
	var facing := _facing(0.0, inward)
	var pitch := LEDGER_BAY / (LEDGER_VOLUMES + 1)
	# Numbered from the left as one faces the shelf.
	var rightward := (-facing).cross(Vector3.UP).dot(_facing(1.0, 0.0)) > 0.0
	for volume in LEDGER_VOLUMES:
		var along := start + pitch * ((volume + 1) if rightward else (LEDGER_VOLUMES - volume))
		props.append({"kind": "ledger_volume", "volume": volume, "yaw": _yaw(facing),
			"position": _at(along, wall_across + inward * (depth - LEDGER_SPINE.z * 0.5 - 0.02), 1.1)})
		_label(along, wall_across + inward * (depth + 0.005), 1.02, facing, str(volume + 1), 0.04)
	props.append({"kind": "ledger_board", "position": _at(start + LEDGER_BAY * 0.5, wall_across + inward * 0.04, 1.85), "yaw": _yaw(facing)})


# --- Cable vault and distribution frames (section 12) ----------------------
#
# The cable vault, where trays from three walls converge over two cable pits; the frame room,
# with rows of double-sided distribution frames of terminal blocks and jumper wires.

static func generate_cable_vault(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := _divided(seed_value, area_size, wanted, [0.4], 2.8)
	layout.floor_colour = Color(0.35, 0.35, 0.34)
	layout.floor_tile_size = 1000.0
	layout.wall_colour = Color(0.55, 0.55, 0.53)
	layout.ceiling_colour = Color(0.5, 0.5, 0.48)
	layout.ceiling_tile_size = 0.0
	layout._furnish_cable_vault()
	return layout


## The terminal blocks of the distribution frames (docs/area_design.md section 12.2), in order:
## {"position" (centre of the block's face), "yaw" (facing out)}. Each frame face is a row:
## {"first", "count" (its slots), "yaw", "plate" and "plate_yaw" (where its plate hangs, at the
## row's end), "face" (centre of the face) and "length"}. The building gives the blocks their
## lines (Lines).
var frame_slots: Array[Dictionary] = []
var frame_rows: Array[Dictionary] = []
const FRAME_BLOCK := Vector3(0.1, 0.05, 0.04)
const FRAME_LEVELS := 8
const FRAME_PER_LEVEL := 8


func _furnish_cable_vault() -> void:
	var vault: Array = _rooms[0]
	var frame_room: Array = _rooms[1]
	var s := cell_size
	var across_end := _across_end()
	var mid := _middle_across()
	var middle: float = (vault[0] + vault[1]) * 0.5
	var tray_height := ceiling_height - 0.45
	var tray := Color(0.62, 0.62, 0.6)
	var cable := Color(0.12, 0.12, 0.13)
	for across in [mid - 1.6, mid + 1.6]:
		if _floor_free(middle - 0.8, middle + 0.8, across - 0.8, across + 0.8):
			_put(middle, across, 0.0, 1.4, 0.1, 1.4, Color(0.45, 0.45, 0.43))
			_put(middle, across, 0.1, 1.2, 0.005, 1.2, Color(0.02, 0.02, 0.02))
			_put(middle, across, 0.1, 0.5, tray_height - 0.1, 0.5, cable)
	_put((vault[0] + middle) * 0.5, mid, tray_height, middle - vault[0], 0.06, 0.5, tray)
	_put((vault[0] + middle) * 0.5, mid, tray_height + 0.06, middle - vault[0], 0.06, 0.4, cable)
	_put(middle, mid, tray_height, 0.5, 0.06, across_end - s, tray)
	_put(middle, mid, tray_height + 0.06, 0.4, 0.06, across_end - s - 0.2, cable)
	var blocks := _group(FRAME_BLOCK.x, FRAME_BLOCK.y, FRAME_BLOCK.z, Color(0.85, 0.84, 0.78))
	for across in _spread(s + 1.0, across_end - 1.0, 1.8):
		var sections := []
		var along: float = frame_room[0] + 1.0
		while along + 1.0 <= frame_room[1] - 1.0:
			if _floor_free(along, along + 1.0, across - 0.2, across + 0.2):
				sections.append(along)
				_put(along + 0.5, across, 0.0, 1.0, 2.4, 0.3, Color(0.25, 0.26, 0.27))
			along += 1.0
		if sections.is_empty():
			continue
		# Each face of the frame is a row of blocks, read section by section from the left as one
		# faces it, each section from its top level down and from the left.
		for side in [-1.0, 1.0]:
			var facing := _facing(0.0, side)
			var rightward := (-facing).cross(Vector3.UP).dot(_facing(1.0, 0.0)) > 0.0
			var order: Array = sections if rightward else sections.duplicate()
			if not rightward:
				order.reverse()
			var first := frame_slots.size()
			for section: float in order:
				for level in range(FRAME_LEVELS - 1, -1, -1):
					for k in FRAME_PER_LEVEL:
						var at: float = section + 0.0625 + (k if rightward else FRAME_PER_LEVEL - 1 - k) * 0.125
						_place(blocks, at, across + side * 0.17, 0.5 + level * 0.22)
						frame_slots.append({"position": _at(at, across + side * (0.17 + FRAME_BLOCK.z * 0.5), 0.5 + level * 0.22), "yaw": _yaw(facing)})
			var start: float = sections.front()
			var end: float = sections.back() + 1.0
			frame_rows.append({"first": first, "count": frame_slots.size() - first, "yaw": _yaw(facing),
				"plate": _at(start - 0.02, across + side * 0.08, 2.15), "plate_yaw": _yaw(_facing(-1.0, 0.0)),
				"face": _at((start + end) * 0.5, across + side * 0.2, 1.3), "length": end - start})
	_fixture_grid(0.55)
	_sound("hum", true, -18.0)


# --- Tape and media vault (section 13) -------------------------------------
#
# The vault: rows of double-sided steel shelving holding the cartridges, numbered by volume; the
# reading station at the far end: tape drives and the media terminal. A locked area.
# ponytail: the vault door is the ordinary sliding door, locked; a heavy vault door is to follow.

static func generate_media_vault(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := _divided(seed_value, area_size, wanted, [0.8], 3.0)
	layout.floor_colour = Color(0.4, 0.41, 0.42)
	layout.floor_tile_size = 0.6
	layout.wall_colour = Color(0.62, 0.63, 0.63)
	layout._furnish_media_vault()
	return layout


func _furnish_media_vault() -> void:
	var vault: Array = _rooms[0]
	var station: Array = _rooms[1]
	var s := cell_size
	var across_end := _across_end()
	var mid := _middle_across()
	var tapes := _group(TAPE_SIZE.x, TAPE_SIZE.y, TAPE_SIZE.z, Color(0.15, 0.15, 0.17))
	var volume := 1
	var row := 0
	for across in _spread(s + 1.2, across_end - 1.2, 2.2):
		var first := -1.0
		var first_volume := volume
		var along: float = vault[0] + 1.0
		while along + 1.0 <= vault[1] - 1.0:
			if _floor_free(along, along + 1.0, across - 0.35, across + 0.35):
				first = along if first < 0.0 else first
				_put(along + 0.5, across, 0.0, 1.0, 2.2, 0.6, Color(0.55, 0.57, 0.58))
				for side in [-1.0, 1.0]:
					for level in 5:
						for k in 16:
							_place(tapes, along + 0.03 + k * 0.0625, across + side * (0.3 - TAPE_SIZE.z * 0.5 + 0.005), 0.3 + level * 0.4 + TAPE_SIZE.y * 0.5)
							volume += 1
			along += 1.0
		if first >= 0.0:
			row += 1
			_label(first - 0.01, across, 1.9, _facing(-1.0, 0.0), "ROW %d\nVOLUMES\n%06d-%06d" % [row, first_volume, volume - 1], 0.04)
	var end := _clear_end(station)
	var wall_at: float = end[0]
	var inward: float = end[1]
	var facing := _facing(inward, 0.0)
	for across in [mid - 2.4, mid - 1.6, mid + 1.6]:
		if _floor_free(wall_at + inward * 0.1, wall_at + inward * 0.9, across - 0.35, across + 0.35):
			_put(wall_at + inward * 0.45, across, 0.0, 0.8, 1.6, 0.7, CABINET_GREY)
			_put(wall_at + inward * 0.86, across, 1.1, 0.01, 0.04, 0.3, Color(0.03, 0.03, 0.03))
			_lamp(wall_at + inward * 0.856, across + 0.25, 1.3, facing, LAMP_GREEN)
	_place_terminal("MEDIA TERMINAL", ["TAPE DRIVES READY", "NO VOLUME MOUNTED", "", "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""],
		[[wall_at + inward * 0.45, mid, facing], [wall_at + inward * 0.45, mid + 3.0, facing], [wall_at + inward * 0.45, mid - 3.6, facing],
		[wall_at + inward * 0.45, mid + 4.5, facing]])
	# Tubes run down every aisle, so the 2.2 m shelving shades no row; the station has rows 3 m apart.
	var rows := _spread(s + 1.2, across_end - 1.2, 2.2)
	var lit: Array = [[vault, []], [station, _spread(s + 0.5, across_end - 0.5, 3.0)]]
	if not rows.is_empty():
		for i in rows.size() + 1:
			lit[0][1].append(rows[0] - 1.1 + i * 2.2)
	for room: Array in lit:
		var along: float = room[0][0] + 1.5
		while along < room[0][1] - 0.5:
			for across: float in room[1]:
				if is_open(_cell_at(along, across)):
					fixtures.append({"position": _at(along, across), "energy": 0.6})
			along += 3.0
	_sound("fan", false, -28.0)


# --- Battery and switchgear room (section 14) ------------------------------
#
# The battery room: rows of lead-acid cells on low racks joined by bus bars, an eyewash station by
# the door, warning boards and extract grilles; the switchgear room: a cabinet per feeder.

static func generate_battery_room(seed_value: int, plan: BuildingPlan, area: Dictionary, wanted: Array) -> AreaLayout:
	var layout := _divided(seed_value, area["footprint"].size, wanted, [0.55], 3.0)
	layout.floor_colour = Color(0.4, 0.4, 0.39)
	layout.floor_tile_size = 1000.0
	layout._furnish_battery_room(plan.fed_areas(area))
	return layout


func _furnish_battery_room(fed: Array) -> void:
	var batteries: Array = _rooms[0]
	var switchgear: Array = _rooms[1]
	var s := cell_size
	var across_end := _across_end()
	var cell_bodies := _group(0.2, 0.36, 0.26, Color(0.06, 0.06, 0.06))
	var positive := _group(0.04, 0.04, 0.04, Color(0.75, 0.1, 0.08))
	var negative := _group(0.04, 0.04, 0.04, Color(0.22, 0.22, 0.22))
	for across in _spread(s + 1.4, across_end - 1.4, 1.8):
		var along: float = batteries[0] + 1.0
		while along + 1.0 <= batteries[1] - 1.0:
			if _floor_free(along, along + 1.0, across - 0.4, across + 0.4):
				_put(along + 0.5, across, 0.0, 1.0, 0.3, 0.8, Color(0.3, 0.3, 0.3))
				for k in 4:
					for depth in [-0.17, 0.17]:
						_place(cell_bodies, along + 0.125 + k * 0.25, across + depth, 0.48)
						_place(positive, along + 0.075 + k * 0.25, across + depth, 0.68)
						_place(negative, along + 0.175 + k * 0.25, across + depth, 0.68)
				_put(along + 0.5, across, 0.7, 1.0, 0.04, 0.06, Color(0.72, 0.45, 0.2))
			along += 1.0
	var room_length: float = batteries[1] - batteries[0]
	var warnings := ["DANGER\nBATTERY ACID", "DANGER\nHIGH VOLTAGE", "NO NAKED\nFLAMES"]
	for i in warnings.size():
		var along: float = batteries[0] + room_length * (i + 1) / 4.0
		if not _clear.has(_cell_at(along, s + 0.5)):
			_label(along, s + 0.035, 1.7, _facing(0.0, 1.0), warnings[i], 0.06, INK, AreaLayout.WARNING_YELLOW, true)
	for wall in [[s, 1.0], [across_end, -1.0]]:
		for along in _spread(batteries[0] + 0.5, batteries[1] - 0.5, 3.0):
			_put(along, wall[0] + wall[1] * 0.03, 2.5, 0.6, 0.3, 0.06, Color(0.25, 0.25, 0.25))
	if not exits.is_empty():
		var beside := _beside_doorway(exits[0], 1.2)
		if not beside.is_empty():
			var point: Vector3 = beside[0]
			var inward: Vector3 = beside[1]
			solids.append({"centre": point + inward * 0.1, "size": Vector3(0.4, 0.5, 0.2), "yaw": _yaw(inward), "colour": Color(0.1, 0.55, 0.25)})
			signs.append({"text": "EYEWASH", "position": point + inward * 0.035 + Vector3.UP * 0.45, "yaw": _yaw(inward), "glyph_height": 0.06,
				"ink": Color(0.95, 0.95, 0.95), "background": Color(0.1, 0.55, 0.25), "board": true})
	# A cabinet per feeder down the switchgear room; where there are more feeders than cabinets, a
	# cabinet feeds several.
	var slots := []
	for wall in [[s, 1.0], [across_end, -1.0]]:
		for along in _spread(switchgear[0] + 0.3, switchgear[1] - 0.3, 0.9):
			if _floor_free(along - 0.4, along + 0.4, wall[0] + wall[1] * 0.1, wall[0] + wall[1] * 1.1):
				slots.append([along, wall[0], wall[1]])
	var per_cabinet := maxi(ceili(fed.size() / float(maxi(slots.size(), 1))), 1)
	for i in mini(slots.size(), ceili(fed.size() / float(per_cabinet))):
		var slot: Array = slots[i]
		var facing := _facing(0.0, slot[2])
		_put(slot[0], slot[1] + slot[2] * 0.3, 0.0, 0.8, 2.0, 0.6, CABINET_GREY)
		var label := ["FEEDER %02d" % (i + 1)]
		for area: Dictionary in fed.slice(i * per_cabinet, (i + 1) * per_cabinet):
			label.append("%s L%d" % [area["designation"], area["level"]])
		_label(slot[0], slot[1] + slot[2] * 0.602, 1.55, facing, "\n".join(label), 0.035)
		_lamp(slot[0] + 0.25, slot[1] + slot[2] * 0.606, 1.85, facing, LAMP_GREEN)
	_fixture_grid(1.0)
	_sound("hum", false, -16.0)


# --- Media handling room (section 15) --------------------------------------
#
# The anteroom (bench, shoe-cover dispenser) and the clean room: benches with duplicating units
# along one long wall, racks of spare portable drives and shelves of blank tapes along the other,
# and the duplication station at the far end. White, bright and seamless.
# The room has one doorway (the plan attaches nothing else to it), and the anteroom is laid
# against the wall it is in, so the anteroom is a passage between two doors: the doorway, and a
# sliding door into the clean room, interlocked with it so only one is open at a time.

static func generate_media_handling(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := AreaLayout.new()
	layout._begin(seed_value, area_size)
	layout.ceiling_height = 2.7
	layout._mirrored_frame(wanted[0]["side"] if not wanted.is_empty() else Vector2i.ZERO)
	layout._carve_rooms([0.15])
	# One cell of the two-cell opening is walled again; the door stands in the other, under a lintel.
	var shut: Vector2i = layout._openings[1]
	layout.cells[shut.y * layout.size.x + shut.x] = CELL_SOLID
	var door := (Vector2(layout._openings[0]) + Vector2(0.5, 0.5)) * layout.cell_size
	var through := layout._facing(1.0, 0.0)
	layout.inner_doors.append({"position": Vector3(door.x, 0.0, door.y), "yaw": _yaw(through),
		"interlock": wanted[0]["doorway"] if not wanted.is_empty() else -1})
	var head := layout.ceiling_height - SlidingDoor.OPENING_HEIGHT
	layout.solids.append({"centre": Vector3(door.x, SlidingDoor.OPENING_HEIGHT + head * 0.5, door.y),
		"size": Vector3(layout.cell_size, head, layout.cell_size), "yaw": 0.0, "colour": Color(0.88, 0.88, 0.86)})
	layout._apply_exits(wanted)
	layout._clear = layout._exit_clearance()
	layout.floor_colour = Color(0.82, 0.82, 0.8)
	layout.floor_tile_size = 1000.0
	layout.wall_colour = Color(0.88, 0.88, 0.86)
	layout.ceiling_colour = Color(0.92, 0.92, 0.9)
	layout._furnish_media_handling()
	return layout


func _furnish_media_handling() -> void:
	var ante: Array = _rooms[0]
	var clean: Array = _rooms[1]
	var s := cell_size
	var across_end := _across_end()
	var mid := _middle_across()
	var metal := Color(0.7, 0.71, 0.72)
	for across in _spread(s + 1.0, across_end - 1.0, 2.5):
		if _floor_free(ante[0] + 0.6, ante[0] + 1.2, across - 0.9, across + 0.9):
			_put(ante[0] + 0.9, across, 0.0, 0.4, 0.45, 1.6, metal)
			break
	var ante_middle: float = (ante[0] + ante[1]) * 0.5
	if not _clear.has(_cell_at(ante_middle, s + 0.5)):
		_put(ante_middle, s + 0.08, 1.0, 0.4, 0.5, 0.16, Color(0.95, 0.95, 0.95))
		_label(ante_middle, s + 0.035, 1.65, _facing(0.0, 1.0), "SHOE COVERS", 0.05)
	for run in _wall_runs(clean, s, 1.0, 0.8):
		_put((run[0] + run[1]) * 0.5, s + 0.4, 0.0, run[1] - run[0], 0.9, 0.8, metal)
		for along in _spread(run[0], run[1], 1.5):
			_put(along, s + 0.3, 0.9, 0.5, 0.25, 0.4, Color(0.85, 0.85, 0.83))
			_put(along, s + 0.505, 1.0, 0.25, 0.015, 0.01, Color(0.05, 0.05, 0.05))
			_lamp(along + 0.18, s + 0.506, 1.08, _facing(0.0, 1.0), LAMP_GREEN)
			# A spare disk pack on the bench beside each unit, to be taken (design specification §2.2.3).
			if props.filter(func(p: Dictionary) -> bool: return p["kind"] == "disk_pack").size() < MEDIA_PACKS:
				props.append({"kind": "disk_pack", "position": _at(along - 0.5, s + 0.4, 0.9), "yaw": 0.0})
	var runs := _wall_runs(clean, across_end, -1.0, 0.4)
	for i in runs.size():
		if i % 2 == 0:
			_shelving(runs[i], across_end, -1.0, 0.4, 1.9, 5, Vector3(0.15, 0.05, 0.2), 0.17, [Color(0.3, 0.32, 0.35), Color(0.25, 0.27, 0.3)], metal)
		else:
			_shelving(runs[i], across_end, -1.0, 0.4, 1.9, 5, TAPE_SIZE, 0.035, [Color(0.85, 0.85, 0.82)], metal)
	var end := _clear_end(clean)
	var wall_at: float = end[0]
	var inward: float = end[1]
	var facing := _facing(inward, 0.0)
	_place_terminal("DUPLICATION STATION", ["DRIVE BAY EMPTY", "TAPE DRIVE EMPTY", "", "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""],
		[[wall_at + inward * 0.45, mid, facing], [wall_at + inward * 0.45, mid + 2.5, facing], [wall_at + inward * 0.45, mid - 2.5, facing]])
	_fixture_grid(1.3)
	_sound("fan", true, -26.0)


# --- Maintenance workshop and spares store (section 16) --------------------
#
# The workshop: heavy benches with vices along the long walls, tool boards above them with the
# painted outline of each tool (a few tools out); the spares store behind a wire-mesh partition
# with a counter and a gate: shelving of labelled parts bins. No terminal.

static func generate_maintenance_workshop(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := _divided(seed_value, area_size, wanted, [], 3.2)
	layout.floor_colour = Color(0.45, 0.45, 0.43)
	layout.floor_tile_size = 1000.0
	layout._furnish_workshop()
	return layout


func _furnish_workshop() -> void:
	var room: Array = _rooms[0]
	var s := cell_size
	var across_end := _across_end()
	var mid := _middle_across()
	var length: float = room[1] - room[0]
	# The partition, where its line crosses no doorway.
	var partition: float = room[0] + length * 0.65
	for fraction in [0.65, 0.6, 0.7, 0.55, 0.75, 0.5]:
		var at: float = room[0] + length * fraction
		var crossed := false
		var across := s
		while across <= across_end:
			crossed = crossed or _clear.has(_cell_at(at, across))
			across += 0.5
		if not crossed:
			partition = at
			break
	var counter := [mid - 1.0, mid + 1.0]
	var gate := [mid + 1.2, mid + 2.2]
	var mesh := Color(0.35, 0.36, 0.36, 0.3)
	for piece in [[s, counter[0], 0.0], [counter[1], gate[0], 0.0], [gate[1], across_end, 0.0], [counter[0], counter[1], 2.0], [gate[0], gate[1], 2.1]]:
		if piece[1] - piece[0] < 0.05:
			continue
		var height: float = ceiling_height - piece[2]
		_put(partition, (piece[0] + piece[1]) * 0.5, piece[2], 0.03, height, piece[1] - piece[0], mesh)
		var bars := _group(0.02, height, 0.015, Color(0.3, 0.31, 0.31))
		for across in _spread(piece[0], piece[1], 0.1):
			_place(bars, partition, across, piece[2] + height * 0.5)
	_put(partition, mid, 0.0, 0.7, 1.0, 2.0, Color(0.4, 0.35, 0.28))
	_label(partition - 0.36, mid, 2.3, _facing(-1.0, 0.0), "SPARES STORE", 0.07, PLATE, BOARD, true)
	# Benches with vices, and tool boards above them.
	var workshop := [room[0], partition - 0.6]
	var outlines := _group(0.05, 0.32, 0.004, Color(0.12, 0.12, 0.12))
	var tools := _group(0.035, 0.3, 0.025, Color(0.45, 0.2, 0.1))
	for wall in [[s, 1.0], [across_end, -1.0]]:
		for run in _wall_runs(workshop, wall[0], wall[1], 0.9):
			for along in _spread(run[0], run[1], 2.2):
				_put(along, wall[0] + wall[1] * 0.45, 0.0, 1.9, 0.85, 0.9, Color(0.38, 0.32, 0.24))
				_put(along + 0.7, wall[0] + wall[1] * 0.82, 0.85, 0.2, 0.15, 0.25, Color(0.2, 0.25, 0.3))
				_put(along, wall[0] + wall[1] * 0.015, 1.2, 1.8, 1.0, 0.03, Color(0.78, 0.76, 0.68))
				for k in 7:
					_place(outlines, along - 0.75 + k * 0.25, wall[0] + wall[1] * 0.032, 1.75)
					if _rng.randf() < 0.8:
						_place(tools, along - 0.75 + k * 0.25, wall[0] + wall[1] * 0.045, 1.75)
	_put((room[0] + partition) * 0.5, mid, 0.0, partition - room[0] - 1.0, 0.004, 1.4, Color(0.55, 0.55, 0.52))
	# Shelving of parts bins in rows across the store.
	var bins := [_group(0.4, 0.15, 0.28, Color(0.15, 0.3, 0.6)), _group(0.4, 0.15, 0.28, Color(0.85, 0.7, 0.1))]
	var tags := _group(0.004, 0.04, 0.12, Color(0.95, 0.95, 0.92))
	for row in _spread(partition + 1.3, room[1] - 0.8, 1.9):
		var along_from := -1.0
		for across in _spread(s + 0.6, across_end - 0.6, 1.0):
			if not _floor_free(row - 0.3, row + 0.3, across - 0.5, across + 0.5):
				continue
			_put(row, across, 0.0, 0.5, 2.0, 1.0, Color(0.5, 0.52, 0.52))
			for side in [-1.0, 1.0]:
				for level in 4:
					for k in 3:
						var bin_across: float = across - 0.33 + k * 0.33
						var height := 0.3 + level * 0.45
						_place(bins[_rng.randi_range(0, 1)], row + side * 0.06, bin_across, height)
						_place(tags, row + side * 0.262, bin_across, height)
	# Fluorescent over the benches; the store dimmer.
	for along in _spread(room[0], room[1], 5.0):
		for across in _spread(s, across_end, 5.0):
			fixtures.append({"position": _at(along, across), "energy": 1.1 if along < partition else 0.55})


# --- Staff facilities (section 17) -----------------------------------------
#
# The canteen (tables with their chairs pushed in, the serving counter shuttered), the locker
# room (rows of closed lockers, benches between) and the washroom (basins and mirrors along one
# wall, cubicles along the other). Warm light, a few tubes dead; nearly silent.

static func generate_staff_facilities(seed_value: int, area_size: Vector2i, wanted: Array) -> AreaLayout:
	var layout := _divided(seed_value, area_size, wanted, [0.5, 0.78], 2.7)
	layout.floor_colour = Color(0.5, 0.46, 0.4)
	layout.floor_tile_size = 0.3
	layout.wall_colour = Color(0.8, 0.75, 0.66)
	layout._furnish_staff_facilities()
	return layout


func _furnish_staff_facilities() -> void:
	var canteen: Array = _rooms[0]
	var lockers: Array = _rooms[1]
	var washroom: Array = _rooms[2]
	var s := cell_size
	var across_end := _across_end()
	var mid := _middle_across()
	if _floor_free(canteen[0] + 0.1, canteen[0] + 1.0, mid - 2.6, mid + 2.6):
		_put(canteen[0] + 0.4, mid, 0.0, 0.7, 1.0, 5.0, Color(0.6, 0.6, 0.6))
		_put(canteen[0] + 0.05, mid, 1.0, 0.06, 1.2, 5.0, Color(0.45, 0.46, 0.46))
		var slats := _group(0.012, 0.012, 5.0, Color(0.3, 0.31, 0.31))
		for k in 11:
			_place(slats, canteen[0] + 0.085, mid, 1.05 + k * 0.105)
		_label(canteen[0] + 0.09, mid, 2.38, _facing(1.0, 0.0), "CANTEEN", 0.07, INK, Color(0.85, 0.8, 0.7), true)
	var table_top := Color(0.7, 0.66, 0.58)
	var seats := _group(0.42, 0.04, 0.42, Color(0.35, 0.3, 0.25))
	var backs := _group(0.04, 0.4, 0.42, Color(0.35, 0.3, 0.25))
	for along in _spread(canteen[0] + 2.0, canteen[1] - 0.8, 2.6):
		for across in _spread(s + 0.8, across_end - 0.8, 2.3):
			if not _floor_free(along - 1.0, along + 1.0, across - 1.0, across + 1.0):
				continue
			_put(along, across, 0.0, 0.8, 0.75, 1.6, table_top)
			for side in [-1.0, 1.0]:
				for offset in [-0.4, 0.4]:
					_place(seats, along + side * 0.35, across + offset, 0.45)
					_place(backs, along + side * 0.58, across + offset, 0.67)
	var locker_doors := _group(0.01, 1.7, 0.004, Color(0.25, 0.27, 0.28))
	for across in _spread(s + 0.9, across_end - 0.9, 2.6):
		var along: float = lockers[0] + 0.8
		while along + 1.2 <= lockers[1] - 0.8:
			if _floor_free(along, along + 1.2, across - 0.5, across + 0.5):
				_put(along + 0.6, across, 0.0, 1.2, 1.8, 1.0, Color(0.5, 0.56, 0.58))
				for k in 4:
					for side in [-1.0, 1.0]:
						_place(locker_doors, along + k * 0.4, across + side * 0.502, 0.95)
				if _floor_free(along, along + 1.2, across + 1.1, across + 1.5):
					_put(along + 0.6, across + 1.3, 0.0, 1.2, 0.45, 0.35, Color(0.55, 0.42, 0.28))
			along += 1.2
	var porcelain := Color(0.92, 0.92, 0.9)
	for run in _wall_runs(washroom, s, 1.0, 0.5):
		_put((run[0] + run[1]) * 0.5, s + 0.01, 1.2, run[1] - run[0], 0.7, 0.02, Color(0.72, 0.8, 0.84))
		for along in _spread(run[0], run[1], 0.8):
			_put(along, s + 0.15, 0.0, 0.2, 0.8, 0.2, porcelain)
			_put(along, s + 0.25, 0.8, 0.5, 0.15, 0.45, porcelain)
	for run in _wall_runs(washroom, across_end, -1.0, 1.5):
		var stalls := _spread(run[0], run[1], 1.0)
		for along: float in stalls:
			_put(along - 0.5, across_end - 0.75, 0.15, 0.04, 1.8, 1.5, Color(0.6, 0.62, 0.6))
			_put(along, across_end - 1.48, 0.15, 0.92, 1.8, 0.04, Color(0.55, 0.57, 0.55))
		if not stalls.is_empty():
			_put(stalls.back() + 0.5, across_end - 0.75, 0.15, 0.04, 1.8, 1.5, Color(0.6, 0.62, 0.6))
	_fixture_grid(0.9, Color(1.0, 0.86, 0.68), 0.2)


# --- Sector gate (section 18) ----------------------------------------------
#
# The checkpoint between two sectors: a long room entered at each end from its sector through an
# ordinary door, and across its middle a wall with the large door (GateDoor) in an opening 5 m wide
# and 4 m high, its leaves parting into the wall either side. Above the door on each face, the name
# of the sector beyond.

## The gate door: { "position", "yaw" (local Z through it), "beyond": [sector seen from -Z, from +Z],
## "doorway": the plan doorway into each half }, or empty.
var gate_door := {}

const GATE_OPENING_CELLS := 4
## The height of the gate door's opening, m (GateDoor).
const GATE_OPENING_HEIGHT := 4.0


static func generate_sector_gate(seed_value: int, plan: BuildingPlan, area: Dictionary, wanted: Array) -> AreaLayout:
	var layout := _divided(seed_value, area["footprint"].size, wanted, [], BuildingPlan.STOREY_HEIGHT - SLAB)
	# Self-powered: no breaker box, and no sector's circuit.
	layout.has_breaker = false
	layout.floor_colour = Color(0.4, 0.4, 0.38)
	layout.floor_tile_size = 1000.0
	var length: int = layout._frame["length"]
	var breadth: int = layout._frame["breadth"]
	var cell: Callable = layout._frame["cell"]
	var s := layout.cell_size
	var middle := length / 2
	var first_open := (breadth - GATE_OPENING_CELLS) / 2
	for across in range(1, breadth - 1):
		if across < first_open or across >= first_open + GATE_OPENING_CELLS:
			var here: Vector2i = cell.call(middle, across)
			layout.cells[here.y * layout.size.x + here.x] = CELL_SOLID
	var centre := layout._at((middle + 0.5) * s, breadth * s * 0.5)
	var head := layout.ceiling_height - GATE_OPENING_HEIGHT
	layout.solids.append({"centre": centre + Vector3.UP * (GATE_OPENING_HEIGHT + head * 0.5),
		"size": Vector3(GATE_OPENING_CELLS * s, head, s), "yaw": layout._lengthwise(), "colour": layout.wall_colour})
	# The sector beyond each face: seen from the low end of the room (local -Z), the sector at the high end.
	var through := layout._facing(1.0, 0.0)
	var beyond := ["", ""]
	for exit in layout.exits:
		var doorway: Dictionary = plan.doorways[exit["doorway"]]
		var other: Dictionary = plan.areas[doorway["b"] if doorway["a"] == area["id"] else doorway["a"]]
		var high: bool = (exit["position"] - centre).dot(through) > 0.0
		beyond[0 if high else 1] = BuildingPlan.sector_name(other["sector"])
	layout.gate_door = {"position": centre, "yaw": _yaw(through), "beyond": beyond}
	layout._fixture_grid(0.9)
	return layout
