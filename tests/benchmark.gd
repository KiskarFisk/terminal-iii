extends Node
## Measures frame times at a fixed set of places, and how long the streaming takes to build
## what the player walks into. Vsync off; the numbers are for comparing builds on one machine.
## Run: godot --path . res://tests/benchmark.tscn -- --seed=7 [--no-shadows --no-sdfgi ...]

const WARM_FRAMES := 60
const MEASURE_FRAMES := 300
const KINDS := ["storage_set", "plant_room", "media_vault", "climate_plant", "stair_core"]


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var started := Time.get_ticks_usec()
	var main: Node3D = load("res://source/main.tscn").instantiate()
	add_child(main)
	print("BENCH start-up: %.0f ms" % ((Time.get_ticks_usec() - started) / 1000.0))
	await _measure("control room")
	for kind: String in KINDS:
		var area: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == kind)[0]
		var layout := AreaLayout.for_area(main.plan, area, area["level"])
		var exit: Dictionary = layout.exits[0]
		var inward := -Vector3(exit["side"].x, 0.0, exit["side"].y)
		main.player.global_position = main.building.area_origin(area, area["level"]) + exit["position"] + inward * 1.2
		main.player.rotation.y = atan2(-inward.x, -inward.z)
		main.player.camera.rotation.x = -0.05
		var before := Time.get_ticks_usec()
		main.building.update_now()
		print("BENCH stream into %s: %.0f ms" % [kind, (Time.get_ticks_usec() - before) / 1000.0])
		await _measure(kind)
	await _walk(main)
	var before_updates := Time.get_ticks_usec()
	for i in 100:
		main.building.update_now()
	print("BENCH update_now with nothing to build: %.3f ms" % ((Time.get_ticks_usec() - before_updates) / 100000.0))
	get_tree().quit()


## Glides the player from the control room to each area of KINDS in turn, letting the building
## stream as it would on foot, and reports the worst frames.
func _walk(main: Node3D) -> void:
	var stops: Array[Vector3] = [main.building.area_origin(main.plan.areas[0], 0) + Vector3(5.0, 0.0, 5.0)]
	for kind: String in KINDS:
		var area: Dictionary = main.plan.areas.filter(func(a: Dictionary) -> bool: return a["kind"] == kind)[0]
		var layout := AreaLayout.for_area(main.plan, area, area["level"])
		stops.append(main.building.area_origin(area, area["level"]) + layout.exits[0]["position"])
	main.player.global_position = stops[0]
	main.building.update_now()
	for i in 30:
		await get_tree().process_frame
	var times: Array[float] = []
	for s in range(1, stops.size()):
		var from := stops[s - 1]
		var to := stops[s]
		var frames := int(from.distance_to(to) / 0.1)
		var last := Time.get_ticks_usec()
		for f in frames:
			main.player.global_position = from.lerp(to, float(f + 1) / frames) + Vector3.UP * 0.1
			main.player.velocity = Vector3.ZERO
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
	times.sort()
	var slow := times.filter(func(t: float) -> bool: return t > 33.3).size()
	print("BENCH walk %d frames: median %.2f ms  p99 %.2f ms  worst %.1f ms  over 33 ms: %d" % [times.size(), times[times.size() / 2], times[int(times.size() * 0.99)], times[-1], slow])


## Experiments: --no-shadows, --no-sdfgi, --no-fog, --no-ssao, --no-glow, --no-screens, --no-msaa.
func _experiment() -> void:
	var args := OS.get_cmdline_user_args()
	var main := get_child(0)
	var env: Environment = main.environment
	if args.has("--no-sdfgi"):
		env.sdfgi_enabled = false
	if args.has("--no-fog"):
		env.volumetric_fog_enabled = false
	if args.has("--no-ssao"):
		env.ssao_enabled = false
	if args.has("--no-glow"):
		env.glow_enabled = false
	if args.has("--no-clock"):
		for clock in main.find_children("*", "WallClock", true, false):
			clock.set_process(false)
	if args.has("--no-msaa"):
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	for light: Light3D in main.find_children("*", "Light3D", true, false):
		if args.has("--no-shadows"):
			light.shadow_enabled = false
	if args.has("--no-screens"):
		for viewport: SubViewport in main.find_children("*", "SubViewport", true, false):
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		for terminal in main.find_children("*", "Terminal", true, false):
			terminal.set_process(false)


## Mean and 95th percentile frame time standing still, and the median draw calls per frame.
func _measure(label: String) -> void:
	_experiment()
	for i in WARM_FRAMES:
		await get_tree().process_frame
	var times: Array[float] = []
	var draws: Array[int] = []
	var last := Time.get_ticks_usec()
	for i in MEASURE_FRAMES:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		draws.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		last = now
	times.sort()
	draws.sort()
	var total := 0.0
	for t in times:
		total += t
	print("BENCH %-14s mean %6.2f ms  p95 %6.2f ms  draws %5d" % [label, total / times.size(), times[int(times.size() * 0.95)], draws[draws.size() / 2]])
