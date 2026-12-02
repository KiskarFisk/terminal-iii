class_name BuildingPlan
extends RefCounted
## The plan of the whole building, generated deterministically from the building seed:
## which areas exist, of what kind, on which levels, where their footprints lie, and
## where doorways join them. Plain data only, so it can be verified headless; each
## area's interior is generated separately, when the area is built (design
## specification section 3.3).
##
## All levels share one grid of cells (AreaLayout cell size). An area occupies its
## footprint on every level from `level` to `level + levels - 1`: stair cores span
## several levels, and an area taller than one storey spans two. Areas on the same
## level never overlap.
##
## The building is divided into sectors (design specification section 3.2.3), laid out one after
## another as a chain across a grid. Each sector is grown in turn: the first from the control room,
## each later one from a sector gate leading out of the sector before it, on a floor the seed
## chooses. Within a sector, placement grows outward: a stair core beside its first area rising
## through every level, then every other area attached to the side of one of the sector's areas
## already placed on its level, with a doorway in the shared wall; where two of them touch without a
## doorway, one is sometimes added, forming loops; service tunnels routed between them; and last its
## plant room on the plant level, beside a stair core reaching down from the ground floor. A sector
## stands in its own column: no area of it lies over or under another sector's, on any level.
## Every battery room feeds its sector's floor.

## Kind -> { "size_min", "size_max" (cells, including the area's own outer wall), "levels" }.
const KINDS := {
	"control_room": {"size_min": Vector2i(20, 18), "size_max": Vector2i(24, 22), "levels": 1},
	"plant_room": {"size_min": Vector2i(36, 24), "size_max": Vector2i(44, 30), "levels": 2},
	"stair_core": {"size_min": Vector2i(10, 10), "size_max": Vector2i(10, 10), "levels": 0},
	## A goods lift's shaft and the lobby round it, beside each plant room (docs/area_design.md section 6.4).
	"goods_lift": {"size_min": Vector2i(10, 10), "size_max": Vector2i(10, 10), "levels": 0},
	"office_corridors": {"size_min": Vector2i(24, 16), "size_max": Vector2i(36, 24), "levels": 1},
	"staff_facilities": {"size_min": Vector2i(16, 14), "size_max": Vector2i(22, 18), "levels": 1},
	"maintenance_workshop": {"size_min": Vector2i(18, 16), "size_max": Vector2i(26, 22), "levels": 1},
	"index_room": {"size_min": Vector2i(16, 14), "size_max": Vector2i(20, 18), "levels": 1},
	"transmission_room": {"size_min": Vector2i(16, 14), "size_max": Vector2i(20, 18), "levels": 1},
	"media_handling": {"size_min": Vector2i(16, 14), "size_max": Vector2i(22, 18), "levels": 1},
	"battery_room": {"size_min": Vector2i(16, 12), "size_max": Vector2i(22, 16), "levels": 1},
	"climate_plant": {"size_min": Vector2i(22, 18), "size_max": Vector2i(30, 24), "levels": 1},
	"fire_suppression": {"size_min": Vector2i(18, 14), "size_max": Vector2i(24, 18), "levels": 1},
	"cable_vault": {"size_min": Vector2i(16, 14), "size_max": Vector2i(22, 18), "levels": 1},
	"media_vault": {"size_min": Vector2i(20, 16), "size_max": Vector2i(28, 22), "levels": 1},
	## Sizes follow from the grid of halls (AreaLayout.storage_set_size()): three or four columns, two or three rows.
	"storage_set": {"size_min": Vector2i(34, 118), "size_max": Vector2i(44, 174), "levels": 1},
	## The checkpoint between two sectors (docs/area_design.md section 18): about 19 m by 10 m inside,
	## laid lengthwise from one sector to the next, wide enough for the large door's leaves to part into its walls.
	"sector_gate": {"size_min": Vector2i(17, 10), "size_max": Vector2i(17, 10), "levels": 1},
}
## Test configuration (design notes: a step toward the real size, still to grow). Levels 0 to
## LEVEL_COUNT - 1 above ground; the plant level below them.
const LEVEL_COUNT := 3
## The plant level: the floor of the plant rooms, two storeys below ground, their hall filling both
## basement storeys (docs/area_design.md section 4.1). Nothing else stands there but the cores down.
const PLANT_LEVEL := -2
## Sectors in the building (design specification section 3.2.3). Every sector is self-contained, so
## the count may be raised.
const SECTOR_COUNT := 2
## In every sector, besides a battery and switchgear room on each floor: its climate plant, two fire
## suppression plants protecting the sector alone, and two stair cores (the first beside the sector's
## first area), and a cable vault, so every terminal has a frame in its sector. The plant room's core
## follows from the plant room.
const PER_SECTOR := {"climate_plant": 1, "fire_suppression": 2, "stair_core": 2, "cable_vault": 1}
## Placed each in whichever sector has the least load so far, so that the sectors' loads stay even:
## three storage sets (section 2), the office corridors, three transmission rooms, cable vaults and a
## media handling room, with the additional slots.
const SHARED := {"storage_set": 3, "office_corridors": 6, "transmission_room": 3, "cable_vault": 4 - SECTOR_COUNT, "media_handling": 1}
## In the first sector, from the shared kinds: what opening the first gate needs, a storage set to
## hold its access file and a media handling room to decrypt it (design specification section 3.2.3).
const FIRST_SECTOR := ["storage_set", "media_handling"]
## Chance that a gate after the first starts locked; the first always does.
const GATE_LOCK_CHANCE := 0.5
## One in the building, in the first sector: the control room and, near it, the index room.
const UNIQUE_KINDS := ["control_room", "index_room"]
## The least of each kind in the whole building (plant rooms and goods lifts follow from the sectors).
## Media vaults stand in some sectors, never in every one (but in the one sector of a building of one).
const REQUIRED := {"control_room": 1, "index_room": 1, "media_vault": 1,
	"battery_room": LEVEL_COUNT * SECTOR_COUNT, "climate_plant": SECTOR_COUNT, "fire_suppression": 2 * SECTOR_COUNT,
	"stair_core": 2 * SECTOR_COUNT, "sector_gate": SECTOR_COUNT - 1,
	"storage_set": 3, "office_corridors": 6, "transmission_room": 3, "cable_vault": 4, "media_handling": 1}
