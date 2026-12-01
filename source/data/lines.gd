class_name Lines
extends RefCounted
## The building's physical lines (design specification section 2.2.2, docs/area_design.md section
## 12.2): every terminal's line ends on a block at its home frame, the distribution frame in the
## cable vault of its sector nearest to it. Tie lines join the frames: each to every other frame of
## its sector, and to the nearest frame of a neighbouring sector, through the gate between them.
## Jumpers at a frame join two of its blocks. A line is patched end to end when, from one
## terminal's block, its jumper and the ties it reaches lead block by block to the other's.
##
## A line's route is the way its cables run: from each terminal's area to its frame's cable vault,
## and along each tie from vault to vault, by the doorways, the service tunnels preferred. Every area
## on the route must stay powered while a transfer runs over it.

## Cost of passing an area when finding a route: tunnels, where the cable trays run, are cheapest.
const TUNNEL_COST := 1
const AREA_COST := 3

var plan: BuildingPlan
## Cable vault id -> its frame's blocks, in order: storage terminals by number, the other terminals
## by identifier, then the ties.
var blocks := {}
## Terminal identifier -> the cable vault of its home frame.
var home := {}
## Each tie: [vault, vault].
var ties: Array = []
## Cable vault id -> {block: the block its jumper goes to}, both ways.
var jumpers := {}
var _terminal_areas := {}
var _paths := {}


func _init(building_plan: BuildingPlan, terminals: Dictionary) -> void:
	plan = building_plan
	var vaults := plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "cable_vault")
	for vault: Dictionary in vaults:
		blocks[vault["id"]] = []
		jumpers[vault["id"]] = {}
	var identifiers := terminals.keys().filter(func(id: String) -> bool: return terminals[id]["area"] >= 0)
	identifiers.sort_custom(func(a: String, b: String) -> bool:
		var storage_a: bool = terminals[a]["storage"]
		var storage_b: bool = terminals[b]["storage"]
		if storage_a != storage_b:
			return storage_a
		return a < b)
	for identifier: String in identifiers:
		var area: Dictionary = plan.areas[terminals[identifier]["area"]]
		_terminal_areas[identifier] = area["id"]
		var own := vaults.filter(func(v: Dictionary) -> bool: return v["sector"] == area["sector"])
		if own.is_empty():
			continue
		own.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return BuildingPlan.separation(a, area) < BuildingPlan.separation(b, area))
		home[identifier] = own[0]["id"]
		blocks[own[0]["id"]].append(identifier)
	for i in vaults.size():
		for j in range(i + 1, vaults.size()):
			if vaults[i]["sector"] == vaults[j]["sector"]:
				ties.append([vaults[i]["id"], vaults[j]["id"]])
	for gate in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "sector_gate"):
		var ends := []
		for sector: int in gate["sectors"]:
			var own := vaults.filter(func(v: Dictionary) -> bool: return v["sector"] == sector)
			own.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return BuildingPlan.separation(a, gate) < BuildingPlan.separation(b, gate))
			if not own.is_empty():
				ends.append(own[0]["id"])
		if ends.size() == 2:
			ties.append(ends)
	for tie: Array in ties:
		blocks[tie[0]].append(tie_block(tie[0], tie[1]))
		blocks[tie[1]].append(tie_block(tie[1], tie[0]))


## A frame's name: its cable vault's number (A2 for CABLE VAULT A2).
func frame_name(vault: int) -> String:
	var designation: String = plan.areas[vault]["designation"]
	return designation.get_slice(" ", designation.get_slice_count(" ") - 1)


## The block, at one frame, of the tie to another: TIE A2-B1.
func tie_block(here: int, there: int) -> String:
	return "TIE %s-%s" % [frame_name(here), frame_name(there)]


func _tie_of(vault: int, block: String) -> int:
	for tie: Array in ties:
		if tie[0] == vault and block == tie_block(tie[0], tie[1]):
			return tie[1]
		if tie[1] == vault and block == tie_block(tie[1], tie[0]):
			return tie[0]
	return -1


