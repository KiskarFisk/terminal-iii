class_name AreaBuilder
extends RefCounted
## Builds the scene for one area from its AreaLayout's description, whatever the carving
## method: one mesh with floor, ceiling and wall surfaces, trimesh collision, light
## fixtures, exits, the breaker box beside the doorway, the base terminal and props.

const SURFACE_SHADER := preload("res://source/rendering/building_surface.gdshader")
const FIXTURE_COLOUR := Color(0.92, 0.96, 1.0)


static func build(layout: AreaLayout) -> Area:
	var area := Area.new()
	area.name = "Area"
	var mesh := _build_mesh(layout)
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = mesh
	area.add_child(mesh_instance)

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	area.add_child(body)

	_add_fixtures(area, layout)
	for exit in layout.exits:
		if exit.has("doorway"):
			_add_lintel(area, layout, exit)
			_add_doorway_lamp(area, layout, exit)
		else:
			_add_exit(area, exit)
	if not layout.exits.is_empty():
		_add_breaker_box(area, layout.exits[0])
	if layout.has_terminal:
		_add_base_terminal(area, layout)
	_add_props(area, layout)
	_add_storage_terminals(area, layout)
	_add_stairs(area, layout)
	if layout.fog_density > 0.0:
		_add_fog(area, layout)
	return area


## A fog volume over the whole area, thickening the building's fog inside it.
static func _add_fog(area: Area, layout: AreaLayout) -> void:
	var fog := FogVolume.new()
	fog.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	fog.size = Vector3(layout.size.x * layout.cell_size, layout.ceiling_height, layout.size.y * layout.cell_size)
	fog.position = fog.size * 0.5
	var material := FogMaterial.new()
	material.density = layout.fog_density
	fog.material = material
	area.add_child(fog)


## Storage terminals, instanced hall by hall: one mesh per part of the casing for the whole hall,
## and one body holding every desk's collision. Every screen shows the same dim phosphor glow,
## on the area's circuit (docs/area_design.md section 2.4).
## ponytail: no live display pipelines yet; give the nearest terminals a shared pool of them when
## storage terminals hold data.
static func _add_storage_terminals(area: Area, layout: AreaLayout) -> void:
	if layout.storage_terminals.is_empty():
		return
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.02, 0.02, 0.02)
	glow.roughness = 0.35
	glow.emission_enabled = true
	glow.emission = Terminal.phosphor_colour("P39")
	glow.emission_energy_multiplier = 0.2
	glow.set_meta("energy", 0.2)
	area.lamp_materials.append(glow)
	var screen := QuadMesh.new()
	screen.size = Vector2(Terminal.SCREEN_SIZE, Terminal.SCREEN_SIZE)
	screen.material = glow
	var collision := BoxShape3D.new()
	collision.size = Terminal.COLLISION_SIZE

	var halls := {}
	for terminal in layout.storage_terminals:
		halls.get_or_add(terminal["hall"], []).append(terminal)
	for hall: int in halls:
		var placements: Array = halls[hall]
		for part: Dictionary in Terminal.CASING_PARTS:
			var box := BoxMesh.new()
			box.size = part["size"]
			var material := StandardMaterial3D.new()
			material.albedo_color = part["colour"]
			box.material = material
			area.add_child(_instanced(box, placements, Transform3D(Basis(), part["position"])))
		var screens := _instanced(screen, placements, Transform3D(Basis(), Terminal.SCREEN_CENTRE))
		screens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		screens.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		area.add_child(screens)
		var body := StaticBody3D.new()
		for placement: Dictionary in placements:
			var shape := CollisionShape3D.new()
			shape.shape = collision
			shape.transform = Transform3D(Basis(Vector3.UP, placement["yaw"]), placement["position"]).translated_local(Terminal.COLLISION_CENTRE)
			body.add_child(shape)
		area.add_child(body)


## One mesh drawn at every placement ({ "position", "yaw" }), offset by the given transform.
static func _instanced(mesh: Mesh, placements: Array, offset: Transform3D) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = placements.size()
	for i in placements.size():
		multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, placements[i]["yaw"]), placements[i]["position"]) * offset)
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	return instance


