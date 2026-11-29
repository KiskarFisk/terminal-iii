extends Node
## Operator settings, stored in user://settings.cfg independently of save files.
## Taken from TERMINAL II, reduced to the keys the terminal display and console read.

signal changed(key: String)

const SETTINGS_PATH := "user://settings.cfg"

const DEFAULTS := {
	"display_profile": "VGA",
	# Off: the screen is a flat face in the world, so the beam pass does not bend the picture.
	"curvature": false,
	"persistence": true,
	"blink": true,
	"scan_lines": true,
	"output_rate": 9600,
}

var values: Dictionary = DEFAULTS.duplicate()


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	for key: String in DEFAULTS:
		if config.has_section_key("settings", key):
			values[key] = config.get_value("settings", key)


func save_settings() -> void:
	var config := ConfigFile.new()
	for key: String in values:
		config.set_value("settings", key, values[key])
	config.save(SETTINGS_PATH)


func get_value(key: String) -> Variant:
	return values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	values[key] = value
	save_settings()
	changed.emit(key)