## Additional slots: workshops and staff facilities (docs/area_design.md sections 16 and 17), and
## further office corridors.
const ADDITIONAL_SLOTS := 10
## Each plant room: six units of 500 kW. It serves its sector's battery rooms, one to a floor, whose
## districts together never draw more than this.
const PLANT_CAPACITY := 3000.0
const PLANT_ROOMS_SERVED := LEVEL_COUNT
const ADDITIONAL_KINDS := ["staff_facilities", "maintenance_workshop", "office_corridors"]
## Kinds that are locked areas: every doorway into them is locked, and nothing else is attached to
## them, so the lock never cuts off any other area (docs/area_design.md section 13).
const LOCKED_KINDS := ["media_vault"]
## Kinds with fixed doorways, which nothing else is attached to: the locked kinds, the media handling
## room, entered through its anteroom (docs/area_design.md section 15), and the sector gate, with one
## doorway into each of its sectors.
const DEAD_END_KINDS := ["media_vault", "media_handling", "sector_gate"]
## Kinds placed near the start: beside the control room or one of its neighbours, on level 0.
const NEAR_START := ["index_room"]
## A doorway is kept this many cells from the ends of the shared wall, so the breaker box
## beside it and the corners of both areas stay clear.
const DOORWAY_MARGIN := 3
## Shortest shared wall, in cells, that can take a doorway.
const MINIMUM_SHARED_WALL := 2 * DOORWAY_MARGIN + 2
const LOOP_PROBABILITY := 0.35
## Floor-to-floor height of every level, in metres (design specification section 3.2.1).
const STOREY_HEIGHT := 4.5
const ATTACH_ATTEMPTS := 60

var seed_value: int
var level_count := LEVEL_COUNT
## Each area: { "id": int, "kind": String, "designation": String, "level": int,
## "levels": int, "footprint": Rect2i, "sector": int (-1 for a sector gate, which belongs to
## neither; its "sectors" are the two it joins) }.
var areas: Array[Dictionary] = []
## Each doorway: { "a": id, "b": id, "level": int, "cell": Vector2i (the cell of area a at
## the shared wall), "side": Vector2i (outward from a, toward b), "locked": bool }.
var doorways: Array[Dictionary] = []
## Area id -> id of the battery room whose district it is in: that of its sector and floor (every
## area but the plant rooms, battery rooms, goods lifts and gates).
var districts := {}
## Battery room id -> id of the plant room serving it.
var plant_of_room := {}
## Each sector's place on the grid of sectors, by sector number.
var sector_cells: Array[Vector2i] = []
## How many placements it took (the rest failed and were tried again).
var tries := 1

var _rng := RandomNumberGenerator.new()
var _designation_counts := {}
## Set when placement failed (a core left opening on one level only, a sector that would not open
## or fit, a sector's load beyond its plant room): it is tried again.
var _failed := false
## The sector being grown, which areas added belong to; -1 while none is.
var _sector := -1


## Placement is retried, the same seed drawing again, in the rare case that it fails.
const PLACEMENT_TRIES := 20


static func generate(seed_value: int) -> BuildingPlan:
	var plan: BuildingPlan
	for attempt in PLACEMENT_TRIES:
		plan = BuildingPlan.new()
		plan.seed_value = seed_value
		plan._rng.seed = seed_value if attempt == 0 else hash([seed_value, attempt])
		plan._place()
		plan.tries = attempt + 1
		if not plan._failed:
			break
	if plan._failed:
		push_error("BuildingPlan: placement failed (seed %d)" % seed_value)
	return plan


## A sector's name on signs and terminals: SECTOR A, SECTOR B, ...
static func sector_name(sector: int) -> String:
	return "SECTOR " + char(65 + sector)


func occupies(area: Dictionary, level: int) -> bool:
	return level >= area["level"] and level < area["level"] + area["levels"]


## The area at a point of the world (feet height), or -1.
func area_at(point: Vector3) -> int:
	var cell := Vector2i(floori(point.x / AreaLayout.CELL_SIZE), floori(point.z / AreaLayout.CELL_SIZE))
	var level := floori((point.y + 0.5) / STOREY_HEIGHT)
	for area in areas:
		if occupies(area, level) and area["footprint"].has_point(cell):
			return area["id"]
	return -1