static func _surface_material(kind: int, colour: Color, tile_size: float, roughness: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SURFACE_SHADER
	material.set_shader_parameter("surface_kind", kind)
	material.set_shader_parameter("base_colour", colour)
	material.set_shader_parameter("tile_size", tile_size)
	material.set_shader_parameter("surface_roughness", roughness)
	return material


## Adds a quad whose corners are given clockwise as seen from its front
## (Godot treats clockwise triangles as front-facing).
static func _add_quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	for vertex in [a, b, c, a, c, d]:
		tool.set_normal(normal)
		tool.add_vertex(vertex)


static func _build_mesh(layout: AreaLayout) -> ArrayMesh:
	var floor_tool := SurfaceTool.new()
	var ceiling_tool := SurfaceTool.new()
	var wall_tool := SurfaceTool.new()
	for tool in [floor_tool, ceiling_tool, wall_tool]:
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)

	var s := layout.cell_size
	var h := layout.ceiling_height
	var up := Vector3.UP * h
	# Walls may rise above the ceiling to meet the floor of the level above (stair cores).
	var wall_up := Vector3.UP * (layout.wall_height if layout.wall_height > 0.0 else h)
	for z in layout.size.y:
		for x in layout.size.x:
			var cell := Vector2i(x, z)
			if not layout.is_open(cell):
				continue
			var a := Vector3(x * s, 0.0, z * s)
			var b := Vector3((x + 1) * s, 0.0, z * s)
			var c := Vector3((x + 1) * s, 0.0, (z + 1) * s)
			var d := Vector3(x * s, 0.0, (z + 1) * s)
			if not layout.open_below.has(cell):
				_add_quad(floor_tool, a, b, c, d, Vector3.UP)
			if not layout.open_above.has(cell):
				_add_quad(ceiling_tool, a + up, d + up, c + up, b + up, Vector3.DOWN)

			var centre := Vector3((x + 0.5) * s, 0.0, (z + 0.5) * s)
			for direction in AreaLayout.DIRECTIONS:
				if layout.is_open(cell + direction) or layout.door_cells.get(cell, Vector2i.ZERO) == direction:
					continue
				var outward := Vector3(direction.x, 0.0, direction.y)
				var right := outward.cross(Vector3.UP)
				var edge := centre + outward * s * 0.5
				var left_point := edge - right * s * 0.5
				var right_point := edge + right * s * 0.5
				_add_quad(wall_tool, left_point + wall_up, right_point + wall_up, right_point, left_point, -outward)
			# Round a hole in the ceiling, the edge of the slab between the ceiling and the floor above.
			if layout.open_above.has(cell):
				for direction in AreaLayout.DIRECTIONS:
					if layout.open_above.has(cell + direction) or not layout.is_open(cell + direction):
						continue
					var outward := Vector3(direction.x, 0.0, direction.y)
					var right := outward.cross(Vector3.UP)
					var edge := centre + outward * s * 0.5
					var left_point := edge - right * s * 0.5
					var right_point := edge + right * s * 0.5
					_add_quad(wall_tool, left_point + wall_up, right_point + wall_up, right_point + up, left_point + up, -outward)

	var mesh := ArrayMesh.new()
	floor_tool.set_material(_surface_material(1, layout.floor_colour, layout.floor_tile_size, 0.6))
	floor_tool.commit(mesh)
	# A tile size of zero means a plain concrete soffit: the joints are set too far apart to show.
	var ceiling_tiles := layout.ceiling_tile_size if layout.ceiling_tile_size > 0.0 else 1000.0
	ceiling_tool.set_material(_surface_material(2, layout.ceiling_colour, ceiling_tiles, 0.9))
	ceiling_tool.commit(mesh)
	wall_tool.set_material(_surface_material(0, layout.wall_colour, 0.6, 0.85))
	wall_tool.commit(mesh)
	return mesh


static func _box(size: Vector3, colour: Color, emission := 0.0) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = colour
		material.emission_energy_multiplier = emission
		material.set_meta("energy", emission)
	box.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = box
	return instance


## A box whose glow belongs to the area's circuit and goes dark without power.
## It is kept out of global illumination: SDFGI stores emissive surfaces once and does
## not see the glow change, so a switched-off fixture would go on lighting the walls.
## The fixture's light, which SDFGI does follow, carries its contribution instead.
static func _powered_box(area: Area, size: Vector3, colour: Color, emission: float) -> MeshInstance3D:
	var box := _box(size, colour, emission)
	box.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	area.lamp_materials.append(box.mesh.material)
	return box


