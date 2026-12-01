extends SceneTree
## Verifies the saved session round trip without touching the real save: change a building (power,
## files, a transfer half done, a released lock, a pack carried, time and orders), save it, encode
## and decode it as the save file would, rebuild from the seed, resume, and compare.
## Run: godot --headless --path . -s res://tests/save_test.gd

var failures := 0


func _init() -> void:
	await process_frame
	var plan := BuildingPlan.generate(3)
	var power := PowerSystem.new(plan)
	var archive := Archive.new(plan, power)
	var inventory := Inventory.new()
	archive.inventory = inventory
	# The first three storage terminals (numbering can skip a place a doorway takes).
	var storage := archive.terminals.keys().filter(func(id: String) -> bool: return archive.terminals[id]["storage"])
	storage.sort()
	var s1: String = storage[0]
	var s2: String = storage[1]
	var s3: String = storage[2]

	power.unlimited = true
	for id: int in power.closed:
		power.closed[id] = true
	power.release(power.units.filter(func(u: Dictionary) -> bool: return u["state"] == "STOPPED")[0]["number"])
	var file := archive.names(s1)[0]
	archive.start_transfer(file, s1, "BASE", false)
	archive._process(1.0)
	archive.delete(s2, archive.names(s2)[0])
	archive._process(Archive.ORDER_INTERVAL + 5.0)
	var second := archive.names(s3)[0]
	_verify(archive.start_transfer(second, s3, "BASE", false) == "", "second transfer starts")
	archive._process(1.0)
	_verify(not archive.transfers.is_empty(), "a transfer is half done when saved")
	var serial: int = archive.locks.keys().filter(func(s: int) -> bool: return not archive.locks[s]["released"])[0]
	archive.locks[serial]["released"] = true
	archive.pick_up(archive.packs.keys()[0])

	var saved := {"power": power.to_save(), "archive": archive.to_save()}
	saved = bytes_to_var(var_to_bytes(saved))

	var plan_again := BuildingPlan.generate(3)
	var power_again := PowerSystem.new(plan_again)
	var archive_again := Archive.new(plan_again, power_again)
	var inventory_again := Inventory.new()
	archive_again.inventory = inventory_again
	power_again.from_save(saved["power"])
	archive_again.from_save(saved["archive"])

	_verify(power_again.closed == power.closed and power_again.unlimited, "breakers and free power")
	_verify(power_again.units == power.units, "generating units, released and running up")
	for identifier in [s1, s2, s3, "BASE"]:
		_verify(archive_again.names(identifier) == archive.names(identifier), "files on %s" % identifier)
	_verify(archive_again.transfers == archive.transfers, "transfers in progress (%d)" % archive.transfers.size())
	_verify(archive_again.play_time == archive.play_time and archive_again.orders == archive.orders, "time and orders (%d)" % archive.orders.size())
	_verify(archive_again.locks[serial]["released"], "released lock")
	_verify(inventory_again.items == inventory.items, "pack carried")
	archive_again._process(Archive.ORDER_INTERVAL)
	_verify(archive_again.names("BASE").has(second), "the resumed transfer completes")
	_verify(var_to_bytes(saved).size() < 200000, "the session is small (%d bytes)" % var_to_bytes(saved).size())

	for node in [archive, archive_again, power, power_again, inventory, inventory_again]:
		node.free()
	print("SAVE TEST: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	quit(failures)


func _verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		print("FAILED: " + description)