func areas_on(level: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for area in areas:
		if occupies(area, level):
			result.append(area)
	return result


## Whether a doorway can open into the area on the given level. A core has a lobby on every
## level it spans; any other area taller than one storey has its floor, and so its
## doorways, on its lowest level only.
func accepts_doorway(area: Dictionary, level: int) -> bool:
	if CORE_KINDS.has(area["kind"]):
		return occupies(area, level)
	return level == area["level"]


## The areas a new area may be attached to on the level: those of the sector being grown.
func _doorway_hosts(level: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for area in areas:
		if accepts_doorway(area, level) and not DEAD_END_KINDS.has(area["kind"]) and area["sector"] == _sector:
			result.append(area)
	return result


## Areas joined to the given one by a doorway; locked doorways count only when asked.
func neighbours(id: int, through_locked := true) -> Array[int]:
	var result: Array[int] = []
	for doorway in doorways:
		if doorway["locked"] and not through_locked:
			continue
		if doorway["a"] == id:
			result.append(doorway["b"])
		elif doorway["b"] == id:
			result.append(doorway["a"])
	return result


## Number of areas reachable from the given one through doorways (and so through the
## cores, which join their levels).
func reachable_area_count(start_id: int) -> int:
	var visited := {start_id: true}
	var queue: Array[int] = [start_id]
	while not queue.is_empty():
		var id: int = queue.pop_front()
		for next in neighbours(id, false):
			if not visited.has(next):
				visited[next] = true
				queue.append(next)
	return visited.size()


func bounds() -> Rect2i:
	var result: Rect2i = areas[0]["footprint"]
	for area in areas:
		result = result.merge(area["footprint"])
	return result


# ---------------------------------------------------------------------------
# Placement
# ---------------------------------------------------------------------------

func _place() -> void:
	var lists := _sector_kinds()
	for sector in SECTOR_COUNT:
		_sector = sector
		var kinds: Array = lists[sector]
		if sector == 0:
			sector_cells.append(Vector2i.ZERO)
			_add_area("control_room", 0, 1, Rect2i(Vector2i.ZERO, _random_size("control_room")))
			_attach("stair_core", 0, level_count)
			for kind: String in NEAR_START:
				var near := _doorway_hosts(0).filter(func(a: Dictionary) -> bool: return hops_between(0, a["id"]) <= 1)
				if not _attach(kind, 0, KINDS[kind]["levels"], 0, 1, near):
					_attach_somewhere(kind, [0], KINDS[kind]["levels"])
		elif not _open_sector(kinds):
			_failed = true
			return
		_grow(kinds)
		_join_core_levels()
		_add_loops()
		_place_tunnels()
		var rooms := areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "battery_room" and a["sector"] == sector)
		_place_plant(rooms.map(func(a: Dictionary) -> int: return a["id"]), sector == 0)
	_sector = -1
	# ponytail: no ring yet; with two sectors there can be none. Closing the chain where its ends
	# are neighbours (at a chance, never as a rule) waits on more sectors.
	_draw_districts()
	_check_start()
	_lock_locked_kinds()
	_lock_control_room_door()


## Fewest halls in a storage set (AreaLayout: three columns of two rows at the least).
const FEWEST_HALLS := 6


## Every seed can be started from nothing (design specification section 2.3): with only the first
## plant room's starting units on line, and the first sector's control room, climate plant and
## battery rooms on, there is room left for the junctions and one hall of any storage set of that
## sector. A unit's release key always lies on a storage terminal of its own sector, so one can be
## read and run, and the supply raised. Placement fails otherwise.
func _check_start() -> void:
	var supply := AreaLayout.PLANT_UNITS_RUNNING * PowerSystem.UNIT_RATING
	var kept := 0.0
	for area in areas:
		if area["sector"] == 0 and area["kind"] in ["control_room", "climate_plant", "battery_room"]:
			kept += PowerSystem.area_load(area)
	for area in areas:
		if area["sector"] == 0 and area["kind"] == "storage_set":
			var whole := PowerSystem.area_load(area)
			if kept + whole * (1.0 - PowerSystem.HALL_SHARE) + whole * PowerSystem.HALL_SHARE / FEWEST_HALLS > supply:
				_failed = true


## The kinds each sector is to hold, besides its first area (and, in the first, the control room and
## the index room): its own kinds, a battery room for each floor ("battery_room@N"), the media vaults
## in some of the sectors, and the shared kinds spread so that the sectors' loads come out even.
func _sector_kinds() -> Array:
	var lists := []
	var loads: Array[float] = []
	for sector in SECTOR_COUNT:
		var kinds := []
		for kind: String in PER_SECTOR:
			for i in PER_SECTOR[kind]:
				kinds.append(kind)
		for floor in level_count:
			kinds.append("battery_room@%d" % floor)
		lists.append(kinds)
		loads.append(0.0)
	loads[0] += _expected_load("control_room") + _expected_load("index_room")
	var vaults := maxi(1, _rng.randi_range(1, SECTOR_COUNT - 1))
	var holders := _shuffled_range(0, SECTOR_COUNT - 1).slice(0, vaults)
	for sector: int in holders:
		lists[sector].append("media_vault")
	var shared := []
	for kind: String in SHARED:
		for i in SHARED[kind]:
			shared.append(kind)
	for kind: String in FIRST_SECTOR:
		shared.erase(kind)
		lists[0].append(kind)
		loads[0] += _expected_load(kind)
	for i in ADDITIONAL_SLOTS:
		shared.append(ADDITIONAL_KINDS[_rng.randi_range(0, ADDITIONAL_KINDS.size() - 1)])
	_shuffle(shared)
	shared.sort_custom(func(a: String, b: String) -> bool: return _expected_load(a) > _expected_load(b))
	for kind: String in shared:
		var lightest := loads.find(loads.min())
		lists[lightest].append(kind)
		loads[lightest] += _expected_load(kind)
	for kinds: Array in lists:
		_shuffle(kinds)
	return lists


## The load of an area of the kind at its middle size, kW.
func _expected_load(kind: String) -> float:
	var size: Vector2i = (KINDS[kind]["size_min"] + KINDS[kind]["size_max"]) / 2
	return PowerSystem.area_load({"kind": kind, "levels": 1, "footprint": Rect2i(Vector2i.ZERO, size)})


## Opens the sector being grown out of the one before it: a step on the grid of sectors to a free
## place beside the last; on a floor chosen by the seed, a sector gate beside an area of the sector
## before, laid lengthwise toward the new place; and the new sector's first area beyond the gate,
## with a stair core beside it through every level. False if no floor and area allows it.
func _open_sector(kinds: Array) -> bool:
	var previous := _sector - 1
	var steps: Array[Vector2i] = []
	for direction in AreaLayout.DIRECTIONS:
		if not sector_cells.has(sector_cells[previous] + direction):
			steps.append(direction)
	if steps.is_empty():
		return false
	var direction: Vector2i = steps[_rng.randi_range(0, steps.size() - 1)]
	sector_cells.append(sector_cells[previous] + direction)
	var first_kind := ""
	for kind: String in kinds:
		if kind in ["office_corridors", "staff_facilities", "maintenance_workshop", "transmission_room", "cable_vault"]:
			first_kind = kind
			break
	if first_kind == "":
		first_kind = "office_corridors"
	else:
		kinds.erase(first_kind)
	var gate_size: Vector2i = KINDS["sector_gate"]["size_min"]
	if direction.y != 0:
		gate_size = Vector2i(gate_size.y, gate_size.x)
	for floor: int in _shuffled_range(0, level_count - 1):
		# The areas of the sector before on this floor, farthest toward the new place first.
		var hosts := areas.filter(func(a: Dictionary) -> bool:
			return a["sector"] == previous and accepts_doorway(a, floor) and not DEAD_END_KINDS.has(a["kind"]) and not CORE_KINDS.has(a["kind"]) and not is_tunnel(a))
		hosts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return Vector2(a["footprint"].end + a["footprint"].position).dot(Vector2(direction)) > Vector2(b["footprint"].end + b["footprint"].position).dot(Vector2(direction)))
		for host: Dictionary in hosts.slice(0, 6):
			for attempt in 12:
				var gate_rect := _beside(host["footprint"], gate_size, direction)
				var gate_record := {"kind": "sector_gate", "footprint": gate_rect}
				if not _free(gate_rect, floor, 1) or _doorway_choices(host, gate_record).is_empty():
					continue
				var first_rect := _beside(gate_rect, _random_size(first_kind), direction)
				if not _free(first_rect, floor, 1) or _doorway_choices(gate_record, {"kind": first_kind, "footprint": first_rect}).is_empty():
					continue
				_sector = -1
				var gate := _add_area("sector_gate", floor, 1, gate_rect)
				gate["sectors"] = [previous, previous + 1]
				# Opened with an access file (design specification section 3.2.3).
				gate["locked"] = previous == 0 or _rng.randf() < GATE_LOCK_CHANCE
				_sector = previous + 1
				_add_doorway(host, gate, floor)
				var first := _add_area(first_kind, floor, 1, first_rect)
				_add_doorway(gate, first, floor)
				return _attach("stair_core", floor, level_count, 0, 1, [first])
	return false


## Grows the sector from what it already holds: every kind of its list attached somewhere in it.
func _grow(kinds: Array) -> void:
	# Further cores go halfway through: late enough to find areas to open onto, early enough
	# for the areas placed after them to give them lobbies on their other levels.
	var cores := kinds.filter(func(kind: String) -> bool: return kind == "stair_core")
	kinds = kinds.filter(func(kind: String) -> bool: return kind != "stair_core")
	# The sector's first core is already placed.
	for core in cores.slice(1):
		kinds.insert(kinds.size() / 2, core)

	# Every level above the ground gets an ordinary area first, so that no level holds only a core.
	var first_on_level := range(1, level_count)
	for entry: String in kinds:
		var kind := entry.get_slice("@", 0)
		var spans: int = KINDS[kind]["levels"]
		if entry.contains("@"):
			# A battery room on its own floor: without it the floor has no supply.
			if not _attach_somewhere(kind, [int(entry.get_slice("@", 1))], spans, false):
				_failed = true
			continue
		if kind == "stair_core":
			# The chosen span of levels first; if the core fits nowhere for it, each pair of
			# adjacent levels in turn.
			var low := _rng.randi_range(0, level_count - 2)
			var high := _rng.randi_range(low + 1, level_count - 1)
			var spans_to_try: Array = [[low, high]]
			for pair_low in _shuffled_range(0, level_count - 2):
				spans_to_try.append([pair_low, pair_low + 1])
			for span: Array in spans_to_try:
				if _attach_somewhere(kind, range(span[0], span[1] + 1), span[1] - span[0] + 1, false):
					break
			continue
		var top := level_count - spans
		var preferred: Array = []
		if not first_on_level.is_empty() and first_on_level[0] <= top:
			preferred = [first_on_level.pop_front()]
		var levels := preferred + _shuffled_range(0, top)
		_attach_somewhere(kind, levels, spans)