## A fluorescent strip and its light at each fixture of the layout; the fixture's energy
## scales both (control rooms are kept dim).
static func _add_fixtures(area: Area, layout: AreaLayout) -> void:
	var h := layout.ceiling_height
	for fixture in layout.fixtures:
		var centre: Vector3 = fixture["position"]
		var energy: float = fixture["energy"]
		var strip := _powered_box(area, Vector3(1.2, 0.05, 0.15), FIXTURE_COLOUR, 3.4 * energy)
		strip.position = centre + Vector3(0.0, h - 0.025, 0.0)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		area.add_child(strip)

		var light := OmniLight3D.new()
		light.position = centre + Vector3(0.0, h - 0.15, 0.0)
		light.light_color = FIXTURE_COLOUR
		light.light_energy = energy
		light.omni_range = 6.5
		light.shadow_enabled = true
		# ponytail: distance fade culls far lights; switch to per-area light pooling if the frame budget suffers.
		light.distance_fade_enabled = true
		light.distance_fade_begin = layout.light_fade_distance
		light.distance_fade_length = 6.0
		# Shadows stop at the general distance even where the light reaches further (storage sets).
		light.distance_fade_shadow = minf(layout.light_fade_distance, 22.0)
		area.add_child(light)
		area.lights.append(light)


## Position on the inside face of the outer wall at an exit, and the outward direction.
static func _exit_wall_point(exit: Dictionary) -> Array:
	var side: Vector2i = exit["side"]
	return [exit["position"], Vector3(side.x, 0.0, side.y)]


static func _face_wall(node: Node3D, outward: Vector3) -> void:
	# Boxes are built with their thin axis along Z; turn it to face along the outward direction.
	node.rotation.y = atan2(outward.x, outward.z)


static func _add_exit(area: Area, exit: Dictionary) -> void:
	var placement := _exit_wall_point(exit)
	var point: Vector3 = placement[0]
	var outward: Vector3 = placement[1]
	var door := _box(Vector3(1.1, 2.1, 0.06), Color(0.28, 0.3, 0.32))
	door.position = point - outward * 0.03 + Vector3(0.0, 1.05, 0.0)
	_face_wall(door, outward)
	area.add_child(door)

	var locked: bool = exit["kind"] == AreaLayout.ExitKind.LOCKED_DOOR
	var indicator := _powered_box(area, Vector3(0.12, 0.06, 0.03), Color(0.9, 0.1, 0.05) if locked else Color(0.1, 0.9, 0.2), 3.0)
	indicator.position = point - outward * 0.015 + Vector3(0.0, 2.25, 0.0)
	_face_wall(indicator, outward)
	area.add_child(indicator)


## The breaker box: a cabinet on the wall beside the doorway, with one handle (up is on)
## and a lamp showing whether the circuit is live. Local -Z faces into the area.
static func _add_breaker_box(area: Area, beside_exit: Dictionary) -> void:
	var placement := _exit_wall_point(beside_exit)
	var point: Vector3 = placement[0]
	var outward: Vector3 = placement[1]
	var right := outward.cross(Vector3.UP)
	var breaker_box := Node3D.new()
	breaker_box.name = "BreakerBox"
	breaker_box.position = point + right * 0.85 - outward * 0.06 + Vector3(0.0, 1.4, 0.0)
	_face_wall(breaker_box, outward)
	area.add_child(breaker_box)

	breaker_box.add_child(_box(Vector3(0.35, 0.5, 0.12), Color(0.45, 0.46, 0.44)))
	var handle := _box(Vector3(0.05, 0.1, 0.05), Color(0.12, 0.12, 0.12))
	handle.position = Vector3(-0.05, Area.HANDLE_ON_Y, -0.085)
	breaker_box.add_child(handle)
	area.breaker_handle = handle
	var lamp := _powered_box(area, Vector3(0.03, 0.03, 0.02), Color(0.1, 0.9, 0.2), 3.0)
	lamp.position = Vector3(0.1, 0.18, -0.07)
	breaker_box.add_child(lamp)

	var body := StaticBody3D.new()
	body.set_meta("breaker_box", area)
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(0.35, 0.5, 0.16)
	shape.shape = box_shape
	body.add_child(shape)
	breaker_box.add_child(body)


