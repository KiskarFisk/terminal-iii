extends Node3D
## Entry point: generates the first area from the building seed, sets up the
## environment and places the player. The game starts in the control room. The seed is taken from the command line
## (`-- --seed=N`) or chosen at random, and is printed at start-up.

var building_seed: int
var player: Player
var base_terminal: Terminal
var area: Area
var environment: Environment
var development_console: DevelopmentConsole


func _ready() -> void:
	building_seed = _seed_from_arguments()
	print("BUILDING SEED: %d" % building_seed)

	var layout := AreaLayout.generate_control_suite(building_seed)
	area = AreaBuilder.build(layout)
	add_child(area)
	base_terminal = area.get_node("BaseTerminal")
	add_child(_create_environment())

	player = Player.new()
	player.position = layout.player_position
	player.rotation.y = layout.player_yaw
	add_child(player)

	development_console = DevelopmentConsole.new()
	development_console.player = player
	add_child(development_console)


func _seed_from_arguments() -> int:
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