func _random_size(kind: String) -> Vector2i:
	if kind == "storage_set":
		var grid := AreaLayout.storage_set_size(_rng.randi_range(3, 4), _rng.randi_range(2, 3))
		return Vector2i(grid.y, grid.x) if _rng.randi_range(0, 1) == 1 else grid
	var low: Vector2i = KINDS[kind]["size_min"]
	var high: Vector2i = KINDS[kind]["size_max"]
	var size := Vector2i(_rng.randi_range(low.x, high.x), _rng.randi_range(low.y, high.y))
	# The control room suite is laid out for its own orientation; every other kind may turn.
	return Vector2i(size.y, size.x) if _rng.randi_range(0, 1) == 1 and kind != "control_room" else size


## An area's name on its signs: its kind and its number within its sector, after the sector's letter
## (OFFICE CORRIDORS A3, CORE B1, ST-A2). The control room and index room, one in the building, have
## no number; a sector gate, in no sector, is numbered through the building (SECTOR GATE 1).
func _designation(kind: String) -> String:
	var key := "%s:%d" % [kind, _sector]
	var number: int = _designation_counts.get(key, 0) + 1
	_designation_counts[key] = number
	var code := ("%s%d" % [char(65 + _sector), number]) if _sector >= 0 else str(number)
	if kind == "stair_core":
		return "CORE " + code
	if kind == "service_tunnel":
		return "ST-" + code
	var title := kind.replace("_", " ").to_upper()
	return title if UNIQUE_KINDS.has(kind) else "%s %s" % [title, code]


## Adds an area to the sector being grown.
func _add_area(kind: String, level: int, levels: int, footprint: Rect2i) -> Dictionary:
	var area := {"id": areas.size(), "kind": kind, "designation": _designation(kind),
		"level": level, "levels": levels, "footprint": footprint, "sector": _sector}
	areas.append(area)
	return area


## True when the footprint overlaps no area on any of the given levels, nor, while a sector is
## being grown, any other sector's area on any level (each sector stands in its own column).
func _free(footprint: Rect2i, first_level: int, levels: int) -> bool:
	for area in areas:
		if _sector >= 0 and area["sector"] >= 0 and area["sector"] != _sector:
			if is_tunnel(area):
				for cell: Vector2i in area["cells"]:
					if footprint.has_point(cell):
						return false
			elif area["footprint"].intersects(footprint):
				return false
			continue
		var top: int = area["level"] + area["levels"] - 1
		if top < first_level or area["level"] > first_level + levels - 1:
			continue
		if area["footprint"].intersects(footprint):
			return false
	return true


## Kinds rising through levels with a lobby on each: stair cores and goods lifts.
const CORE_KINDS := ["stair_core", "goods_lift"]


## True when the footprint touches, even at a corner, a core or goods lift on any of the given
## levels: they never stand next to each other.
func _beside_core(footprint: Rect2i, first_level: int, levels: int) -> bool:
	for area in areas:
		if not CORE_KINDS.has(area["kind"]):
			continue
		var top: int = area["level"] + area["levels"] - 1
		if top < first_level or area["level"] > first_level + levels - 1:
			continue
		if area["footprint"].grow(1).intersects(footprint):
			return true
	return false


## Tries each level in turn until the area attaches; a core spanning levels tries the
## levels it spans as the level it attaches on.
func _attach_somewhere(kind: String, levels: Array, spans: int, report := true) -> bool:
	for level: int in levels:
		var first: int = levels[0] if kind == "stair_core" else level
		if _attach(kind, level, spans, first, 2 if kind == "stair_core" else 1):
			return true
	if kind == "stair_core":
		for level: int in levels:
			if _attach(kind, level, spans, levels[0]):
				return true
	if report:
		_failed = true
	return false


## Places a new area beside an area already on the given level, joined to it by a doorway.
## `first_level` is the lowest level the new area occupies (it differs from `level` for a core).
## A core placed after others must touch areas on at least `levels_to_touch` of its levels;
## the first core, placed before anything stands on the upper levels, need not.
func _attach(kind: String, level: int, spans: int, first_level := -1, levels_to_touch := 1, only_hosts: Array = []) -> bool:
	if first_level < 0:
		first_level = level
	var hosts: Array = only_hosts if not only_hosts.is_empty() else _doorway_hosts(level)
	if hosts.is_empty():
		return false
	var attempts := ATTACH_ATTEMPTS * (5 if kind == "stair_core" else 1)
	# A core with no lobby yet on this level is offered first, so cores join their levels.
	var waiting := hosts.filter(func(host: Dictionary) -> bool: return host["kind"] == "stair_core" and not _has_doorway(host, level))
	for attempt in attempts:
		var pool := waiting if attempt < attempts / 2 and not waiting.is_empty() else hosts
		var host: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
		var size := _random_size(kind)
		var side: Vector2i = AreaLayout.DIRECTIONS[_rng.randi_range(0, 3)]
		var footprint := _beside(host["footprint"], size, side)
		if not _free(footprint, first_level, spans):
			continue
		if kind == "stair_core" and _beside_core(footprint, first_level, spans):
			continue
		if _doorway_choices(host, {"kind": kind, "footprint": footprint}).is_empty():
			continue
		if levels_to_touch > 1 and _levels_touched(footprint, first_level, spans) < levels_to_touch:
			continue
		var area := _add_area(kind, first_level, spans, footprint)
		_add_doorway(host, area, level)
		return true
	return false


## Number of levels, among those given, on which the footprint shares a wall long enough
## for a doorway with an area that accepts one there.
func _levels_touched(footprint: Rect2i, first_level: int, levels: int) -> int:
	var count := 0
	for level in range(first_level, first_level + levels):
		for other in _doorway_hosts(level):
			if not _doorway_choices({"kind": "stair_core", "footprint": footprint}, other).is_empty():
				count += 1
				break
	return count