static func _add_base_terminal(area: Area, layout: AreaLayout) -> void:
	var terminal := Terminal.new()
	terminal.name = "BaseTerminal"
	terminal.designation = "BASE TERMINAL"
	terminal.position = layout.terminal_position
	terminal.rotation.y = layout.terminal_yaw
	area.add_child(terminal)
	area.terminals.append(terminal)


static func _add_props(area: Area, layout: AreaLayout) -> void:
	for prop in layout.props:
		var node := Node3D.new()
		node.position = prop["position"]
		node.rotation.y = prop["yaw"]
		area.add_child(node)
		match prop["kind"]:
			"dead_console":
				# A terminal casing whose screen is dark glass: the control room's other consoles are dead.
				Terminal.add_casing(node)
				var glass := StandardMaterial3D.new()
				glass.albedo_color = Color(0.03, 0.04, 0.035)
				glass.roughness = 0.35
				node.add_child(Terminal.screen_quad(glass))
			"rack":
				node.add_child(_static_box(Vector3(AreaLayout.SUITE_RACK_WIDTH, 2.0, AreaLayout.SUITE_RACK_DEPTH), Color(0.2, 0.21, 0.22), Vector3(0.0, 1.0, 0.0)))
				for i in 3:
					var lamp := _powered_box(area, Vector3(0.02, 0.02, 0.01), Color(0.1, 0.9, 0.2), 2.0)
					lamp.position = Vector3(-0.2 + 0.07 * i, 1.75, AreaLayout.SUITE_RACK_DEPTH * 0.5 + 0.005)
					node.add_child(lamp)
			"desk":
				node.add_child(_static_box(Vector3(1.4, 0.75, 0.7), Color(0.35, 0.34, 0.31), Vector3(0.0, 0.375, 0.0)))
			"clock":
				var clock := WallClock.new()
				clock.area = area
				clock.seconds = prop["start_seconds"]
				node.add_child(clock)


