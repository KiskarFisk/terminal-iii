class_name AreaBuilder
extends RefCounted
## Builds the scene for one area from its AreaLayout: one mesh with floor,
## ceiling and wall surfaces, trimesh collision, light fixtures, exits, the
## breaker box and a placeholder for the base terminal.

const SURFACE_SHADER := preload("res://source/rendering/building_surface.gdshader")
const FIXTURE_COLOUR := Color(0.92, 0.96, 1.0)


static func build(layout: AreaLayout) -> Node3D:
	var area := Node3D.new()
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
		_add_exit(area, layout, exit)
	_add_breaker_box(area, layout, layout.exits[0])
	_add_terminal_placeholder(area, layout)
	return area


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
	for z in layout.size.y:
		for x in layout.size.x:
			var cell := Vector2i(x, z)
			if not layout.is_open(cell):
				continue
			var a := Vector3(x * s, 0.0, z * s)
			var b := Vector3((x + 1) * s, 0.0, z * s)
			var c := Vector3((x + 1) * s, 0.0, (z + 1) * s)
			var d := Vector3(x * s, 0.0, (z + 1) * s)
			_add_quad(floor_tool, a, b, c, d, Vector3.UP)
			_add_quad(ceiling_tool, a + up, d + up, c + up, b + up, Vector3.DOWN)

			var centre := Vector3((x + 0.5) * s, 0.0, (z + 0.5) * s)
			for direction in AreaLayout.DIRECTIONS:
				if layout.is_open(cell + direction):
					continue
				var outward := Vector3(direction.x, 0.0, direction.y)
				var right := outward.cross(Vector3.UP)
				var edge := centre + outward * s * 0.5
				var left_point := edge - right * s * 0.5
				var right_point := edge + right * s * 0.5
				_add_quad(wall_tool, left_point + up, right_point + up, right_point, left_point, -outward)

	var mesh := ArrayMesh.new()
	floor_tool.set_material(_surface_material(1, Color(0.42, 0.41, 0.38), 0.5, 0.6))
	floor_tool.commit(mesh)
	ceiling_tool.set_material(_surface_material(2, Color(0.82, 0.82, 0.79), 0.6, 0.9))
	ceiling_tool.commit(mesh)
	wall_tool.set_material(_surface_material(0, Color(0.74, 0.73, 0.68), 0.6, 0.85))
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
	box.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = box
	return instance


## One fluorescent strip at every node centre (corridor junctions and rooms).
static func _add_fixtures(area: Node3D, layout: AreaLayout) -> void:
	var h := layout.ceiling_height
	for z in layout.node_count.y:
		for x in layout.node_count.x:
			var centre := layout.node_centre(Vector2i(x, z))
			var strip := _box(Vector3(1.2, 0.05, 0.15), FIXTURE_COLOUR, 3.4)
			strip.position = centre + Vector3(0.0, h - 0.025, 0.0)
			strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			area.add_child(strip)

			var light := OmniLight3D.new()
			light.position = centre + Vector3(0.0, h - 0.15, 0.0)
			light.light_color = FIXTURE_COLOUR
			light.light_energy = 1.0
			light.omni_range = 6.5
			light.shadow_enabled = true
			# ponytail: distance fade culls far lights; switch to per-area light pooling if the frame budget suffers.
			light.distance_fade_enabled = true
			light.distance_fade_begin = 22.0
			light.distance_fade_length = 6.0
			area.add_child(light)


## Position on the inside face of the border wall at an exit, and the
## outward direction of that wall.
static func _exit_wall_point(layout: AreaLayout, exit: Dictionary) -> Array:
	var side: Vector2i = exit["side"]
	var outward := Vector3(side.x, 0.0, side.y)
	return [layout.node_centre(exit["node"]) + outward * layout.cell_size, outward]


static func _face_wall(node: Node3D, outward: Vector3) -> void:
	# Boxes are built with their thin axis along Z; turn it to face along the outward direction.
	node.rotation.y = atan2(outward.x, outward.z)


static func _add_exit(area: Node3D, layout: AreaLayout, exit: Dictionary) -> void:
	var placement := _exit_wall_point(layout, exit)
	var point: Vector3 = placement[0]
	var outward: Vector3 = placement[1]
	var door := _box(Vector3(1.1, 2.1, 0.06), Color(0.28, 0.3, 0.32))
	door.position = point - outward * 0.03 + Vector3(0.0, 1.05, 0.0)
	_face_wall(door, outward)
	area.add_child(door)

	var locked: bool = exit["kind"] == AreaLayout.ExitKind.LOCKED_DOOR
	var indicator := _box(Vector3(0.12, 0.06, 0.03), Color(0.9, 0.1, 0.05) if locked else Color(0.1, 0.9, 0.2), 3.0)
	indicator.position = point - outward * 0.015 + Vector3(0.0, 2.25, 0.0)
	_face_wall(indicator, outward)
	area.add_child(indicator)


static func _add_breaker_box(area: Node3D, layout: AreaLayout, beside_exit: Dictionary) -> void:
	var placement := _exit_wall_point(layout, beside_exit)
	var point: Vector3 = placement[0]
	var outward: Vector3 = placement[1]
	var right := outward.cross(Vector3.UP)
	var cabinet := _box(Vector3(0.35, 0.5, 0.12), Color(0.45, 0.46, 0.44))
	cabinet.position = point + right * 0.85 - outward * 0.06 + Vector3(0.0, 1.4, 0.0)
	_face_wall(cabinet, outward)
	area.add_child(cabinet)

	var lamp := _box(Vector3(0.03, 0.03, 0.02), Color(0.1, 0.9, 0.2), 3.0)
	lamp.position = cabinet.position - outward * 0.07 + Vector3(0.1, 0.18, 0.0).rotated(Vector3.UP, cabinet.rotation.y)
	_face_wall(lamp, outward)
	area.add_child(lamp)


## Box placeholder for the base terminal: a desk and a monitor whose screen
## gives off a dim green light. Replaced by the real terminal later.
static func _add_terminal_placeholder(area: Node3D, layout: AreaLayout) -> void:
	var base := layout.node_centre(layout.central_node())
	var terminal := Node3D.new()
	terminal.name = "BaseTerminal"
	terminal.position = base
	area.add_child(terminal)

	var desk := _box(Vector3(1.2, 0.75, 0.7), Color(0.35, 0.34, 0.31))
	desk.position = Vector3(0.0, 0.375, 0.0)
	terminal.add_child(desk)
	var monitor := _box(Vector3(0.45, 0.4, 0.42), Color(0.6, 0.58, 0.52))
	monitor.position = Vector3(0.0, 0.95, -0.05)
	terminal.add_child(monitor)
	var screen := _box(Vector3(0.36, 0.28, 0.01), Color(0.1, 0.8, 0.3), 1.5)
	screen.position = Vector3(0.0, 0.96, 0.165)
	terminal.add_child(screen)
	var glow := OmniLight3D.new()
	glow.position = Vector3(0.0, 0.96, 0.4)
	glow.light_color = Color(0.2, 1.0, 0.35)
	glow.light_energy = 0.3
	glow.omni_range = 2.0
	terminal.add_child(glow)

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(1.2, 1.15, 0.7)
	shape.shape = box_shape
	shape.position = Vector3(0.0, 0.575, 0.0)
	body.add_child(shape)
	terminal.add_child(body)
