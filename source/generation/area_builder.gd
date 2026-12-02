class_name AreaBuilder
extends RefCounted
## Builds the scene for one area from its AreaLayout's description, whatever the carving
## method: one mesh with floor, ceiling and wall surfaces, trimesh collision, light
## fixtures, exits, the breaker box beside the doorway, the base terminal and props.

const SURFACE_SHADER := preload("res://source/rendering/building_surface.gdshader")
const NUMBER_LABEL_SHADER := preload("res://source/rendering/number_label.gdshader")
const FIXTURE_COLOUR := Color(0.92, 0.96, 1.0)


## Makes, once, what every area built later shares: the synthesised sounds and the lettering
## tables. Done while the game starts rather than in the frame an area first needs one.
static func prepare() -> void:
	_hum_stream()
	_fan_stream()
	_drone_stream()
	_hiss_stream()
	_clunk_stream()
	Terminal.phosphor_colour("P39")
	Sign.render("0", Color.WHITE)


## `surfaces`, if given, are the layout's mesh_surfaces(), made beforehand (on a worker thread).
static func build(layout: AreaLayout, surfaces: Array = []) -> Area:
	var area := Area.new()
	area.name = "Area"
	var mesh := _build_mesh(layout, surfaces if not surfaces.is_empty() else mesh_surfaces(layout))
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = mesh
	# The surfaces are one-sided, facing into the area: cast from both faces, or a light beyond a wall
	# (in the next area) shines through it.
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	area.add_child(mesh_instance)

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	area.add_child(body)

	# Each hall of a storage set is a section on its own circuit, with its own breaker box.
	for breaker in layout.storage_breakers:
		var section := Area.new()
		section.name = "Hall%d" % breaker["hall"]
		area.sections[breaker["hall"]] = section
		area.add_child(section)
		var outward: Vector3 = breaker["outward"]
		_build_breaker_box(section, breaker["position"] - outward * 0.06 + Vector3(0.0, 1.4, 0.0), outward)
	_add_fixtures(area, layout)
	for exit in layout.exits:
		if exit.has("doorway"):
			_add_lintel(area, layout, exit)
			_add_doorway_lamp(area, layout, exit)
		else:
			_add_exit(area, exit)
	for entry in layout.inner_doors:
		var door := SlidingDoor.new()
		door.position = entry["position"]
		door.rotation.y = entry["yaw"]
		door.wall_face = layout.cell_size * 0.5
		area.inner_doors.append(door)
		area.add_child(door)
	if not layout.gate_door.is_empty():
		var gate := GateDoor.new()
		gate.position = layout.gate_door["position"]
		gate.rotation.y = layout.gate_door["yaw"]
		gate.wall_face = layout.cell_size * 0.5
		gate.beyond = layout.gate_door["beyond"]
		gate.motor_stream = _drone_stream()
		gate.clunk_stream = _clunk_stream()
		area.gate_door = gate
		area.add_child(gate)
	if not layout.exits.is_empty() and layout.has_breaker:
		_add_breaker_box(area, layout.exits[0])
	if layout.has_terminal:
		_add_base_terminal(area, layout)
	_add_props(area, layout)
	_add_storage_terminals(area, layout)
	_add_cylinders(area, layout)
	_add_instanced(area, layout)
	_add_indicators(area, layout)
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
## on the area's circuit (docs/area_design.md section 2.4); a StoragePool moves working terminals onto
## the ones nearest the player.
static func _add_storage_terminals(area: Area, layout: AreaLayout) -> void:
	if layout.storage_terminals.is_empty():
		return
	var collision := BoxShape3D.new()
	collision.size = Terminal.COLLISION_SIZE

	var pool := StoragePool.new()
	area.storage_pool = pool
	var halls := {}
	for terminal in layout.storage_terminals:
		halls.get_or_add(terminal["hall"], []).append(terminal)
	for hall: int in halls:
		var placements: Array = halls[hall]
		# The dim screens of a hall are on its section's circuit.
		var glow := StandardMaterial3D.new()
		glow.albedo_color = Color(0.02, 0.02, 0.02)
		glow.roughness = 0.35
		glow.emission_enabled = true
		glow.emission = Terminal.phosphor_colour("P39")
		glow.emission_energy_multiplier = 0.2
		glow.set_meta("energy", 0.2)
		area.sections.get(hall, area).lamp_materials.append(glow)
		var screen := QuadMesh.new()
		screen.size = Vector2(Terminal.SCREEN_SIZE, Terminal.SCREEN_SIZE)
		screen.material = glow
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
		# One body per hall; the shape the player faces tells which terminal it is.
		var body := StaticBody3D.new()
		var numbers: Array[int] = []
		for i in placements.size():
			var placement: Dictionary = placements[i]
			var shape := CollisionShape3D.new()
			shape.shape = collision
			shape.transform = Transform3D(Basis(Vector3.UP, placement["yaw"]), placement["position"]).translated_local(Terminal.COLLISION_CENTRE)
			body.add_child(shape)
			numbers.append(placement["number"])
			pool.placements[placement["number"]] = {"position": placement["position"], "yaw": placement["yaw"], "screens": screens.multimesh, "index": i, "hall": hall}
		body.set_meta("storage_pool", pool)
		body.set_meta("storage_numbers", numbers)
		area.add_child(body)
	area.add_child(pool)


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
## (Godot treats clockwise triangles as front-facing) to a surface's vertex and normal arrays.
static func _add_quad(surface: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	var vertices: PackedVector3Array = surface[0]
	var normals: PackedVector3Array = surface[1]
	vertices.append_array([a, b, c, a, c, d])
	for i in 6:
		normals.append(normal)


## Floor, ceiling and walls: [vertices, normals] for each of the three surfaces. Floor and ceiling
## are laid in strips, one quad for each run of cells along a row, so the mesh and its collision have
## few triangles; the surface shader works from world position, so a strip looks the same as the
## cells it covers. Plain data, safe to make off the main thread.
static func mesh_surfaces(layout: AreaLayout) -> Array:
	var floor_surface := [PackedVector3Array(), PackedVector3Array()]
	var ceiling_surface := [PackedVector3Array(), PackedVector3Array()]
	var wall_surface := [PackedVector3Array(), PackedVector3Array()]

	var s := layout.cell_size
	var h := layout.ceiling_height
	var up := Vector3.UP * h
	# Walls may rise above the ceiling to meet the floor of the level above (stair cores).
	var wall_up := Vector3.UP * (layout.wall_height if layout.wall_height > 0.0 else h)
	for z in layout.size.y:
		var floor_run := -1
		var ceiling_run := -1
		for x in layout.size.x + 1:
			var cell := Vector2i(x, z)
			var open := x < layout.size.x and layout.is_open(cell)
			# A strip ends where the run of floor (or of ceiling) along the row ends.
			var floored := open and not layout.open_below.has(cell)
			var ceiled := open and not layout.open_above.has(cell)
			if floor_run >= 0 and not floored:
				_add_quad(floor_surface, Vector3(floor_run * s, 0.0, z * s), Vector3(x * s, 0.0, z * s), Vector3(x * s, 0.0, (z + 1) * s), Vector3(floor_run * s, 0.0, (z + 1) * s), Vector3.UP)
				floor_run = -1
			elif floor_run < 0 and floored:
				floor_run = x
			if ceiling_run >= 0 and not ceiled:
				_add_quad(ceiling_surface, Vector3(ceiling_run * s, h, z * s), Vector3(ceiling_run * s, h, (z + 1) * s), Vector3(x * s, h, (z + 1) * s), Vector3(x * s, h, z * s), Vector3.DOWN)
				ceiling_run = -1
			elif ceiling_run < 0 and ceiled:
				ceiling_run = x
			if not open:
				continue

			var centre := Vector3((x + 0.5) * s, 0.0, (z + 0.5) * s)
			for direction in AreaLayout.DIRECTIONS:
				if layout.is_open(cell + direction) or layout.door_cells.get(cell, Vector2i.ZERO) == direction:
					continue
				var outward := Vector3(direction.x, 0.0, direction.y)
				var right := outward.cross(Vector3.UP)
				var edge := centre + outward * s * 0.5
				var left_point := edge - right * s * 0.5
				var right_point := edge + right * s * 0.5
				_add_quad(wall_surface, left_point + wall_up, right_point + wall_up, right_point, left_point, -outward)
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
					_add_quad(wall_surface, left_point + wall_up, right_point + wall_up, right_point + up, left_point + up, -outward)
	return [floor_surface, ceiling_surface, wall_surface]


## The area's mesh from its surfaces (mesh_surfaces), each with its material.
static func _build_mesh(layout: AreaLayout, surfaces: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	# A tile size of zero means a plain concrete soffit: the joints are set too far apart to show.
	var ceiling_tiles := layout.ceiling_tile_size if layout.ceiling_tile_size > 0.0 else 1000.0
	for entry in [[surfaces[0], _surface_material(1, layout.floor_colour, layout.floor_tile_size, 0.6)],
			[surfaces[1], _surface_material(2, layout.ceiling_colour, ceiling_tiles, 0.9)],
			[surfaces[2], _surface_material(0, layout.wall_colour, 0.6, 0.85)]]:
		var surface: Array = entry[0]
		if surface[0].is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = surface[0]
		arrays[Mesh.ARRAY_NORMAL] = surface[1]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, entry[1])
	return mesh


## Plain boxes of one size and colour share one mesh and material: fewer resources to make, and
## fewer for the renderer to tell apart. A glowing box has its own, since its glow is switched.
static var _plain_boxes := {}


static func _box(size: Vector3, colour: Color, emission := 0.0) -> MeshInstance3D:
	var key := "%s %s" % [size, colour]
	if emission == 0.0 and _plain_boxes.has(key):
		var shared := MeshInstance3D.new()
		shared.mesh = _plain_boxes[key]
		return shared
	var box := BoxMesh.new()
	box.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	if colour.a < 1.0:
		# See-through, as a wire-mesh panel.
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = colour
		material.emission_energy_multiplier = emission
		material.set_meta("energy", emission)
	box.material = material
	if emission == 0.0:
		_plain_boxes[key] = box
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


## A fluorescent strip and its light at each fixture of the layout, or a high-bay lamp; the
## fixture's energy scales both (control rooms are kept dim). A fixture may give the height of
## the ceiling above it, where that differs from the area's.
static func _add_fixtures(area: Area, layout: AreaLayout) -> void:
	for fixture in layout.fixtures:
		var centre: Vector3 = fixture["position"]
		var energy: float = fixture["energy"]
		var h: float = fixture.get("ceiling", layout.ceiling_height)
		if fixture.get("high_bay", false):
			_add_high_bay(area, layout, centre + Vector3.UP * h, energy)
			continue
		var colour: Color = fixture.get("colour", FIXTURE_COLOUR)
		# A hall's fixtures are on its section's circuit.
		var target: Area = area.sections.get(fixture.get("section", 0), area)
		if fixture.get("dead", false):
			# A dead tube: the fitting is there, dark.
			var dark := _box(Vector3(1.2, 0.05, 0.15), colour.darkened(0.6))
			dark.position = centre + Vector3(0.0, h - 0.025, 0.0)
			area.add_child(dark)
			continue
		var strip := _powered_box(target, Vector3(1.2, 0.05, 0.15), colour, 3.4 * energy)
		strip.position = centre + Vector3(0.0, h - 0.025, 0.0)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		target.add_child(strip)

		var light := OmniLight3D.new()
		light.position = centre + Vector3(0.0, h - 0.15, 0.0)
		light.light_color = colour
		light.light_energy = energy
		light.omni_range = 6.5
		light.shadow_enabled = true
		# A smaller depth bias than the default, so thin things (doors) meeting a wall let no light slip past
		# them; smaller still and the walls show shadow acne.
		light.shadow_bias = 0.04
		# ponytail: distance fade culls far lights; switch to per-area light pooling if the frame budget suffers.
		light.distance_fade_enabled = true
		light.distance_fade_begin = layout.light_fade_distance
		light.distance_fade_length = 6.0
		# Shadows stop at the general distance even where the light reaches further (storage sets).
		light.distance_fade_shadow = minf(layout.light_fade_distance, 22.0)
		target.add_child(light)
		target.lights.append(light)


## A high-bay mercury-vapour lamp hanging on a rod from the ceiling point given, in its cold
## blue-green light (docs/area_design.md section 4.4).
static func _add_high_bay(area: Area, layout: AreaLayout, ceiling: Vector3, energy: float) -> void:
	var rod := _box(Vector3(0.03, 0.8, 0.03), Color(0.2, 0.2, 0.2))
	rod.position = ceiling - Vector3.UP * 0.4
	area.add_child(rod)
	var shade := CylinderMesh.new()
	shade.top_radius = 0.08
	shade.bottom_radius = 0.32
	shade.height = 0.3
	var shade_material := StandardMaterial3D.new()
	shade_material.albedo_color = Color(0.3, 0.31, 0.3)
	shade.material = shade_material
	var housing := MeshInstance3D.new()
	housing.mesh = shade
	housing.position = ceiling - Vector3.UP * 0.95
	# The light hangs below the shade; its shadow on the ceiling would be a hard black disc.
	housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	area.add_child(housing)
	var glass := _powered_box(area, Vector3(0.36, 0.02, 0.36), AreaLayout.MERCURY_COLOUR, 3.0 * energy)
	glass.position = ceiling - Vector3.UP * 1.1
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	area.add_child(glass)
	var light := OmniLight3D.new()
	light.position = ceiling - Vector3.UP * 1.3
	light.light_color = AreaLayout.MERCURY_COLOUR
	light.light_energy = 2.2 * energy
	light.omni_range = 16.0
	light.shadow_enabled = true
	light.shadow_bias = 0.04
	light.distance_fade_enabled = true
	light.distance_fade_begin = layout.light_fade_distance
	light.distance_fade_length = 6.0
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
	_build_breaker_box(area, point + right * 0.85 - outward * 0.06 + Vector3(0.0, 1.4, 0.0), outward)


## The breaker box of an area (or a section of one) at a point, its back to the wall facing outward.
static func _build_breaker_box(area: Area, at: Vector3, outward: Vector3) -> void:
	var breaker_box := Node3D.new()
	breaker_box.name = "BreakerBox"
	breaker_box.position = at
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
	var overload := _box(Vector3(0.03, 0.03, 0.02), Color(0.9, 0.1, 0.05), 0.001)
	overload.position = Vector3(0.1, 0.12, -0.07)
	overload.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	breaker_box.add_child(overload)
	area.overload_lamp = overload.mesh.material
	area.overload_lamp.emission_energy_multiplier = 0.0
	# The SUPPLY lamp is lit while the area feeding this one is live, whether or not this breaker is
	# closed: it is on the incoming side, not the area's circuit.
	var supply := _box(Vector3(0.03, 0.03, 0.02), Color(1.0, 0.75, 0.2), 0.001)
	supply.position = Vector3(0.1, 0.06, -0.07)
	supply.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	breaker_box.add_child(supply)
	area.supply_lamp = supply.mesh.material
	area.supply_lamp.emission_energy_multiplier = 0.0
	for label in [["ON", 0.18], ["OVERLOAD", 0.12], ["SUPPLY", 0.06]]:
		breaker_label(breaker_box, label[0], Vector3(0.03, label[1], -0.061), 0.012)
	# A dial thermometer for the area beneath the lamps: a pale face, a red mark at the trip point, a
	# needle turning with the temperature (Area.show_temperature).
	var dial := _box(Vector3(0.08, 0.08, 0.01), Color(0.88, 0.87, 0.82))
	dial.position = Vector3(-0.12, -0.15, -0.065)
	breaker_box.add_child(dial)
	var mark := Node3D.new()
	mark.position = Vector3(-0.12, -0.15, -0.071)
	mark.rotation.z = -Area.dial_angle(ClimateSystem.TRIP)
	var red := _box(Vector3(0.005, 0.014, 0.002), Color(0.8, 0.1, 0.05))
	red.position.y = 0.028
	mark.add_child(red)
	breaker_box.add_child(mark)
	var needle := Node3D.new()
	needle.position = Vector3(-0.12, -0.15, -0.072)
	var pointer := _box(Vector3(0.004, 0.032, 0.002), Color(0.05, 0.05, 0.05))
	pointer.position.y = 0.014
	needle.add_child(pointer)
	breaker_box.add_child(needle)
	area.thermometer = needle
	breaker_label(breaker_box, "TEMP", Vector3(-0.12, -0.205, -0.066), 0.01)
	area.breaker_box = breaker_box
	area.breaker_sound = AudioStreamPlayer3D.new()
	area.breaker_sound.stream = _clunk_stream()
	area.breaker_sound.unit_size = 2.0
	area.breaker_sound.max_distance = 20.0
	breaker_box.add_child(area.breaker_sound)

	var body := StaticBody3D.new()
	body.set_meta("breaker_box", area)
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(0.35, 0.5, 0.16)
	shape.shape = box_shape
	body.add_child(shape)
	breaker_box.add_child(body)


## Lettering on the face of a breaker box (whose local -Z faces into the area), centred on `at`;
## on a pale plate where `plate` is set.
static func breaker_label(breaker_box: Node3D, text: String, at: Vector3, glyph_height: float, plate := false) -> void:
	var panel := Sign.make(text, glyph_height, Color(0.08, 0.08, 0.08), Color(0.86, 0.85, 0.8) if plate else Color(0, 0, 0, 0))
	panel.position = at
	panel.rotation.y = PI
	breaker_box.add_child(panel)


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
			"ledger_volume":
				# A bound volume of the index, read with E (the building gives it its reading).
				var spine := AreaLayout.LEDGER_SPINE
				var volume := _static_box(Vector3(spine.x, spine.y, spine.z), Color(0.12, 0.2, 0.14), Vector3(0.0, spine.y * 0.5, 0.0))
				volume.set_meta("ledger_volume", prop["volume"])
				node.add_child(volume)
				area.ledger_volumes.append(volume)
			"ledger_board":
				area.ledger_board = node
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
			"disk_pack":
				pass  # Placed by the building, which knows whether the pack is still there.
			"generator":
				_add_generator(area, node, prop)
			"switchgear_cabinet":
				node.add_child(_static_box(Vector3(0.8, 2.0, 0.6), Color(0.42, 0.44, 0.42), Vector3(0.0, 1.0, 0.0)))
				var handle := _box(Vector3(0.06, 0.25, 0.06), Color(0.1, 0.1, 0.1))
				handle.position = Vector3(0.26, 1.1, 0.33)
				node.add_child(handle)
			"terminal":
				var terminal := Terminal.new()
				terminal.name = prop["designation"].capitalize().replace(" ", "")
				terminal.designation = prop["designation"]
				terminal.startup_lines = prop["lines"]
				node.add_child(terminal)
				area.terminals.append(terminal)
			"air_handling_unit":
				_add_air_handling_unit(area, node, prop)
			"chiller":
				_add_chiller(node, prop)
			"selector_valve":
				_add_selector_valve(node, prop)
			"zone_panel":
				_add_zone_panel(area, node, prop)
			"sound":
				var streams := {"hiss": _hiss_stream, "fan": _fan_stream, "hum": _hum_stream}
				var player := _add_sound(node, streams[prop["stream"]].call(), 4.0, 30.0, prop["volume"])
				if prop["powered"]:
					area.sounds.append(player)


## A generating set on its plinth, built from boxes and cylinders: engine, radiator at the back,
## alternator at the front, exhaust rising to the ceiling and a control cabinet on the floor before
## it (local +Z). The status lamps are on the station supply, not the area's circuit. A running
## set drones.
static func _add_generator(area: Area, node: Node3D, prop: Dictionary) -> void:
	var hazard := _box(Vector3(2.9, 0.01, 5.9), AreaLayout.HAZARD_YELLOW)
	hazard.position.y = 0.005
	node.add_child(hazard)
	node.add_child(_static_box(Vector3(2.6, 0.3, 5.6), Color(0.5, 0.5, 0.48), Vector3(0.0, 0.15, 0.0)))
	node.add_child(_static_box(Vector3(1.6, 1.8, 3.2), Color(0.24, 0.31, 0.29), Vector3(0.0, 1.2, -0.8)))
	node.add_child(_static_box(Vector3(2.0, 2.2, 0.4), Color(0.18, 0.18, 0.18), Vector3(0.0, 1.4, -2.6)))
	var alternator := _static_cylinder(0.8, 1.6, Color(0.3, 0.33, 0.36))
	alternator.position = Vector3(0.0, 1.15, 1.6)
	alternator.rotation.x = PI / 2.0
	node.add_child(alternator)
	var rise: float = prop["ceiling"] - 2.1
	var exhaust := _static_cylinder(0.2, rise, Color(0.35, 0.33, 0.3))
	exhaust.position = Vector3(0.0, 2.1 + rise * 0.5, -1.4)
	node.add_child(exhaust)
	node.add_child(_static_box(Vector3(0.8, 1.8, 0.5), Color(0.42, 0.44, 0.42), Vector3(0.0, 0.9, 3.4)))
	var running: bool = prop["running"]
	# RUN, STANDBY, TRIP; the power system lights them as the set's state changes.
	var lamps := []
	for colour: Color in [Color(0.1, 0.9, 0.2), Color(0.95, 0.6, 0.1), Color(0.9, 0.1, 0.05)]:
		var lamp := _box(Vector3(0.08, 0.08, 0.02), colour, 0.001)
		lamp.position = Vector3(-0.2 + 0.2 * lamps.size(), 1.45, 3.66)
		node.add_child(lamp)
		lamps.append(lamp.mesh.material)
	# Each set starts at its own point in the loop, so two sets do not sound as one.
	var drone := _add_sound(node, _drone_stream(), 8.0, 70.0, -4.0, prop["number"] * 0.37)
	area.generators[prop["number"]] = {"lamps": lamps, "sound": drone, "node": node}
	area.show_unit(prop["number"], "ON LINE" if running else "STOPPED", 0)


## A selector valve on the valve wall (local +Z is out from the wall, whose face is 0.25 m behind
## the origin): fed from the header above, its distribution pipe rising and leaving through the wall.
static func _add_selector_valve(node: Node3D, prop: Dictionary) -> void:
	var header: float = prop["header"]
	var outlet_top: float = prop["ceiling"] - 0.3
	var grey := AreaLayout.PIPE_GREY
	for part in [
		[Vector3(0.08, header - 1.6, 0.08), grey, Vector3(0.0, (1.6 + header) * 0.5, 0.05)],
		[Vector3(0.22, 0.28, 0.22), Color(0.55, 0.48, 0.28), Vector3(0.0, 1.5, 0.05)],
		[Vector3(0.36, 0.04, 0.04), Color(0.1, 0.1, 0.1), Vector3(0.16, 1.52, 0.2)],
		[Vector3(0.08, outlet_top - 1.5, 0.08), grey, Vector3(0.2, (1.5 + outlet_top) * 0.5, 0.05)],
		[Vector3(0.08, 0.08, 0.32), grey, Vector3(0.2, outlet_top, -0.1)],
		[Vector3(0.14, 0.06, 0.08), grey, Vector3(0.1, 1.5, 0.05)],
	]:
		var box := _box(part[0], part[1])
		box.position = part[2]
		node.add_child(box)


## The zone panel on the wall (local +Z out from it): a row per zone, with a lamp for armed (lit)
## and one for released, on the area's circuit. Indication only.
static func _add_zone_panel(area: Area, node: Node3D, prop: Dictionary) -> void:
	var rows: Array = prop["rows"]
	var glyph := 0.045
	var lettering := Sign.make("\n".join(rows), glyph, Color(0.9, 0.9, 0.85), Color(0.12, 0.12, 0.12))
	var face: Vector2 = lettering.mesh.size
	var height := face.y + 0.3
	var centre := 1.55
	var panel := _box(Vector3(face.x + 0.45, height, 0.08), Color(0.3, 0.31, 0.3))
	panel.position = Vector3(0.0, centre, 0.04)
	node.add_child(panel)
	lettering.position = Vector3(0.1, centre - 0.05, 0.081)
	node.add_child(lettering)
	var title := Sign.make("ZONE PANEL      ARMED RELEASED", 0.03, Color(0.9, 0.9, 0.85), Color(0.3, 0.31, 0.3))
	title.position = Vector3(0.0, centre + height * 0.5 - 0.08, 0.081)
	node.add_child(title)
	var top := centre - 0.05 + face.y * 0.5
	for i in rows.size():
		var y := top - glyph * (i + 0.5)
		var armed := _powered_box(area, Vector3(0.025, 0.025, 0.01), Color(0.1, 0.9, 0.2), 3.0)
		armed.position = Vector3(-face.x * 0.5 - 0.09, y, 0.085)
		node.add_child(armed)
		var released := _box(Vector3(0.025, 0.025, 0.01), Color(0.9, 0.1, 0.05).darkened(0.8))
		released.position = Vector3(-face.x * 0.5 - 0.04, y, 0.085)
		node.add_child(released)


## Carbon dioxide cylinders, instanced: red bodies on their bank plinths, grey valve heads.
static func _add_cylinders(area: Area, layout: AreaLayout) -> void:
	if layout.cylinders.is_empty():
		return
	var parts := [[AreaLayout.CYLINDER_RADIUS, AreaLayout.CYLINDER_HEIGHT, Color(0.72, 0.08, 0.06), AreaLayout.BANK_PLINTH + AreaLayout.CYLINDER_HEIGHT * 0.5],
		[0.045, 0.14, Color(0.5, 0.5, 0.48), AreaLayout.BANK_PLINTH + AreaLayout.CYLINDER_HEIGHT + 0.07]]
	for part in parts:
		var mesh := CylinderMesh.new()
		mesh.top_radius = part[0]
		mesh.bottom_radius = part[0]
		mesh.height = part[1]
		mesh.radial_segments = 12
		var material := StandardMaterial3D.new()
		material.albedo_color = part[2]
		material.roughness = 0.4
		mesh.material = material
		area.add_child(_instanced(mesh, layout.cylinders, Transform3D(Basis(), Vector3.UP * part[3])))


static func _add_sound(node: Node3D, stream: AudioStream, unit_size: float, max_distance: float, volume_db: float, offset := 0.0) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.unit_size = unit_size
	player.max_distance = max_distance
	player.volume_db = volume_db
	player.set_meta("offset", offset)
	player.ready.connect(func() -> void: player.play(offset))
	node.add_child(player)
	return player


## An air handling unit the size of a shipping container, lying along local Z on a plinth, with
## access panels down its sides, its duct rising from the -Z end into the main duct, and its
## fans droning while the area has power.
static func _add_air_handling_unit(area: Area, node: Node3D, prop: Dictionary) -> void:
	var size := AreaLayout.AHU_SIZE
	var plinth := AreaLayout.AHU_PLINTH
	var casing := Color(0.45, 0.5, 0.55)
	node.add_child(_static_box(Vector3(size.x + 0.2, plinth, size.z + 0.2), Color(0.5, 0.5, 0.48), Vector3(0.0, plinth * 0.5, 0.0)))
	node.add_child(_static_box(size, casing, Vector3(0.0, plinth + size.y * 0.5, 0.0)))
	for side in [1.0, -1.0]:
		for i in 5:
			var panel := _box(Vector3(0.02, 1.9, 1.6), casing.darkened(0.25))
			panel.position = Vector3(side * (size.x * 0.5 + 0.01), plinth + 1.1, -size.z * 0.5 + 1.4 + i * 2.4)
			node.add_child(panel)
	var top := plinth + size.y
	var rise: float = prop["ceiling"] - top
	var riser := _box(Vector3(1.4, rise, 1.4), Color(0.6, 0.62, 0.62))
	riser.position = Vector3(0.0, top + rise * 0.5, -size.z * 0.5 + 0.9)
	node.add_child(riser)
	# Its fans drone while the unit runs (ClimateSystem), not merely while the plant has power.
	area.air_units[prop["number"]] = _add_sound(node, _fan_stream(), 6.0, 45.0, -6.0, prop["number"] * 0.53)


## A chiller with fans on its top and chilled-water pipes rising to the ceiling, and its pump
## on a skid at the +Z end, piped into it.
static func _add_chiller(node: Node3D, prop: Dictionary) -> void:
	var size := AreaLayout.CHILLER_SIZE
	node.add_child(_static_box(size, Color(0.5, 0.52, 0.5), Vector3(0.0, size.y * 0.5, 0.0)))
	for z in [-1.0, 1.0]:
		var fan := _static_cylinder(0.7, 0.12, Color(0.15, 0.15, 0.15))
		fan.position = Vector3(0.0, size.y + 0.06, z)
		node.add_child(fan)
	var rise: float = prop["ceiling"] - size.y
	for x in [-0.5, 0.5]:
		var pipe := _static_cylinder(0.12, rise, Color(0.85, 0.85, 0.82))
		pipe.position = Vector3(x, size.y + rise * 0.5, -size.z * 0.5 + 0.3)
		node.add_child(pipe)
	var pump_z := size.z * 0.5 + 0.8
	node.add_child(_static_box(Vector3(0.8, 0.2, 1.2), Color(0.3, 0.3, 0.3), Vector3(0.0, 0.1, pump_z)))
	var motor := _static_cylinder(0.25, 0.6, Color(0.2, 0.3, 0.5))
	motor.position = Vector3(0.0, 0.5, pump_z + 0.25)
	motor.rotation.x = PI / 2.0
	node.add_child(motor)
	var casing := _static_cylinder(0.3, 0.3, Color(0.2, 0.3, 0.5))
	casing.position = Vector3(0.0, 0.5, pump_z - 0.3)
	casing.rotation.x = PI / 2.0
	node.add_child(casing)
	var feed := _box(Vector3(0.14, 0.14, 0.7), Color(0.85, 0.85, 0.82))
	feed.position = Vector3(0.0, 0.5, size.z * 0.5 + 0.1)
	node.add_child(feed)


## The layout's instanced items: one mesh per group, without collision (the solids around them
## carry it).
static func _add_instanced(area: Area, layout: AreaLayout) -> void:
	for group in layout.instanced:
		var positions: Array = group["positions"]
		if positions.is_empty():
			continue
		var box := BoxMesh.new()
		box.size = group["size"]
		var material := StandardMaterial3D.new()
		material.albedo_color = group["colour"]
		box.material = material
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = box
		multimesh.instance_count = positions.size()
		var basis := Basis(Vector3.UP, group["yaw"])
		for i in positions.size():
			multimesh.set_instance_transform(i, Transform3D(basis, positions[i]))
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = multimesh
		area.add_child(instance)


## Indicator lamps, instanced by colour and state. Lit ones are on the area's circuit; blinking
## ones share a few materials per colour, which the area flickers at random.
static func _add_indicators(area: Area, layout: AreaLayout) -> void:
	var groups := {}
	var phase := RandomNumberGenerator.new()
	phase.seed = layout.seed_value
	for lamp in layout.indicators:
		var key := [lamp["colour"], lamp["lit"], phase.randi_range(0, 3) if lamp["blink"] and lamp["lit"] else -1]
		groups.get_or_add(key, []).append(lamp)
	for key: Array in groups:
		var colour: Color = key[0]
		var material := StandardMaterial3D.new()
		material.albedo_color = colour if key[1] else colour.darkened(0.8)
		if key[1]:
			material.emission_enabled = true
			material.emission = colour
			material.emission_energy_multiplier = 3.0
			material.set_meta("energy", 3.0)
			area.lamp_materials.append(material)
			if key[2] >= 0:
				area.blinking.append(material)
		var box := BoxMesh.new()
		box.size = Vector3(0.03, 0.03, 0.012)
		box.material = material
		var instance := _instanced(box, groups[key], Transform3D())
		instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		area.add_child(instance)


static var _drone: AudioStreamWAV = null
static var _hiss: AudioStreamWAV = null
static var _fan: AudioStreamWAV = null
static var _hum: AudioStreamWAV = null
static var _clunk: AudioStreamWAV = null
static var _klaxon: AudioStreamWAV = null
static var _sounder: AudioStreamWAV = null
static var _breath: AudioStreamWAV = null


## A lockdown's klaxon: a harsh horn alternating between two pitches each half second.
static func klaxon_stream() -> AudioStreamWAV:
	if _klaxon == null:
		_klaxon = _synthesise(func(t: float) -> float:
			var phase := TAU * (420.0 if fmod(t, 1.0) < 0.5 else 560.0) * t
			return 0.45 * (sin(phase) + 0.35 * sin(3.0 * phase) + 0.2 * sin(5.0 * phase)))
	return _klaxon


## A gas alarm's sounder: a shrill tone pulsing, three tenths of a second on, two off.
static func sounder_stream() -> AudioStreamWAV:
	if _sounder == null:
		_sounder = _synthesise(func(t: float) -> float:
			var phase := TAU * 950.0 * t
			return (0.5 * (sin(phase) + 0.3 * sin(3.0 * phase))) if fmod(t, 0.5) < 0.3 else 0.0)
	return _sounder


## Laboured breathing: a rasp of filtered noise drawn in and let out, about once every 1.5 seconds.
static func breath_stream() -> AudioStreamWAV:
	if _breath == null:
		var noise := RandomNumberGenerator.new()
		noise.seed = 6
		var low := [0.0, 0.0]
		var sample := func(t: float) -> float:
			var cycle := fmod(t, 1.5) / 1.5
			# In (sharper, higher) for the first part of the cycle, out (softer) for the rest.
			var inhale := cycle < 0.45
			var envelope := sin(PI * (cycle / 0.45 if inhale else (cycle - 0.45) / 0.55))
			var white := noise.randf_range(-1.0, 1.0)
			low[0] = lerpf(low[0], white, 0.35 if inhale else 0.15)
			low[1] = lerpf(low[1], low[0], 0.5)
			return envelope * (0.9 if inhale else 0.6) * (low[0] - 0.5 * low[1]) * 2.0
		_breath = _synthesise(sample, 3.0)
	return _breath


## The hum of electrical equipment: 100 Hz, with 50 Hz and 150 Hz beneath it.
static func _hum_stream() -> AudioStreamWAV:
	if _hum == null:
		var noise := RandomNumberGenerator.new()
		noise.seed = 4
		_hum = _synthesise(func(t: float) -> float:
			return 0.5 * sin(TAU * 100.0 * t) + 0.25 * sin(TAU * 50.0 * t) + 0.15 * sin(TAU * 150.0 * t) + 0.05 * noise.randf_range(-1.0, 1.0))
	return _hum


## The drone of fans: a broad roar of moving air with a faint blade-passing tone.
static func _fan_stream() -> AudioStreamWAV:
	if _fan == null:
		var noise := RandomNumberGenerator.new()
		noise.seed = 3
		var roar := [0.0]
		_fan = _synthesise(func(t: float) -> float:
			roar[0] = lerpf(roar[0], noise.randf_range(-1.0, 1.0), 0.12)
			return 0.9 * roar[0] + 0.08 * sin(TAU * 120.0 * t) + 0.05 * sin(TAU * 240.0 * t))
	return _fan


## The drone of a running generating set, synthesised once: the 25 Hz shaft, 50 Hz and its
## harmonics from the alternator, and a low rumble. Whole-number frequencies over a two-second
## loop, so the loop joins without a click.
## ponytail: one fixed sound; make it rise with load once the plant carries load.
static func _drone_stream() -> AudioStreamWAV:
	if _drone == null:
		var noise := RandomNumberGenerator.new()
		noise.seed = 1
		var rumble := [0.0]
		_drone = _synthesise(func(t: float) -> float:
			rumble[0] = lerpf(rumble[0], noise.randf_range(-1.0, 1.0), 0.05)
			return 0.6 * (0.3 * sin(TAU * 25.0 * t) + 0.3 * sin(TAU * 50.0 * t) + 0.18 * sin(TAU * 100.0 * t)
				+ 0.08 * sin(TAU * 150.0 * t) + 0.04 * sin(TAU * 300.0 * t) + 0.5 * rumble[0]))
	return _drone


## The faint hiss of gas plant: white noise with the lowest part taken out.
static func _hiss_stream() -> AudioStreamWAV:
	if _hiss == null:
		var noise := RandomNumberGenerator.new()
		noise.seed = 2
		var low := [0.0]
		_hiss = _synthesise(func(_t: float) -> float:
			var white := noise.randf_range(-1.0, 1.0)
			low[0] = lerpf(low[0], white, 0.1)
			return 0.5 * (white - low[0]))
	return _hiss


## A two-second looping sound, one sample of the function (time in seconds -> -1 to 1) at a time.
static func _synthesise(sample: Callable, seconds := 2.0, loop := true) -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * seconds)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in samples:
		data.encode_s16(i * 2, int(clampf(sample.call(float(i) / rate), -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
	stream.loop_begin = 0
	stream.loop_end = samples
	return stream


## A cylinder with collision, its axis vertical.
static func _static_cylinder(radius: float, height: float, colour: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	body.add_child(instance)
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	shape.shape = cylinder
	body.add_child(shape)
	return body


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
	var numbered := layout.signs.filter(func(entry: Dictionary) -> bool: return entry.has("number"))
	if not numbered.is_empty():
		area.add_child(_number_labels(numbered))
	for entry in layout.signs:
		if entry.has("number"):
			continue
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


## Four-digit number labels, all of one size and colour (the storage terminals' desk labels), as
## one instanced mesh: the number of each is drawn by the shader from the font ROM.
static func _number_labels(entries: Array) -> MultiMeshInstance3D:
	var first: Dictionary = entries[0]
	var quad := QuadMesh.new()
	quad.size = Vector2(4 * Sign.GLYPH.x, Sign.GLYPH.y) * first["glyph_height"] / Sign.GLYPH.y
	var material := ShaderMaterial.new()
	material.shader = NUMBER_LABEL_SHADER
	material.set_shader_parameter("font_rom", load(Sign.FONT_ROM))
	material.set_shader_parameter("ink", first["ink"])
	material.set_shader_parameter("background", first["background"])
	quad.material = material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = entries.size()
	for i in entries.size():
		multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, entries[i]["yaw"]), entries[i]["position"]))
		multimesh.set_instance_custom_data(i, Color(entries[i]["number"], 0.0, 0.0, 0.0))
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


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
	light.shadow_bias = 0.04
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
	light.shadow_bias = 0.04
	light.distance_fade_enabled = true
	light.distance_fade_begin = 22.0
	light.distance_fade_length = 6.0
	mount.add_child(light)
	area.lights.append(light)


## The clunk of a breaker handle: a short, falling burst of low noise, played once.
static func _clunk_stream() -> AudioStreamWAV:
	if _clunk == null:
		var noise := RandomNumberGenerator.new()
		noise.seed = 5
		var thud := [0.0]
		_clunk = _synthesise(func(t: float) -> float:
			thud[0] = lerpf(thud[0], noise.randf_range(-1.0, 1.0), 0.15)
			return exp(-t * 40.0) * (2.5 * thud[0] + 0.5 * sin(TAU * 90.0 * t)), 0.15, false)
	return _clunk
