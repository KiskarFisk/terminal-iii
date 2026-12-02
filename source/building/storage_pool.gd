class_name StoragePool
extends Node3D
## The live screens of a storage set (docs/area_design.md section 2.4). A set holds several hundred
## storage terminals, too many for a display pipeline each: their casings and dim screens are
## instanced, and a small pool of working terminals is moved onto the ones nearest the player, each
## starting afresh as the terminal it stands at. The terminal the player is using is never moved,
## and pressing E at any storage terminal brings a pool terminal to it at once.

const POOL_SIZE := 6
const UPDATE_INTERVAL := 0.25

## Terminal number -> {"position", "yaw", "screens": MultiMesh, "index": int, "hall": int}.
var placements := {}
var player: Node3D
var archive: Archive
## Pool terminals and the number each stands at (-1 for none).
var slots: Array[Terminal] = []
var _at: Array[int] = []
var _since := UPDATE_INTERVAL
## Hall -> whether its circuit is live; and whether the set is shut down by heat (set by the
## building). A pool terminal works while it stands in a live hall of a set that is not.
var hall_powered := {}
var overheated := false


func _ready() -> void:
	for i in POOL_SIZE:
		var terminal := Terminal.new()
		terminal.with_casing = false
		terminal.visible = false
		add_child(terminal)
		slots.append(terminal)
		_at.append(-1)


## Each hall's power and the heat: every pool terminal on or off accordingly.
func show_power(powered: Dictionary, hot: bool) -> void:
	hall_powered = powered
	overheated = hot
	for i in slots.size():
		_power_slot(i)


func _power_slot(i: int) -> void:
	slots[i].set_powered(_at[i] >= 0 and hall_powered.get(placements[_at[i]]["hall"], false) and not overheated)


func _process(delta: float) -> void:
	_since += delta
	if _since < UPDATE_INTERVAL or player == null:
		return
	_since = 0.0
	var here := to_local(player.global_position)
	var numbers := placements.keys()
	numbers.sort_custom(func(a: int, b: int) -> bool: return here.distance_squared_to(placements[a]["position"]) < here.distance_squared_to(placements[b]["position"]))
	for number: int in numbers.slice(0, POOL_SIZE):
		if not _at.has(number):
			_assign(number)


## The pool terminal at a storage terminal, brought there if none is.
func take(number: int) -> Terminal:
	var slot := _at.find(number)
	return slots[slot] if slot >= 0 else _assign(number)


## Moves the free slot farthest from the player (never the one in use) to the storage terminal.
func _assign(number: int) -> Terminal:
	var here := to_local(player.global_position) if player != null else Vector3.ZERO
	var chosen := -1
	var farthest := -1.0
	for i in slots.size():
		if player != null and player.get("terminal") == slots[i]:
			continue
		var distance := INF if _at[i] < 0 else here.distance_squared_to(placements[_at[i]]["position"])
		if distance > farthest:
			farthest = distance
			chosen = i
	if _at[chosen] >= 0:
		_show_instanced_screen(_at[chosen], true)
	var place: Dictionary = placements[number]
	var terminal := slots[chosen]
	terminal.position = place["position"]
	terminal.rotation.y = place["yaw"]
	terminal.visible = true
	_at[chosen] = number
	_show_instanced_screen(number, false)
	var identifier := "S%04d" % number
	terminal.reassign(identifier, ["STORAGE TERMINAL " + identifier, "SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""])
	if archive != null:
		archive.attach_terminal(terminal, identifier)
	_power_slot(chosen)
	return terminal


## The instanced dim screen at a storage terminal is hidden while a pool terminal stands there.
func _show_instanced_screen(number: int, shown: bool) -> void:
	var place: Dictionary = placements[number]
	var screens: MultiMesh = place["screens"]
	var full := Transform3D(Basis(Vector3.UP, place["yaw"]), place["position"]) * Transform3D(Basis(), Terminal.SCREEN_CENTRE)
	screens.set_instance_transform(place["index"], full if shown else full.scaled_local(Vector3.ZERO))
