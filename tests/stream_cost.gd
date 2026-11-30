extends Node
## Times each step of building the slowest kinds of area, and adding them to the scene.
## Run: godot --headless --path . res://tests/stream_cost.tscn

const KINDS := ["storage_set", "media_vault", "plant_room", "office_corridors", "index_room", "control_room", "fire_suppression"]


func _ready() -> void:
	var plan := BuildingPlan.generate(7)
	for kind: String in KINDS + KINDS:
		var area: Dictionary = plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == kind)[0]
		var t := Time.get_ticks_usec()
		var layout := AreaLayout.for_area(plan, area, area["level"])
		var times := {"layout": Time.get_ticks_usec() - t}
		var node := Area.new()
		var step := func(label: String, work: Callable) -> void:
			var start := Time.get_ticks_usec()
			work.call()
			times[label] = Time.get_ticks_usec() - start
		t = Time.get_ticks_usec()
		var mesh := AreaBuilder._build_mesh(layout, AreaBuilder.mesh_surfaces(layout))
		times["mesh"] = Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		mesh.create_trimesh_shape()
		times["trimesh"] = Time.get_ticks_usec() - t
		step.call("fixtures", func() -> void: AreaBuilder._add_fixtures(node, layout))
		step.call("exits", func() -> void:
			for exit in layout.exits:
				if exit.has("doorway"):
					AreaBuilder._add_lintel(node, layout, exit)
					AreaBuilder._add_doorway_lamp(node, layout, exit)
				else:
					AreaBuilder._add_exit(node, exit))
		step.call("breaker", func() -> void:
			if not layout.exits.is_empty() and layout.has_breaker:
				AreaBuilder._add_breaker_box(node, layout.exits[0]))
		step.call("props", func() -> void: AreaBuilder._add_props(node, layout))
		step.call("storage", func() -> void: AreaBuilder._add_storage_terminals(node, layout))
		step.call("cylinders", func() -> void: AreaBuilder._add_cylinders(node, layout))
		step.call("instanced", func() -> void: AreaBuilder._add_instanced(node, layout))
		step.call("indicators", func() -> void: AreaBuilder._add_indicators(node, layout))
		step.call("stairs", func() -> void: AreaBuilder._add_stairs(node, layout))
		step.call("enter tree", func() -> void: add_child(node))
		var line := "%-18s" % kind
		for label: String in times:
			if times[label] > 2000:
				line += "  %s %.0f" % [label, times[label] / 1000.0]
		print(line)
		node.free()
	get_tree().quit()
