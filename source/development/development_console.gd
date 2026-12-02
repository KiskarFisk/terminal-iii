class_name DevelopmentConsole
extends CanvasLayer
## Development console, opened and closed with the key left of 1 (` on a US layout).
## Not part of the game world; for testing only. While it is open the player ignores
## the keyboard and mouse. Escape also closes it.

const HISTORY_LIMIT := 50

var player: Player
var building_seed: int
var environment: Environment
var power: PowerSystem
var storyteller: Storyteller
## NAME -> {"handler": Callable, "syntax": String, "summary": String}
var commands: Dictionary = {}

var _panel := PanelContainer.new()
var _log := RichTextLabel.new()
var _input_line := LineEdit.new()
var _history: Array[String] = []
var _history_index := -1


func _ready() -> void:
	layer = 100
	_register("HELP", _command_help, "HELP", "LIST COMMANDS")
	_register("NOCLIP", _command_noclip, "NOCLIP [ON|OFF]", "TOGGLE NO-CLIP MOVEMENT: NO COLLISION OR GRAVITY; SPACE RISES, CTRL DESCENDS")
	_register("SEED", _command_seed, "SEED [N|RANDOM]", "DISPLAY THE BUILDING SEED, OR GENERATE THE BUILDING AGAIN FROM SEED N OR A RANDOM SEED")
	_register("FOG", _command_fog, "FOG [ON|OFF]", "TOGGLE THE FOG THROUGHOUT THE BUILDING")
	_register("UNIT", _command_unit, "UNIT N RELEASE|ONLINE", "RELEASE GENERATING UNIT N FOR SERVICE, OR BRING IT ON LINE AT ONCE")
	_register("FREEPOWER", _command_free_power, "FREEPOWER [ON|OFF]", "TOGGLE FREE POWER: ANY BREAKER CLOSES AND LIGHTS ITS AREA, WHATEVER THE SUPPLY OR FEED")
	_register("HAZARD", _command_hazard, "HAZARD [ON|OFF|KIND]",
		"REPORT THE STORYTELLER, TURN IT ON OR OFF, OR START A HAZARD NOW (BREAKER, UNIT_TRIP, LOCKDOWN, SECTOR_LOCKDOWN, GAS, CLIMATE)")

	_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_panel.custom_minimum_size = Vector2(0, 360)
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.0, 0.0, 0.0, 0.85)
	background.content_margin_left = 12
	background.content_margin_right = 12
	background.content_margin_top = 8
	background.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", background)
	var column := VBoxContainer.new()
	_panel.add_child(column)
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.scroll_following = true
	_log.focus_mode = Control.FOCUS_NONE
	column.add_child(_log)
	_input_line.placeholder_text = "TYPE HELP FOR A LIST OF COMMANDS"
	_input_line.text_submitted.connect(_submit)
	column.add_child(_input_line)
	add_child(_panel)
	_panel.visible = false
	_say("DEVELOPMENT CONSOLE")


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_QUOTELEFT:
		_set_open(not _panel.visible)
		get_viewport().set_input_as_handled()
	elif _panel.visible and event.physical_keycode == KEY_ESCAPE:
		_set_open(false)
		get_viewport().set_input_as_handled()
	elif _panel.visible and event.physical_keycode in [KEY_UP, KEY_DOWN]:
		_recall(1 if event.physical_keycode == KEY_UP else -1)
		get_viewport().set_input_as_handled()


func _set_open(open: bool) -> void:
	_panel.visible = open
	player.input_blocked = open
	if open:
		_input_line.clear()
		_input_line.grab_focus()
	else:
		_input_line.release_focus()


func _register(command_name: String, handler: Callable, syntax: String, summary: String) -> void:
	commands[command_name] = {"handler": handler, "syntax": syntax, "summary": summary}


func _say(text: String) -> void:
	_log.add_text(text + "\n")


func _submit(text: String) -> void:
	_input_line.clear()
	text = text.strip_edges()
	if text.is_empty():
		return
	_history.append(text)
	if _history.size() > HISTORY_LIMIT:
		_history.pop_front()
	_history_index = -1
	_say("> " + text)
	execute(text)


## Run one command line and print its result.
func execute(text: String) -> void:
	var words := text.split(" ", false)
	var command_name := words[0].to_upper()
	if not commands.has(command_name):
		_say("BAD COMMAND: %s. TYPE HELP FOR A LIST OF COMMANDS." % command_name)
		return
	_say(commands[command_name]["handler"].call(words.slice(1)))