## Patches a jumper between two blocks of a frame. Returns an error, or "".
func patch(vault: int, a: String, b: String) -> String:
	if a == b:
		return "A JUMPER NEEDS TWO BLOCKS."
	for block in [a, b]:
		if not blocks[vault].has(block):
			return "NO BLOCK %s ON FRAME %s." % [block, frame_name(vault)]
		if jumpers[vault].has(block):
			return "BLOCK %s ALREADY PATCHED." % block
	jumpers[vault][a] = b
	jumpers[vault][b] = a
	return ""


## Takes out the jumper at a block (and its other end).
func unpatch(vault: int, block: String) -> void:
	if jumpers[vault].has(block):
		jumpers[vault].erase(jumpers[vault][block])
		jumpers[vault].erase(block)


## From a terminal's block, following jumpers and ties: {"end": the terminal reached, or "", "hops":
## [[vault, from block, to block], ...]}.
func trace(identifier: String) -> Dictionary:
	var hops := []
	if not home.has(identifier):
		return {"end": "", "hops": hops}
	var vault: int = home[identifier]
	var block := identifier
	for step in blocks.size() + 1:
		if not jumpers[vault].has(block):
			return {"end": "", "hops": hops}
		var other: String = jumpers[vault][block]
		hops.append([vault, block, other])
		var beyond := _tie_of(vault, other)
		if beyond < 0:
			return {"end": other, "hops": hops}
		block = tie_block(beyond, vault)
		vault = beyond
	return {"end": "", "hops": hops}


## Whether two terminals are patched end to end.
func connected(a: String, b: String) -> bool:
	return a != b and trace(a)["end"] == b


## The frames a line between two terminals passes, by ties: the shortest chain of vaults from the
## first's home frame to the second's, or empty if none.
func frames_between(a: String, b: String) -> Array:
	if not home.has(a) or not home.has(b):
		return []
	var start: int = home[a]
	var goal: int = home[b]
	var previous := {start: -1}
	var queue := [start]
	while not queue.is_empty():
		var vault: int = queue.pop_front()
		if vault == goal:
			var chain := []
			while vault >= 0:
				chain.push_front(vault)
				vault = previous[vault]
			return chain
		for tie: Array in ties:
			for k in 2:
				if tie[k] == vault and not previous.has(tie[1 - k]):
					previous[tie[1 - k]] = vault
					queue.append(tie[1 - k])
	return []


## The areas a line between two terminals runs through: each terminal's area to its home vault,
## and vault to vault along the chain of frames.
func route(a: String, b: String) -> Array:
	var chain := frames_between(a, b)
	if chain.is_empty():
		return []
	var areas := []
	for part: Array in [[_terminal_areas[a], chain[0]]] + _links(chain) + [[chain.back(), _terminal_areas[b]]]:
		for id: int in path(part[0], part[1]):
			if not areas.has(id):
				areas.append(id)
	return areas


func _links(chain: Array) -> Array:
	var links := []
	for i in range(1, chain.size()):
		links.append([chain[i - 1], chain[i]])
	return links


## The cheapest way through the doorways from one area to another, tunnels cheapest: the areas
## passed, both ends included.
func path(from: int, to: int) -> Array:
	var key := [from, to]
	if _paths.has(key):
		return _paths[key]
	var cost := {from: 0}
	var previous := {from: -1}
	var buckets := [[from]]
	var at := 0
	var found := false
	while at < buckets.size() and not found:
		for id: int in buckets[at]:
			if cost[id] < at:
				continue
			if id == to:
				found = true
				break
			for next in plan.neighbours(id):
				var step := TUNNEL_COST if plan.is_tunnel(plan.areas[next]) else AREA_COST
				if cost.get(next, 1 << 30) > at + step:
					cost[next] = at + step
					previous[next] = id
					while buckets.size() <= at + step:
						buckets.append([])
					buckets[at + step].append(next)
		at += 1
	var result := []
	if previous.has(to):
		var id := to
		while id >= 0:
			result.push_front(id)
			id = previous[id]
	_paths[key] = result
	return result


## The jumpers, for the saved session.
func to_save() -> Dictionary:
	return jumpers.duplicate(true)


func from_save(data: Dictionary) -> void:
	for vault: int in data:
		if jumpers.has(vault):
			jumpers[vault] = data[vault]
