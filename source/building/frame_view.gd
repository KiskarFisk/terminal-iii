class_name FrameView
extends Node3D
## A cable vault's distribution frame as worked by hand (docs/area_design.md section 12.2): each
## block labelled with its line (a storage terminal's number, another terminal's identifier, or
## the tie it ends), each row plated with the range it holds, and the jumpers drawn between their
## blocks. E at a block picks up a jumper, E at a second completes it, E at a patched block takes
## its jumper out (E at the block in hand puts the jumper down); patching needs no power. A small lamp
## above each block, lit while the cable vault has power:
## amber while patched, green while its line carries a transfer, flashing while it is in hand.

## The blocks' colour (AreaLayout's frame blocks), behind their numbers.
const BLOCK_COLOUR := Color(0.85, 0.84, 0.78)
const LAMP_DARK := Color(0.12, 0.1, 0.06)
const LAMP_PATCHED := Color(1.0, 0.6, 0.08)
const LAMP_CARRYING := Color(0.15, 1.0, 0.25)
const JUMPER_COLOURS := [Color(0.75, 0.15, 0.1), Color(0.92, 0.92, 0.88)]

var archive: Archive
var vault: int
var slots: Array = []
var rows: Array = []
## The block in hand, or "".
var holding := ""
var _blocks: Array = []
var _lamps := MultiMesh.new()
var _wires := MultiMesh.new()
var _since := 0.0
var _flash := 0.0


func _ready() -> void:
	_blocks = archive.lines.blocks[vault]
	var numbered := []
	for i in mini(_blocks.size(), slots.size()):
		var label: String = _blocks[i]
		var slot: Dictionary = slots[i]
		var out := Vector3(sin(slot["yaw"]), 0.0, cos(slot["yaw"]))
		var at: Vector3 = slot["position"] + out * 0.002
		if archive.terminals.has(label) and archive.terminals[label]["storage"]:
			numbered.append({"number": label.trim_prefix("S").to_int(), "position": at, "yaw": slot["yaw"], "glyph_height": 0.02,
				"ink": Color(0.08, 0.08, 0.08), "background": BLOCK_COLOUR})
		else:
			var sign := Sign.make(label, 0.012, Color(0.08, 0.08, 0.08), Color(0, 0, 0, 0))
			sign.position = at
			sign.rotation.y = slot["yaw"]
			add_child(sign)
	if not numbered.is_empty():
		add_child(AreaBuilder._number_labels(numbered))
	for row: Dictionary in rows:
		var held: Array = _blocks.slice(row["first"], mini(row["first"] + row["count"], _blocks.size()))
		var text := "FRAME %s  %s" % [archive.lines.frame_name(vault), "SPARE" if held.is_empty() else "%s - %s" % [held.front(), held.back()]]
		var plate := Sign.make(text, 0.03, Color(0.08, 0.08, 0.08), Color(0.86, 0.85, 0.8))
		plate.position = row["plate"]
		plate.rotation.y = row["plate_yaw"]
		add_child(plate)
		# The face, to be pressed: the block nearest the point pressed.
		var body := StaticBody3D.new()
		body.position = row["face"]
		body.rotation.y = row["yaw"]
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(row["length"], 1.8, 0.04)
		shape.shape = box
		body.add_child(shape)
		body.set_meta("frame", self)
		body.set_meta("row", row)
		add_child(body)
	_lamps.transform_format = MultiMesh.TRANSFORM_3D
	_lamps.use_colors = true
	var lamp := BoxMesh.new()
	lamp.size = Vector3(0.016, 0.012, 0.006)
	var lit := StandardMaterial3D.new()
	lit.vertex_color_use_as_albedo = true
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp.material = lit
	_lamps.mesh = lamp
	_lamps.instance_count = mini(_blocks.size(), slots.size())
	for i in _lamps.instance_count:
		var slot: Dictionary = slots[i]
		_lamps.set_instance_transform(i, Transform3D(Basis(Vector3.UP, slot["yaw"]), slot["position"] + Vector3(-0.035, 0.034, 0.0).rotated(Vector3.UP, slot["yaw"])))
	var lamps := MultiMeshInstance3D.new()
	lamps.multimesh = _lamps
	lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamps)
	_wires.transform_format = MultiMesh.TRANSFORM_3D
	_wires.use_colors = true
	var wire := BoxMesh.new()
	wire.size = Vector3(0.006, 0.006, 1.0)
	var wire_material := StandardMaterial3D.new()
	wire_material.vertex_color_use_as_albedo = true
	wire.material = wire_material
	_wires.mesh = wire
	var wires := MultiMeshInstance3D.new()
	wires.multimesh = _wires
	wires.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wires)
	refresh()