func _recall(direction: int) -> void:
	if _history.is_empty():
		return
	_history_index = clampi(_history_index + direction, -1, _history.size() - 1)
	_input_line.text = "" if _history_index < 0 else _history[_history.size() - 1 - _history_index]
	_input_line.caret_column = _input_line.text.length()


func _command_help(_arguments: PackedStringArray) -> String:
	var lines: Array[String] = []
	for command_name: String in commands:
		lines.append("%s  %s" % [commands[command_name]["syntax"].rpad(18), commands[command_name]["summary"]])
	return "\n".join(lines)


func _command_noclip(arguments: PackedStringArray) -> String:
	if arguments.is_empty():
		player.noclip = not player.noclip
	elif arguments[0].to_upper() in ["ON", "OFF"]:
		player.noclip = arguments[0].to_upper() == "ON"
	else:
		return "SYNTAX: " + commands["NOCLIP"]["syntax"]
	return "NOCLIP " + ("ON" if player.noclip else "OFF")


## Reloads the scene, so the building is generated afresh from the new seed and play starts
## again in the control room.
func _command_seed(arguments: PackedStringArray) -> String:
	if arguments.is_empty():
		return "BUILDING SEED: %d" % building_seed
	var value := arguments[0].to_upper()
	if value != "RANDOM" and not value.is_valid_int():
		return "SYNTAX: " + commands["SEED"]["syntax"]
	Engine.set_meta("building_seed", randi() if value == "RANDOM" else value.to_int())
	player.input_blocked = false
	get_tree().reload_current_scene.call_deferred()
	return "GENERATING BUILDING FROM SEED %d" % Engine.get_meta("building_seed")


func _command_fog(arguments: PackedStringArray) -> String:
	if arguments.is_empty():
		environment.volumetric_fog_enabled = not environment.volumetric_fog_enabled
	elif arguments[0].to_upper() in ["ON", "OFF"]:
		environment.volumetric_fog_enabled = arguments[0].to_upper() == "ON"
	else:
		return "SYNTAX: " + commands["FOG"]["syntax"]
	return "FOG " + ("ON" if environment.volumetric_fog_enabled else "OFF")


func _command_unit(arguments: PackedStringArray) -> String:
	if arguments.size() != 2 or not arguments[0].is_valid_int() or arguments[1].to_upper() not in ["RELEASE", "ONLINE"]:
		return "SYNTAX: " + commands["UNIT"]["syntax"]
	var number := arguments[0].to_int()
	if power.unit(number).is_empty():
		return "NO SUCH UNIT: %d" % number
	if arguments[1].to_upper() == "RELEASE":
		power.release(number)
	else:
		power.bring_on_line(number)
	return "UNIT %d %s" % [number, power.unit_state(power.unit(number))]


func _command_free_power(arguments: PackedStringArray) -> String:
	if arguments.is_empty():
		power.unlimited = not power.unlimited
	elif arguments[0].to_upper() in ["ON", "OFF"]:
		power.unlimited = arguments[0].to_upper() == "ON"
	else:
		return "SYNTAX: " + commands["FREEPOWER"]["syntax"]
	return "FREEPOWER " + ("ON" if power.unlimited else "OFF")


## With no argument, the storyteller's state; ON or OFF; or a kind, started now near the player
## (the fairness test still applies, the stage of the game and the cooldown do not).
func _command_hazard(arguments: PackedStringArray) -> String:
	if arguments.is_empty():
		var lines := ["TENSION %d  COOLDOWN %d S  %s" % [storyteller.tension, maxf(storyteller.cooldown, 0.0), "ON" if storyteller.enabled else "OFF"]]
		for hazard in storyteller.hazards:
			lines.append("%s %s %s %d S" % [hazard["kind"].to_upper(), hazard["target"], hazard["phase"], hazard["remaining"]])
		return "\n".join(lines)
	var word := arguments[0].to_upper()
	if word in ["ON", "OFF"]:
		storyteller.enabled = word == "ON"
		return "STORYTELLER " + word
	var kind := word.to_lower()
	if not Storyteller.KINDS.has(kind):
		return "SYNTAX: " + commands["HAZARD"]["syntax"]
	var here := storyteller.plan.area_at(player.global_position)
	if here < 0:
		return "NOT IN AN AREA"
	var reach := storyteller._reach(here, storyteller._sealed({}))
	var choices := storyteller.candidates(here, reach, true).filter(func(c: Dictionary) -> bool: return c["kind"] == kind)
	choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["weight"] > b["weight"])
	for choice: Dictionary in choices:
		var hazard := {"kind": kind, "target": choice["target"], "unit": choice["unit"]}
		if storyteller.begin(hazard):
			return "%s STARTED: %s" % [word, hazard["target"]]
	return "NO FAIR %s HERE" % word