## A box with collision.
static func _static_box(size: Vector3, colour: Color, position: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = position
	body.add_child(_box(size, colour))
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	return body


## Head of a doorway of the building plan: the wall above the door, from door height to the
## ceiling, through the depth of the area's wall. The door itself belongs to the building
## (SlidingDoor), shared by the two areas.
static func _add_lintel(area: Area, layout: AreaLayout, exit: Dictionary) -> void:
	var head := layout.ceiling_height - SlidingDoor.OPENING_HEIGHT
	if head <= 0.0:
		return
	var side: Vector2i = exit["side"]
	var outward := Vector3(side.x, 0.0, side.y)
	# A little wider than the doorway, so its ends sit inside the side walls rather than flush.
	var lintel := _box(Vector3(layout.cell_size + 0.04, head, layout.cell_size), Color(0.7, 0.69, 0.64))
	lintel.position = exit["position"] + outward * layout.cell_size * 0.5 + Vector3(0.0, SlidingDoor.OPENING_HEIGHT + head * 0.5, 0.0)
	area.add_child(lintel)


## Flights of steps, the solid boxes of a stair (landings, well walls, rails) and signs.
## Each flight is drawn as steps but walked as a smooth ramp beneath their nosings, so the
## player rises evenly instead of catching on every riser.
static func _add_stairs(area: Area, layout: AreaLayout) -> void:
	var concrete := Color(0.5, 0.5, 0.48)
	for flight in layout.flights:
		var direction: Vector3 = flight["direction"]
		var start: Vector3 = flight["start"]
		var base: float = flight["base"]
		var rise: float = flight["rise"]
		var run: float = flight["run"]
		var width: float = flight["width"]
		var risers: int = flight["risers"]
		var riser := rise / risers
		var going := run / risers
		var yaw := atan2(direction.x, direction.z)
		for i in risers:
			var step := _box(Vector3(width, riser + 0.15, going), concrete)
			step.position = start + direction * going * (i + 0.5) + Vector3.UP * (base + riser * (i + 1) - (riser + 0.15) * 0.5)
			step.rotation.y = yaw
			area.add_child(step)
		var forward := (direction * run + Vector3.UP * rise).normalized()
		var x_axis := Vector3.UP.cross(forward).normalized()
		var y_axis := forward.cross(x_axis)
		var ramp := StaticBody3D.new()
		var middle := start + direction * run * 0.5 + Vector3.UP * (base + rise * 0.5)
		ramp.transform = Transform3D(Basis(x_axis, y_axis, forward), middle - y_axis * 0.05)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(width, 0.1, sqrt(run * run + rise * rise))
		shape.shape = box
		ramp.add_child(shape)
		area.add_child(ramp)
	for solid in layout.solids:
		var body := _static_box(solid["size"], solid["colour"], solid["centre"])
		body.rotation.y = solid["yaw"]
		area.add_child(body)
	for entry in layout.signs:
		var mount := Node3D.new()
		mount.position = entry["position"]
		mount.rotation.y = entry["yaw"]
		area.add_child(mount)
		var panel := Sign.make(entry["text"], entry["glyph_height"], entry["ink"], entry["background"])
		mount.add_child(panel)
		if entry.get("board", false):
			# A plate with depth and a pale edge, fixed to the wall, the lettering on its face.
			var face: Vector2 = panel.mesh.size
			var plate := _box(Vector3(face.x + 0.12, face.y + 0.12, 0.03), Color(0.8, 0.78, 0.7))
			plate.position.z = -0.015
			mount.add_child(plate)
			var inner := _box(Vector3(face.x + 0.06, face.y + 0.06, 0.005), entry["background"])
			inner.position.z = 0.0025
			mount.add_child(inner)
			panel.position.z = 0.007
	for lamp in layout.wall_lamps:
		_add_wall_lamp(area, lamp["position"], lamp["yaw"], lamp["energy"])


## A small lamp in the head of a doorway, on the area's circuit, so the way through the wall is
## never in the dark. Each area lights its own half of the doorway, either side of the door.
static func _add_doorway_lamp(area: Area, layout: AreaLayout, exit: Dictionary) -> void:
	var side: Vector2i = exit["side"]
	var centre: Vector3 = exit["position"] + Vector3(side.x, 0.0, side.y) * layout.cell_size * 0.4
	var lamp := _powered_box(area, Vector3(0.3, 0.04, 0.12), FIXTURE_COLOUR, 2.5)
	lamp.position = centre + Vector3.UP * (SlidingDoor.OPENING_HEIGHT - 0.02)
	lamp.rotation.y = atan2(side.x, side.y)
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	area.add_child(lamp)
	var light := OmniLight3D.new()
	light.position = centre + Vector3.UP * (SlidingDoor.OPENING_HEIGHT - 0.12)
	light.light_color = FIXTURE_COLOUR
	light.light_energy = 0.6
	light.omni_range = 3.5
	light.shadow_enabled = true
	light.distance_fade_enabled = true
	light.distance_fade_begin = 22.0
	light.distance_fade_length = 6.0
	area.add_child(light)
	area.lights.append(light)


## A caged bulkhead lamp on a wall, facing along the yaw, on the area's circuit.
static func _add_wall_lamp(area: Area, position: Vector3, yaw: float, energy: float) -> void:
	var mount := Node3D.new()
	mount.position = position
	mount.rotation.y = yaw
	area.add_child(mount)
	var base := _box(Vector3(0.26, 0.16, 0.05), Color(0.3, 0.3, 0.29))
	base.position.z = 0.025
	mount.add_child(base)
	var glass := _powered_box(area, Vector3(0.2, 0.1, 0.06), Color(1.0, 0.92, 0.75), 2.5)
	glass.position.z = 0.08
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mount.add_child(glass)
	for bar in 3:
		var cage := _box(Vector3(0.012, 0.14, 0.012), Color(0.15, 0.15, 0.15))
		cage.position = Vector3(-0.08 + 0.08 * bar, 0.0, 0.115)
		mount.add_child(cage)
	var light := OmniLight3D.new()
	light.position = Vector3(0.0, 0.0, 0.3)
	light.light_color = Color(1.0, 0.92, 0.78)
	light.light_energy = energy
	light.omni_range = 6.0
	light.shadow_enabled = true
	light.distance_fade_enabled = true
	light.distance_fade_begin = 22.0
	light.distance_fade_length = 6.0
	mount.add_child(light)
	area.lights.append(light)