## E at the face of a row: the block nearest the point pressed.
func use_at(point: Vector3, row: Dictionary) -> void:
	var local := to_local(point)
	var nearest := -1
	var best := INF
	for i in range(row["first"], mini(row["first"] + row["count"], _blocks.size())):
		var distance: float = local.distance_squared_to(slots[i]["position"])
		if distance < best:
			best = distance
			nearest = i
	if nearest < 0 or best > 0.01:
		return
	press(_blocks[nearest])


## The block pressed: pick up, complete, put down, or take out a jumper.
func press(block: String) -> void:
	var jumpers: Dictionary = archive.lines.jumpers[vault]
	if holding == "":
		if jumpers.has(block):
			archive.lines.unpatch(vault, block)
		else:
			holding = block
	elif holding == block:
		holding = ""
	elif not jumpers.has(block):
		archive.lines.patch(vault, holding, block)
		holding = ""
	refresh()


func _process(delta: float) -> void:
	_since += delta
	_flash += delta
	if _since >= 0.25:
		_since = 0.0
		_show_lamps()


## Redraws the jumpers and the lamps.
func refresh() -> void:
	var pairs := []
	var jumpers: Dictionary = archive.lines.jumpers[vault]
	for block: String in jumpers:
		if block < jumpers[block]:
			pairs.append([block, jumpers[block]])
	_wires.instance_count = pairs.size()
	for i in pairs.size():
		var a := _blocks.find(pairs[i][0])
		var b := _blocks.find(pairs[i][1])
		if a < 0 or b < 0 or a >= slots.size() or b >= slots.size():
			_wires.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			continue
		var out_a := Vector3(sin(slots[a]["yaw"]), 0.0, cos(slots[a]["yaw"]))
		var from: Vector3 = slots[a]["position"] + out_a * 0.01
		var to: Vector3 = slots[b]["position"] + Vector3(sin(slots[b]["yaw"]), 0.0, cos(slots[b]["yaw"])) * 0.01
		var length := maxf(from.distance_to(to), 0.01)
		var basis := Basis.looking_at(to - from, Vector3.UP if absf((to - from).normalized().y) < 0.99 else out_a) if from.distance_to(to) > 0.001 else Basis()
		_wires.set_instance_transform(i, Transform3D(basis * Basis.from_scale(Vector3(1.0, 1.0, length)), (from + to) * 0.5))
		_wires.set_instance_color(i, JUMPER_COLOURS[i % 2])
	_show_lamps()


func _show_lamps() -> void:
	var jumpers: Dictionary = archive.lines.jumpers[vault]
	var carrying := {}
	for transfer in archive.transfers:
		if transfer.get("line", false):
			for hop: Array in archive.lines.trace(transfer["from"])["hops"]:
				if hop[0] == vault:
					carrying[hop[1]] = true
					carrying[hop[2]] = true
	var flash_on := fmod(_flash, 0.6) < 0.3
	var powered := archive.power.live(vault)
	for i in _lamps.instance_count:
		var block: String = _blocks[i]
		var colour := LAMP_DARK
		if not powered:
			pass
		elif block == holding:
			colour = LAMP_PATCHED if flash_on else LAMP_DARK
		elif carrying.has(block):
			colour = LAMP_CARRYING
		elif jumpers.has(block):
			colour = LAMP_PATCHED
		_lamps.set_instance_color(i, colour)