## A rectangle of the given size touching the host on the given side, slid along that side
## so that the shared wall is long enough for a doorway.
func _beside(host: Rect2i, size: Vector2i, side: Vector2i) -> Rect2i:
	var position := Vector2i.ZERO
	if side.x != 0:
		position.x = host.end.x if side.x > 0 else host.position.x - size.x
		position.y = _rng.randi_range(host.position.y - size.y + MINIMUM_SHARED_WALL, host.end.y - MINIMUM_SHARED_WALL)
	else:
		position.y = host.end.y if side.y > 0 else host.position.y - size.y
		position.x = _rng.randi_range(host.position.x - size.x + MINIMUM_SHARED_WALL, host.end.x - MINIMUM_SHARED_WALL)
	return Rect2i(position, size)


## The side of `a` that `b` touches, and the cells along it they share, or an empty result.
func _shared_wall(a: Rect2i, b: Rect2i) -> Dictionary:
	var side := Vector2i.ZERO
	if a.end.x == b.position.x:
		side = Vector2i(1, 0)
	elif b.end.x == a.position.x:
		side = Vector2i(-1, 0)
	elif a.end.y == b.position.y:
		side = Vector2i(0, 1)
	elif b.end.y == a.position.y:
		side = Vector2i(0, -1)
	else:
		return {}
	var along_from: int
	var along_to: int
	if side.x != 0:
		along_from = maxi(a.position.y, b.position.y)
		along_to = mini(a.end.y, b.end.y)
	else:
		along_from = maxi(a.position.x, b.position.x)
		along_to = mini(a.end.x, b.end.x)
	if along_to - along_from < MINIMUM_SHARED_WALL:
		return {}
	return {"side": side, "from": along_from, "to": along_to}


## Positions along the wall two areas share where a doorway may open: clear of the corners, and
## where both areas accept one.
func _doorway_choices(a: Dictionary, b: Dictionary) -> Array:
	var wall := _shared_wall(a["footprint"], b["footprint"])
	if wall.is_empty():
		return []
	var side: Vector2i = wall["side"]
	return range(wall["from"] + DOORWAY_MARGIN, wall["to"] - DOORWAY_MARGIN).filter(func(along: int) -> bool:
		return _opens_at(a, side, along) and _opens_at(b, side, along))


## Whether a doorway may open at this position on a wall of the area running in the side's
## direction. A storage set opens on its long walls only at the ends of its junctions
## (docs/area_design.md section 2.2).
func _opens_at(area: Dictionary, side: Vector2i, along: int) -> bool:
	if area["kind"] != "storage_set":
		return true
	var rect: Rect2i = area["footprint"]
	var runs_along_x := side.y != 0
	var local := along - (rect.position.x if runs_along_x else rect.position.y)
	return AreaLayout.storage_doorway_cells(rect.size, runs_along_x).has(local)


func _add_doorway(a: Dictionary, b: Dictionary, level: int) -> void:
	var wall := _shared_wall(a["footprint"], b["footprint"])
	var side: Vector2i = wall["side"]
	var choices := _doorway_choices(a, b)
	var along: int = choices[_rng.randi_range(0, choices.size() - 1)]
	var footprint: Rect2i = a["footprint"]
	var cell := Vector2i.ZERO
	if side.x != 0:
		cell = Vector2i(footprint.end.x - 1 if side.x > 0 else footprint.position.x, along)
	else:
		cell = Vector2i(along, footprint.end.y - 1 if side.y > 0 else footprint.position.y)
	doorways.append({"a": a["id"], "b": b["id"], "level": level, "cell": cell, "side": side, "locked": false})


func _add_loops() -> void:
	for level in level_count:
		var present := _doorway_hosts(level)
		for i in present.size():
			for j in range(i + 1, present.size()):
				var a: Dictionary = present[i]
				var b: Dictionary = present[j]
				if neighbours(a["id"]).has(b["id"]) or _doorway_choices(a, b).is_empty():
					continue
				if _rng.randf() < LOOP_PROBABILITY:
					_add_doorway(a, b, level)


