extends Node3D
## Entry point: generates the building plan from the building seed, streams the building
## around the player, and sets up the environment. The game starts in the control room.
## The seed is taken from the command line (`-- --seed=N`) or chosen at random, and is
## printed at start-up.

var building_seed: int
var player: Player
var base_terminal: Terminal
var plan: BuildingPlan
var building: Building
## The control room as built (the area the game starts in).
var area: Area
var environment: Environment
var development_console: DevelopmentConsole


func _ready() -> void:
	building_seed = _seed_from_arguments()
	print("BUILDING SEED: %d" % building_seed)

	plan = BuildingPlan.generate(building_seed)
	var control: Dictionary = plan.areas[0]
	var control_layout := AreaLayout.for_area(plan, control, 0)
	add_child(_create_environment())

	player = Player.new()
	building = Building.new(plan)
	player.position = building.area_origin(control, 0) + control_layout.player_position
	player.rotation.y = control_layout.player_yaw
	add_child(player)
	building.player = player
	player.surface_at = building.surface_at
	add_child(building)
	building.update_now()
	area = building.control_area()
	base_terminal = area.get_node("BaseTerminal")

	development_console = DevelopmentConsole.new()
	development_console.player = player
	development_console.building_seed = building_seed
	development_console.environment = environment
	development_console.power = building.power
	var inventory := Inventory.new()
	add_child(inventory)
	building.archive.inventory = inventory
	add_child(development_console)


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
