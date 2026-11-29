extends SceneTree
## Verifies the yellow floor strip and the rule it relies on: every area can be reached from every
## other without a service tunnel; the strip reaches every battery room from the plant room, never
## enters a tunnel, and in each area it crosses its segments join up into one connected line.
## Run: godot --headless --path . -s res://tests/floor_strips_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	for seed_value in range(30):
		var plan := BuildingPlan.generate(seed_value)
		var label := "seed %d" % seed_value
		_verify_no_tunnel_needed(plan, label)
		var strips := FloorStrips.compute(plan)
		for room in plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == "battery_room" or a["kind"] == "plant_room"):
			_verify(not strips.get("%d:%d" % [room["id"], room["level"]], []).is_empty(), label + ": strip in %s" % room["designation"])
		for key: String in strips:
			var area: Dictionary = plan.areas[int(key.get_slice(":", 0))]
			_verify(not plan.is_tunnel(area), label + ": no strip in tunnel %s" % area["designation"])
			_verify(_joined(strips[key]), label + ": strip in %s joins up" % key)
	print("FLOOR STRIPS TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify_no_tunnel_needed(plan: BuildingPlan, label: String) -> void:
	var links := {}
	for doorway in plan.doorways:
		if plan.is_tunnel(plan.areas[doorway["a"]]) or plan.is_tunnel(plan.areas[doorway["b"]]):
			continue
		links.get_or_add(doorway["a"], []).append(doorway["b"])
		links.get_or_add(doorway["b"], []).append(doorway["a"])
	var seen := {0: true}
	var queue := [0]
	while not queue.is_empty():
		for other: int in links.get(queue.pop_front(), []):
			if not seen.has(other):
				seen[other] = true
				queue.append(other)
	for area in plan.areas:
		if not plan.is_tunnel(area):
			_verify(seen.has(area["id"]), label + ": %s reached without a tunnel" % area["designation"])


## Whether the segments form one connected line, ends meeting within a few centimetres in plan
## (a tread line meets the next only in plan, at a different height).
func _joined(segments: Array) -> bool:
	if segments.is_empty():
		return true
	var points := []
	for segment: Array in segments:
		points.append(Vector2(segment[0].x, segment[0].z))
		points.append(Vector2(segment[1].x, segment[1].z))
	var reached := {0: true}
	var queue := [0]
	while not queue.is_empty():
		var i: int = queue.pop_front()
		for j in points.size():
			if reached.has(j):
				continue
			if j / 2 == i / 2 or points[i].distance_to(points[j]) < 0.05:
				reached[j] = true
				queue.append(j)
	return reached.size() == points.size()


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		if failures < 25:
			print("FAILED: " + description)