func _shuffle(list: Array) -> void:
	# Fisher-Yates with the plan's own generator; Array.shuffle() would use the global one.
	for i in range(list.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var held: Variant = list[i]
		list[i] = list[j]
		list[j] = held


func _shuffled_range(from: int, to: int) -> Array:
	var result := range(from, to + 1)
	_shuffle(result)
	return result


## A core is of use only on levels where it has a lobby: on every level a core spans
## without a doorway, one is added to any area it touches there.
func _join_core_levels() -> void:
	for core in areas:
		if core["kind"] != "stair_core" or core["sector"] != _sector:
			continue
		for level in range(core["level"], core["level"] + core["levels"]):
			if _has_doorway(core, level):
				continue
			for other in _doorway_hosts(level):
				if other["id"] != core["id"] and not _doorway_choices(core, other).is_empty():
					_add_doorway(core, other, level)
					break
		_complete_core(core)


func _has_doorway(area: Dictionary, level: int) -> bool:
	return doorways.any(func(d: Dictionary) -> bool:
		return d["level"] == level and (d["a"] == area["id"] or d["b"] == area["id"]))


## Last resort for a core that still opens on fewer than two of its levels: an additional
## area is placed beside it on one of the others. The building then holds one more area
## than the slots alone would give.
func _complete_core(core: Dictionary) -> void:
	var joined := range(core["level"], core["level"] + core["levels"]).filter(func(level: int) -> bool: return _has_doorway(core, level))
	if joined.size() >= 2:
		return
	for level in range(core["level"], core["level"] + core["levels"]):
		if _has_doorway(core, level):
			continue
		for attempt in ATTACH_ATTEMPTS:
			var kind: String = ADDITIONAL_KINDS[_rng.randi_range(0, ADDITIONAL_KINDS.size() - 1)]
			var footprint := _beside(core["footprint"], _random_size(kind), AreaLayout.DIRECTIONS[_rng.randi_range(0, 3)])
			if _free(footprint, level, 1):
				_add_doorway(core, _add_area(kind, level, 1, footprint), level)
				return
	_failed = true


## One doorway of the control room, not into a core, stays locked until access files exist
## (docs/area_design.md, design specification section 2.4). Only one whose area beyond can
## still be reached another way is chosen, so the lock never cuts the building in two.
func _lock_control_room_door() -> void:
	for doorway in doorways:
		var other: int = doorway["b"] if doorway["a"] == 0 else (doorway["a"] if doorway["b"] == 0 else -1)
		if other < 0 or areas[other]["kind"] == "stair_core":
			continue
		doorway["locked"] = true
		if reachable_area_count(0) == open_area_count():
			return
		doorway["locked"] = false


## The doorways of an area on one level, in the area's own cells: { "cell": Vector2i (the
## area's own wall cell), "side": Vector2i (outward), "locked": bool, "doorway": index }.
func exits_for(area: Dictionary, level: int) -> Array[Dictionary]:
	var origin: Vector2i = area["footprint"].position
	var result: Array[Dictionary] = []
	for index in doorways.size():
		var doorway: Dictionary = doorways[index]
		if doorway["level"] != level:
			continue
		if doorway["a"] == area["id"]:
			result.append({"cell": doorway["cell"] - origin, "side": doorway["side"], "locked": doorway["locked"], "doorway": index})
		elif doorway["b"] == area["id"]:
			result.append({"cell": doorway["cell"] + doorway["side"] - origin, "side": -doorway["side"], "locked": doorway["locked"], "doorway": index})
	return result


# ---------------------------------------------------------------------------
# Service tunnels (docs/area_design.md section 7)
# ---------------------------------------------------------------------------
#
# A tunnel is an area whose footprint is not a rectangle but a path of cells: a corridor one
# cell wide with a wall cell either side, routed through the space between the other areas.
# It joins two areas on the same level that are near each other in a straight line but far
# apart by doorways, so it is a short cut. Its record carries "path" (the centre line, from the
# doorway cell at one end to the doorway cell at the other) and "cells" (every cell it
# occupies, as a set); "footprint" is their bounding rectangle.

const TUNNELS_PER_LEVEL := 2
## A tunnel joins areas at least this many doorways apart, and is at most this many cells long.
const TUNNEL_MINIMUM_HOPS := 3
const TUNNEL_LONGEST := 90
## Routing cost of a turn, in cells: high enough that tunnels run in long straight lengths.
const TUNNEL_TURN_COST := 6
const TUNNEL_ATTEMPTS := 12


func is_tunnel(area: Dictionary) -> bool:
	return area["kind"] == "service_tunnel"


## Whether two areas share any cell (on a level both occupy).
func overlaps(a: Dictionary, b: Dictionary) -> bool:
	if not is_tunnel(a) and not is_tunnel(b):
		return a["footprint"].intersects(b["footprint"])
	if is_tunnel(a) and is_tunnel(b):
		for cell: Vector2i in a["cells"]:
			if b["cells"].has(cell):
				return true
		return false
	var tunnel: Dictionary = a if is_tunnel(a) else b
	var other: Dictionary = b if is_tunnel(a) else a
	for cell: Vector2i in tunnel["cells"]:
		if other["footprint"].has_point(cell):
			return true
	return false


## Hops between two areas through doorways (breadth-first), or a large number if unconnected.
func hops_between(from_id: int, to_id: int) -> int:
	var distance := {from_id: 0}
	var queue: Array[int] = [from_id]
	while not queue.is_empty():
		var id: int = queue.pop_front()
		if id == to_id:
			return distance[id]
		for next in neighbours(id):
			if not distance.has(next):
				distance[next] = distance[id] + 1
				queue.append(next)
	return 1 << 20


func _place_tunnels() -> void:
	# Never through another sector's column, on any level.
	var foreign := {}
	for level in range(PLANT_LEVEL, level_count):
		for cell: Vector2i in _occupied_cells(level, true):
			foreign[cell] = true
	for level in level_count:
		var placed := 0
		var hosts := _doorway_hosts(level).filter(func(a: Dictionary) -> bool: return not is_tunnel(a))
		var pairs: Array = []
		for i in hosts.size():
			for j in range(i + 1, hosts.size()):
				var gap := _rect_gap(hosts[i]["footprint"], hosts[j]["footprint"])
				if gap >= 4 and gap <= 40 and hops_between(hosts[i]["id"], hosts[j]["id"]) >= TUNNEL_MINIMUM_HOPS:
					pairs.append([hosts[i], hosts[j]])
		_shuffle(pairs)
		# A centre-line cell is clear when it and its eight neighbours are free: the occupied cells
		# grown by one, made once for the level and grown again round each tunnel placed.
		var blocked := _grown(_occupied_cells(level).merged(foreign))
		for pair: Array in pairs:
			if placed >= TUNNELS_PER_LEVEL:
				break
			var tunnel := _route_tunnel(pair[0], pair[1], level, blocked)
			if not tunnel.is_empty():
				blocked.merge(_grown(tunnel["cells"]))
				placed += 1


## Cells between the nearest edges of two rectangles (0 when they touch or overlap).
func _rect_gap(a: Rect2i, b: Rect2i) -> int:
	var dx := maxi(0, maxi(a.position.x - b.end.x, b.position.x - a.end.x))
	var dz := maxi(0, maxi(a.position.y - b.end.y, b.position.y - a.end.y))
	return dx + dz


## The cells and every cell beside them, as a set.
func _grown(cells: Dictionary) -> Dictionary:
	var result := {}
	for cell: Vector2i in cells:
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				result[cell + Vector2i(dx, dz)] = true
	return result


## Tries a few doorway positions on the sides of `a` and `b` that face each other, routing
## through cells not `blocked`; on success adds the tunnel area and its two doorways and returns
## it, otherwise an empty dictionary.
func _route_tunnel(a: Dictionary, b: Dictionary, level: int, blocked: Dictionary) -> Dictionary:
	for attempt in TUNNEL_ATTEMPTS:
		var start := _tunnel_end(a, b, level)
		var finish := _tunnel_end(b, a, level)
		if start.is_empty() or finish.is_empty():
			continue
		var route := _find_route(start["inside"], start["side"], finish["inside"], blocked)
		if route.is_empty():
			continue
		var path: Array[Vector2i] = [start["door"]]
		path.append_array(route)
		path.append(finish["door"])
		var cells := {}
		for i in range(1, path.size() - 1):
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					cells[path[i] + Vector2i(dx, dz)] = true
		var footprint := Rect2i(path[0], Vector2i.ONE)
		for cell: Vector2i in cells:
			footprint = footprint.expand(cell).expand(cell + Vector2i.ONE)
		var tunnel := _add_area("service_tunnel", level, 1, footprint)
		tunnel["path"] = path
		tunnel["cells"] = cells
		for end in [[a, start], [b, finish]]:
			var host: Dictionary = end[0]
			var info: Dictionary = end[1]
			doorways.append({"a": host["id"], "b": tunnel["id"], "level": level, "cell": info["wall"], "side": info["side"], "locked": false})
		return tunnel
	return {}


## A doorway position on the side of `area` facing `toward`: the area's wall cell, the side,
## the tunnel's doorway cell just outside, and the first centre-line cell beyond it.
func _tunnel_end(area: Dictionary, toward: Dictionary, level: int) -> Dictionary:
	var rect: Rect2i = area["footprint"]
	var difference := (Vector2(toward["footprint"].get_center()) - Vector2(rect.get_center()))
	var sides: Array[Vector2i] = []
	if absf(difference.x) >= absf(difference.y):
		sides = [Vector2i(signi(int(difference.x)), 0), Vector2i(0, signi(int(difference.y)) if difference.y != 0 else 1)]
	else:
		sides = [Vector2i(0, signi(int(difference.y))), Vector2i(signi(int(difference.x)) if difference.x != 0 else 1, 0)]
	var side: Vector2i = sides[0] if _rng.randf() < 0.75 else sides[1]
	var along_low := (rect.position.y if side.x != 0 else rect.position.x) + DOORWAY_MARGIN
	var along_high := (rect.end.y if side.x != 0 else rect.end.x) - DOORWAY_MARGIN - 1
	var allowed := range(along_low, along_high + 1).filter(func(along: int) -> bool: return _opens_at(area, side, along))
	if allowed.is_empty():
		return {}
	var along: int = allowed[_rng.randi_range(0, allowed.size() - 1)]
	var wall := Vector2i(rect.end.x - 1 if side.x > 0 else rect.position.x, along) if side.x != 0 else Vector2i(along, rect.end.y - 1 if side.y > 0 else rect.position.y)
	# Keep clear of the area's other doorways on this level.
	for doorway in doorways:
		if doorway["level"] != level:
			continue
		for end in [[doorway["a"], doorway["cell"]], [doorway["b"], doorway["cell"] + doorway["side"]]]:
			if end[0] == area["id"] and (end[1] as Vector2i).distance_to(wall) < DOORWAY_MARGIN:
				return {}
	return {"wall": wall, "side": side, "door": wall + side, "inside": wall + side * 2}


## Every cell occupied on a level by an area or tunnel (with `foreign`, of other sectors only).
func _occupied_cells(level: int, foreign := false) -> Dictionary:
	var result := {}
	for area in areas_on(level):
		if foreign and (area["sector"] < 0 or area["sector"] == _sector):
			continue
		if is_tunnel(area):
			for cell: Vector2i in area["cells"]:
				result[cell] = true
		else:
			var rect: Rect2i = area["footprint"]
			for z in range(rect.position.y, rect.end.y):
				for x in range(rect.position.x, rect.end.x):
					result[Vector2i(x, z)] = true
	return result


## Least-cost centre line from `from` (leaving in direction `first`) to `to` through cells not in
## `blocked` (the occupied cells grown by one), where turns cost extra. Bucket queue over states
## (x, z, direction index).
func _find_route(from: Vector2i, first: Vector2i, to: Vector2i, blocked: Dictionary) -> Array[Vector2i]:
	var none: Array[Vector2i] = []
	var limits := bounds().grow(10)
	if blocked.has(from) or blocked.has(to):
		return none
	var first_index := AreaLayout.DIRECTIONS.find(first)
	var start := Vector3i(from.x, from.y, first_index)
	var best := {start: 0}
	var previous := {}
	var buckets: Array = [[start]]
	var cost := 0
	while cost < buckets.size():
		var bucket: Array = buckets[cost]
		while not bucket.is_empty():
			var state: Vector3i = bucket.pop_back()
			if best[state] < cost:
				continue
			var cell := Vector2i(state.x, state.y)
			if cell == to:
				var route: Array[Vector2i] = [cell]
				while previous.has(state):
					state = previous[state]
					route.push_front(Vector2i(state.x, state.y))
				return route if route.size() <= TUNNEL_LONGEST else none
			var heading: Vector2i = AreaLayout.DIRECTIONS[state.z]
			for index in 4:
				var direction: Vector2i = AreaLayout.DIRECTIONS[index]
				if direction == -heading:
					continue
				var next := cell + direction
				if blocked.has(next) or not limits.has_point(next):
					continue
				var next_cost := cost + 1 + (TUNNEL_TURN_COST if index != state.z else 0)
				# Too long already, or too far from the end to reach it in time.
				if next_cost + absi(to.x - next.x) + absi(to.y - next.y) > TUNNEL_LONGEST * 2:
					continue
				var next_state := Vector3i(next.x, next.y, index)
				if best.get(next_state, 1 << 30) <= next_cost:
					continue
				best[next_state] = next_cost
				previous[next_state] = state
				while buckets.size() <= next_cost:
					buckets.append([])
				buckets[next_cost].append(next_state)
		cost += 1
	return none


func _lock_locked_kinds() -> void:
	for doorway in doorways:
		if LOCKED_KINDS.has(areas[doorway["a"]]["kind"]) or LOCKED_KINDS.has(areas[doorway["b"]]["kind"]):
			doorway["locked"] = true


## Kinds no fire suppression plant protects.
const UNPROTECTED_KINDS := ["stair_core", "service_tunnel", "fire_suppression", "sector_gate"]


## The areas a fire suppression plant floods in a fire: of every area but the cores, the tunnels
## and the plants themselves, those nearer to this plant than to any other, a storey counting as
## four cells (docs/area_design.md section 8).
func protected_zones(plant: Dictionary) -> Array[Dictionary]:
	return _nearest_served(plant, UNPROTECTED_KINDS)


## Kinds no battery and switchgear room feeds: the plant rooms are on the station supply, and a
## sector gate on its own.
const UNFED_KINDS := ["plant_room", "battery_room", "goods_lift", "sector_gate"]


## The areas a battery and switchgear room feeds: its district (docs/area_design.md section 14).
func fed_areas(room: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for area in areas:
		if districts.get(area["id"], -1) == room["id"]:
			result.append(area)
	return result


## The battery room feeding a floor of a sector, or -1.
func battery_room(sector: int, floor: int) -> int:
	for area in areas:
		if area["kind"] == "battery_room" and area["sector"] == sector and area["level"] == floor:
			return area["id"]
	return -1


## The plant room serving an area: through its battery room, or the area's own if it is a battery room.
func plant_serving(id: int) -> int:
	return plant_of_room.get(districts.get(id, id), -1)


# ---------------------------------------------------------------------------
# The plant level (docs/area_design.md sections 4.1 and 14)
# ---------------------------------------------------------------------------


## Gives every fed area to the battery room of its sector and floor (a core, spanning floors, to that
## of its lowest floor above ground, until cores are fed level by level), and each battery room to
## its sector's plant room. Placement fails if a sector's load would exceed its plant room's supply.
func _draw_districts() -> void:
	var rooms := {}
	var plants := {}
	for area in areas:
		if area["kind"] == "battery_room":
			rooms[[area["sector"], area["level"]]] = area["id"]
		elif area["kind"] == "plant_room":
			plants[area["sector"]] = area["id"]
	var loads := {}
	for area in areas:
		# Every area with a breaker draws on its sector's plant room, the battery rooms included.
		if area["sector"] >= 0 and not area["kind"] in ["plant_room", "goods_lift"]:
			loads[area["sector"]] = loads.get(area["sector"], 0.0) + PowerSystem.area_load(area)
		if UNFED_KINDS.has(area["kind"]) or area["sector"] < 0:
			continue
		var room: int = rooms.get([area["sector"], clampi(area["level"], 0, level_count - 1)], -1)
		if room < 0:
			_failed = true
			return
		districts[area["id"]] = room
	for key: Array in rooms:
		if not plants.has(key[0]):
			_failed = true
			return
		plant_of_room[rooms[key]] = plants[key[0]]
	for sector: int in loads:
		if loads[sector] > PLANT_CAPACITY:
			_failed = true

## A stair core beside an area of the ground floor, reaching down to the plant level, and the
## group's plant room beside the core there; tried from the ground-floor areas nearest the group's
## battery rooms (for the first group, the control room and its neighbours).
func _place_plant(group: Array, first: bool) -> void:
	var target := Vector2.ZERO
	for id: int in group:
		target += Vector2(areas[id]["footprint"].get_center())
	target /= group.size()
	var hosts := _doorway_hosts(0).filter(func(a: Dictionary) -> bool: return not CORE_KINDS.has(a["kind"]) and not is_tunnel(a))
	# Nearest the group's battery rooms first; for the first group, the control room and its
	# neighbours first, nearest the control room, and only then the rest.
	if first:
		target = Vector2(areas[0]["footprint"].get_center())
	hosts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return Vector2(a["footprint"].get_center()).distance_to(target) < Vector2(b["footprint"].get_center()).distance_to(target))
	if first:
		var near := hosts.filter(func(a: Dictionary) -> bool: return hops_between(0, a["id"]) <= 1)
		hosts = near + hosts.filter(func(a: Dictionary) -> bool: return not near.has(a))
	var core_size: Vector2i = KINDS["stair_core"]["size_min"]
	var spans := 1 - PLANT_LEVEL
	for host: Dictionary in hosts:
		for attempt in ATTACH_ATTEMPTS:
			var core_rect := _beside(host["footprint"], core_size, AreaLayout.DIRECTIONS[_rng.randi_range(0, 3)])
			if not _free(core_rect, PLANT_LEVEL, spans) or _beside_core(core_rect, PLANT_LEVEL, spans) or _doorway_choices(host, {"kind": "stair_core", "footprint": core_rect}).is_empty():
				continue
			for side: Vector2i in AreaLayout.DIRECTIONS:
				var plant_rect := _beside(core_rect, _random_size("plant_room"), side)
				if not _free(plant_rect, PLANT_LEVEL, KINDS["plant_room"]["levels"]):
					continue
				var core_record := {"kind": "stair_core", "footprint": core_rect}
				if _doorway_choices(core_record, {"kind": "plant_room", "footprint": plant_rect}).is_empty():
					continue
				var goods_rect := _goods_lift_rect(plant_rect, core_rect)
				if goods_rect.size == Vector2i.ZERO:
					continue
				var core := _add_area("stair_core", PLANT_LEVEL, spans, core_rect)
				_add_doorway(host, core, 0)
				var plant := _add_area("plant_room", PLANT_LEVEL, KINDS["plant_room"]["levels"], plant_rect)
				_add_doorway(core, plant, PLANT_LEVEL)
				_add_goods_lift(goods_rect, plant)
				for id: int in group:
					plant_of_room[id] = plant["id"]
				return
	_failed = true


## A place for a plant room's goods lift (docs/area_design.md section 6.4): beside the plant room,
## clear of every core (its own among them), free from the plant level to the ground floor, and
## there beside an area it can open into. Chosen at random among them; an empty rectangle if none.
func _goods_lift_rect(plant_rect: Rect2i, core_rect: Rect2i) -> Rect2i:
	var size: Vector2i = KINDS["goods_lift"]["size_min"]
	var plant := {"kind": "plant_room", "footprint": plant_rect}
	var ground := _doorway_hosts(0).filter(func(a: Dictionary) -> bool: return not is_tunnel(a))
	var spans := 1 - PLANT_LEVEL
	var choices: Array[Rect2i] = []
	for side: Vector2i in AreaLayout.DIRECTIONS:
		var across := side.x != 0
		var fixed: int
		if across:
			fixed = plant_rect.end.x if side.x > 0 else plant_rect.position.x - size.x
		else:
			fixed = plant_rect.end.y if side.y > 0 else plant_rect.position.y - size.y
		var start: int = (plant_rect.position.y if across else plant_rect.position.x) - size.x + MINIMUM_SHARED_WALL
		var end: int = (plant_rect.end.y if across else plant_rect.end.x) - MINIMUM_SHARED_WALL
		for along in range(start, end + 1):
			var rect := Rect2i(Vector2i(fixed, along) if across else Vector2i(along, fixed), size)
			if not _free(rect, PLANT_LEVEL, spans) or _beside_core(rect, PLANT_LEVEL, spans) or core_rect.grow(1).intersects(rect):
				continue
			var record := {"kind": "goods_lift", "footprint": rect}
			if _doorway_choices(record, plant).is_empty():
				continue
			if ground.any(func(a: Dictionary) -> bool: return not _doorway_choices(record, a).is_empty()):
				choices.append(rect)
	return choices[_rng.randi_range(0, choices.size() - 1)] if not choices.is_empty() else Rect2i()


## Adds the goods lift: from the plant level, opening into the plant room, up through every level
## it is free on, with a landing on each where it meets an area, and no higher than its top landing.
func _add_goods_lift(rect: Rect2i, plant: Dictionary) -> void:
	var top := 0
	while top + 1 < level_count and _free(rect, top + 1, 1):
		top += 1
	var lift := _add_area("goods_lift", PLANT_LEVEL, top + 1 - PLANT_LEVEL, rect)
	lift["plant"] = plant["id"]
	_add_doorway(lift, plant, PLANT_LEVEL)
	var highest := 0
	for level in range(0, top + 1):
		for other in _doorway_hosts(level):
			if other["id"] != lift["id"] and not is_tunnel(other) and not _doorway_choices(lift, other).is_empty():
				_add_doorway(lift, other, level)
				highest = level
				break
	lift["levels"] = highest + 1 - PLANT_LEVEL


## Until districts are defined: the areas of the server's own sector, not of the excluded kinds, nearer to
## the given area than to any other area of its kind there, a storey counting as four cells.
func _nearest_served(server: Dictionary, excluded: Array) -> Array[Dictionary]:
	var servers := areas.filter(func(a: Dictionary) -> bool: return a["kind"] == server["kind"] and a["sector"] == server["sector"])
	var result: Array[Dictionary] = []
	for area in areas:
		if excluded.has(area["kind"]) or area["sector"] != server["sector"]:
			continue
		var nearest: Dictionary = servers[0]
		for candidate: Dictionary in servers:
			if separation(area, candidate) < separation(area, nearest):
				nearest = candidate
		if nearest["id"] == server["id"]:
			result.append(area)
	return result


## Distance between two areas' footprint centres in cells, a storey counting as four cells.
static func separation(a: Dictionary, b: Dictionary) -> float:
	return Vector2(a["footprint"].get_center()).distance_to(Vector2(b["footprint"].get_center())) + absi(a["level"] - b["level"]) * 4.0


## Number of areas that are not locked areas: those reachable without access files.
func open_area_count() -> int:
	return areas.filter(func(a: Dictionary) -> bool: return not LOCKED_KINDS.has(a["kind"])).size()
