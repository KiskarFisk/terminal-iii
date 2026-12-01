extends SceneTree
## Verifies the notepad: raising it takes the player's input and lowering gives it back; what is
## typed stays within the page's lines and width; pages are separate; and the pages written on come
## back from the save as they were.
## Run: godot --headless --path . -s res://tests/notepad_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	var player := {"input_blocked": false}
	var pad := Notepad.new()
	pad.player = player
	root.add_child(pad)
	pad.set_up(true)
	_verify(player["input_blocked"], "the pad up holds the player still")
	pad.type("UNIT 3 RELEASE ON TERMINAL 1042")
	pad.type("\n" + "X".repeat(60))
	_verify(pad.pages[0] == "UNIT 3 RELEASE ON TERMINAL 1042\n" + "X".repeat(Notepad.COLUMNS), "a line is no wider than the page")
	pad.type("\n".repeat(40))
	_verify(pad.pages[0].split("\n").size() == Notepad.LINES, "no more lines than rules")
	pad.turn(1)
	_verify(pad.page == 1 and pad.pages[1] == "", "the next page is blank")
	pad.type("SECOND PAGE")
	pad.turn(-5)
	_verify(pad.page == 0 and pad.pages[0].begins_with("UNIT 3"), "pages stop at the first and keep their text")
	pad.set_up(false)
	_verify(not player["input_blocked"], "the pad down frees the player")

	var saved := pad.to_save()
	_verify(saved["pages"].size() == 2, "only pages written on are saved")
	var again := Notepad.new()
	root.add_child(again)
	again.from_save(saved)
	_verify(again.pages[0] == pad.pages[0] and again.pages[1] == "SECOND PAGE", "the pages come back")
	print("NOTEPAD TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
