extends Node3D
## Entry point: generates the building plan from the building seed, streams the building
## around the player, and sets up the environment. The game starts in the control room.
## The seed is taken from the development console's SEED command, the command line
## (`-- --seed=N`), the saved session, or chosen at random, and is printed at start-up.
##
## Run as the main scene, the game keeps one continued session (SaveGame): resumed at start-up
## unless a seed is given, saved every few minutes and when the window is closed. Run inside a test
## scene it neither loads nor saves.

var building_seed: int
var player: Player
var base_terminal: Terminal
var plan: BuildingPlan
var building: Building
## The control room as built (the area the game starts in).
var area: Area
var environment: Environment
var development_console: DevelopmentConsole
var inventory: Inventory
var notepad: Notepad
var ledger: LedgerView
var heat_shimmer: HeatShimmer
var breathing: Breathing
## Whether this run keeps the saved session: only as the main scene, never in a test.
var persistent := false


func _ready() -> void:
	persistent = get_tree().current_scene == self
	var saved := {}
	building_seed = _seed_from_arguments()
	if persistent and not _seed_given() and SaveGame.exists():
		saved = SaveGame.read()
		if not saved.is_empty():
			building_seed = saved["seed"]
	print("BUILDING SEED: %d" % building_seed)

	plan = BuildingPlan.generate(building_seed)
	var control: Dictionary = plan.areas[0]
	var control_layout := AreaLayout.for_area(plan, control, 0)
	add_child(_create_environment())

	player = Player.new()
	building = Building.new(plan)
	inventory = Inventory.new()
	add_child(inventory)
	building.archive.inventory = inventory
	if not saved.is_empty():
		building.power.from_save(saved["power"])
		building.archive.from_save(saved["archive"])
		building.climate.from_save(saved.get("climate", {}))
		building.storyteller.from_save(saved.get("storyteller", {}))
	player.position = building.area_origin(control, 0) + control_layout.player_position
	player.rotation.y = control_layout.player_yaw
	add_child(player)
	building.player = player
	player.surface_at = building.surface_at
	add_child(building)
	building.update_now()
	area = building.control_area()
	base_terminal = area.get_node("BaseTerminal")
	if not saved.is_empty():
		_resume(saved)

	development_console = DevelopmentConsole.new()
	development_console.player = player
	development_console.building_seed = building_seed
	development_console.environment = environment
	development_console.power = building.power
	development_console.storyteller = building.storyteller
	add_child(development_console)
	heat_shimmer = HeatShimmer.new()
	add_child(heat_shimmer)
	breathing = Breathing.new()
	breathing.died.connect(_on_died)
	add_child(breathing)
	ledger = LedgerView.new()
	ledger.player = player
	ledger.archive = building.archive
	building.ledger = ledger
	add_child(ledger)
	# Last, so it hears Tab (and the page keys) before the ledger, and before the player hands the
	# keyboard to a terminal.
	notepad = Notepad.new()
	notepad.player = player
	add_child(notepad)
	if not saved.is_empty():
		notepad.from_save(saved.get("notes", {}))

	if persistent:
		var timer := Timer.new()
		timer.wait_time = SaveGame.INTERVAL
		timer.autostart = true
		timer.timeout.connect(save)
		add_child(timer)


## Picks up the saved session: the lifts where they stood, the player where they stood, and the
## base terminal greeting them with the session's time and what is still running.
func _resume(saved: Dictionary) -> void:
	for i in mini(saved["lifts"].size(), building.lifts.size()):
		building.lifts[i].from_save(saved["lifts"][i])
	var archive := building.archive
	var outstanding := archive.orders.filter(func(o: Dictionary) -> bool: return not o["done"]).size()
	base_terminal.reassign("BASE TERMINAL", ["BASE TERMINAL", "SESSION RESUMED AT %s." % Archive.format_duration(archive.play_time),
		"%d TRANSFERS AND JOBS RESUMED. %d WORK ORDERS OUTSTANDING." % [archive.transfers.size(), outstanding], "",
		"SYSTEM READY. TYPE HELP FOR A LIST OF COMMANDS.", ""])
	player.position = saved["player"]["position"]
	player.rotation.y = saved["player"]["yaw"]
	player.camera.rotation.x = saved["player"]["pitch"]
	building.update_now()


## The heat where the player stands, shown as a shimmer; the gas, breathed.
func _process(delta: float) -> void:
	if heat_shimmer != null:
		heat_shimmer.show_temperature(building.climate.temperature_at(player.global_position))
	if breathing != null and not player.noclip:
		breathing.breathe(building.climate.gas_at(player.global_position), delta)


## Death (design specification section 2.4): what the player carried is left where they fell, and
## they wake in the control room. The building carries on as it was.
func _on_died() -> void:
	building.drop_carried(player.global_position)
	if notepad.is_up:
		notepad.set_up(false)
	if ledger.is_up:
		ledger.close()
	var control: Dictionary = plan.areas[0]
	var layout := AreaLayout.for_area(plan, control, 0)
	player.respawn(building.area_origin(control, 0) + layout.player_position, layout.player_yaw)
	building.update_now()


## Writes the session: the seed and what has changed since the building was generated.
func save() -> void:
	if not persistent:
		return
	SaveGame.write({"seed": building_seed,
		"player": {"position": player.position, "yaw": player.rotation.y, "pitch": player.camera.rotation.x},
		"power": building.power.to_save(), "archive": building.archive.to_save(),
		"lifts": building.lifts.map(func(lift: Lift) -> float: return lift.to_save()),
		"notes": notepad.to_save(),
		"climate": building.climate.to_save(), "storyteller": building.storyteller.to_save()})


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save()


func _seed_given() -> bool:
	return Engine.has_meta("building_seed") or Array(OS.get_cmdline_user_args()).any(func(a: String) -> bool: return a.begins_with("--seed="))


## A seed set by the development console's SEED command, which reloads the scene, comes first.
func _seed_from_arguments() -> int:
	if Engine.has_meta("building_seed"):
		return Engine.get_meta("building_seed")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			return int(argument.trim_prefix("--seed="))
	return randi()


## Ambient light is zero: a surface no fixture reaches is black.
func _create_environment() -> WorldEnvironment:
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.BLACK
	environment.ambient_light_energy = 0.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.ssao_enabled = true
	environment.glow_enabled = true
	environment.sdfgi_enabled = true
	environment.volumetric_fog_enabled = true
	environment.volumetric_fog_density = 0.012
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	return world_environment
