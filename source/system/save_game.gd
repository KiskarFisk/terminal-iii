class_name SaveGame
extends RefCounted
## The one continued session (design specification section 2.2.4, rule 5): saved when the game is
## closed and every few minutes while it runs, resumed at start-up. Only what has changed since the
## building was generated from its seed is kept: the seed regenerates the rest, the archive's files
## included, so a session of any length makes a small file. Time does not pass while the game is
## closed; transfers resume where they stood.

const PATH := "user://session.save"
const VERSION := 1
## Seconds between saves while the game runs.
const INTERVAL := 120.0


static func exists() -> bool:
	return FileAccess.file_exists(PATH)


static func read() -> Dictionary:
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return {}
	var data: Variant = file.get_var()
	return data if data is Dictionary and data.get("version") == VERSION else {}


static func write(data: Dictionary) -> void:
	data["version"] = VERSION
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file != null:
		file.store_var(data)
