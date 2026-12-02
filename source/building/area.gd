class_name Area
extends Node3D
## One area of the building at run time. Holds its single power circuit: the
## breaker box switches every powered thing in the area (lights, indicator
## lamps, terminals, machinery sounds) on or off together (design specification section 2.3).
## Whether the breaker may close is for the building's power system to say.

signal power_changed(powered: bool)
## The player pressed E at the breaker box.
signal breaker_operated

## Breaker handle height on the cabinet, on and off.
const HANDLE_ON_Y := 0.06
const HANDLE_OFF_Y := -0.06

var powered := true
var lights: Array[Light3D] = []
## Emissive materials that go dark without power; each carries its lit energy in meta "energy".
var lamp_materials: Array[StandardMaterial3D] = []
var terminals: Array[Terminal] = []
## Sounds of powered machinery, which fall silent without power.
var sounds: Array[AudioStreamPlayer3D] = []
## Lamp materials (also in lamp_materials) that flicker at random while the area has power, as
## the status lamps of working equipment do.
var blinking: Array[StandardMaterial3D] = []
var breaker_handle: Node3D
## The breaker box's red lamp, flashed when the breaker refuses to close, and its sound.
var overload_lamp: StandardMaterial3D
## The SUPPLY lamp, lit while the area feeding this one is live, and the box itself.
var supply_lamp: StandardMaterial3D
var breaker_box: Node3D
var breaker_sound: AudioStreamPlayer3D
## Generating set number -> {"lamps": [run, standby, trip] materials, "sound": player}.
var generators := {}
## The live screens of a storage set's terminals, in a storage set.
var storage_pool: StoragePool
## In a storage set: hall number -> the hall's section, an Area of its own (its lights, dim screens
## and breaker box) on the hall's circuit.
var sections := {}
## Doors between the area's own rooms, as laid out (layout.inner_doors), in the same order.
var inner_doors: Array[SlidingDoor] = []
## The large door of a sector gate, in a gate.
var gate_door: GateDoor
## In the index room: the volumes of the index ledgers on their shelf, and where their board hangs.
var ledger_volumes: Array[StaticBody3D] = []
var ledger_board: Node3D
## The needle of the dial thermometer on the breaker box; in a climate plant, each air handling
## unit's fan sound by its number; and whether the equipment is shut down on thermal protection.
var thermometer: Node3D
var air_units := {}
var overheated := false

var _blink_wait := 0.0


func _process(delta: float) -> void:
	if blinking.is_empty() or not powered:
		return
	_blink_wait -= delta
	if _blink_wait > 0.0:
		return
	_blink_wait = randf_range(0.1, 0.4)
	var material := blinking[randi() % blinking.size()]
	material.emission_energy_multiplier = 0.0 if material.emission_energy_multiplier > 0.0 else material.get_meta("energy")


func operate_breaker() -> void:
	breaker_operated.emit()


func set_breaker(closed: bool) -> void:
	if breaker_handle != null:
		breaker_handle.position.y = HANDLE_ON_Y if closed else HANDLE_OFF_Y


func clunk() -> void:
	if breaker_sound != null:
		breaker_sound.play()


## The breaker would not close: it clunks and the red lamp flashes three times.
func refuse() -> void:
	clunk()
	if overload_lamp == null:
		return
	var tween := create_tween().set_loops(3)
	tween.tween_property(overload_lamp, "emission_energy_multiplier", 3.0, 0.0)
	tween.tween_interval(0.2)
	tween.tween_property(overload_lamp, "emission_energy_multiplier", 0.0, 0.0)
	tween.tween_interval(0.2)


func set_powered(on: bool) -> void:
	if on == powered:
		return
	powered = on
	for light in lights:
		light.visible = on
	for material in lamp_materials:
		material.emission_energy_multiplier = material.get_meta("energy") if on else 0.0
	for terminal in terminals:
		terminal.set_powered(on and not overheated)
	# Stopped and started again rather than paused: a pause set in the frame a sound starts (an area
	# built without power) does not hold. Each starts again at its own offset, so like machines stay
	# out of step.
	for sound in sounds:
		if not on:
			sound.stop()
		elif not sound.playing:
			sound.play(sound.get_meta("offset", 0.0))
	power_changed.emit(on)


## Shows a generating set's state on its lamps and in its drone: red while stopped, amber while starting,
## green on line; it drones from running up onward.
func show_unit(number: int, state: String, stage: int) -> void:
	if not generators.has(number):
		return
	var parts: Dictionary = generators[number]
	var lit := [state == "ON LINE", state == "STARTING", state == "STOPPED"]
	for i in 3:
		var material: StandardMaterial3D = parts["lamps"][i]
		material.emission_energy_multiplier = 3.0 if lit[i] else 0.0
		material.albedo_color = material.emission if lit[i] else material.emission.darkened(0.8)
	parts["sound"].stream_paused = not (state == "ON LINE" or (state == "STARTING" and stage > 0))


func set_supply(on: bool) -> void:
	if supply_lamp != null:
		supply_lamp.emission_energy_multiplier = 3.0 if on else 0.0


## The plate on the breaker box naming the area that feeds this one.
func label_feeder(feeder: String) -> void:
	if breaker_box != null:
		AreaBuilder.breaker_label(breaker_box, "FED FROM\n" + feeder, Vector3(0.0, -0.2, -0.062), 0.016, true)


## The plate on a generating set's control cabinet: its number and its lock's serial.
func label_unit(number: int, serial: int) -> void:
	if not generators.has(number):
		return
	var plate := Sign.make("UNIT %d\nSERIAL %05d" % [number, serial], 0.035, Color(0.08, 0.08, 0.08), Color(0.86, 0.85, 0.8))
	plate.position = Vector3(0.0, 1.15, 3.66)
	generators[number]["node"].add_child(plate)


## Equipment shut down, or back, on thermal protection: the terminals go dark; the lights stay.
func set_overheated(hot: bool) -> void:
	if hot == overheated:
		return
	overheated = hot
	for terminal in terminals:
		terminal.set_powered(powered and not hot)


## The dial's needle: from 10 °C at the left of its sweep to 50 °C at the right.
static func dial_angle(celsius: float) -> float:
	return lerpf(-2.2, 2.2, clampf((celsius - 10.0) / 40.0, 0.0, 1.0))


func show_temperature(celsius: float) -> void:
	if thermometer != null:
		thermometer.rotation.z = -dial_angle(celsius)


## A climate plant's unit fans: each drones while its unit runs.
func show_air_units(running: Dictionary) -> void:
	for number: int in air_units:
		var sound: AudioStreamPlayer3D = air_units[number]
		if not running.get(number, false):
			sound.stop()
		elif not sound.playing:
			sound.pitch_scale = 1.0
			sound.play(sound.get_meta("offset", 0.0))


## The warning of an air handling unit's fault: its fans wind down over the given seconds.
func wind_down(number: int, seconds: float) -> void:
	if air_units.has(number) and air_units[number].playing:
		create_tween().tween_property(air_units[number], "pitch_scale", 0.3, seconds)


## The warning of a breaker or unit trip: the lights flicker and the hum dips for the given seconds.
func flicker(seconds: float) -> void:
	if not powered:
		return
	var tween := create_tween()
	var elapsed := 0.0
	while elapsed < seconds:
		var gap := randf_range(0.04, 0.3)
		tween.tween_callback(_show_lights.bind(randf() < 0.6))
		tween.tween_interval(gap)
		elapsed += gap
	tween.tween_callback(func() -> void: _show_lights(powered))
	for sound in sounds:
		var dip := create_tween()
		var volume := sound.volume_db
		dip.tween_property(sound, "volume_db", volume - 10.0, seconds * 0.5)
		dip.tween_property(sound, "volume_db", volume, seconds * 0.5)


func _show_lights(on: bool) -> void:
	for light in lights:
		light.visible = on and powered
	for material in lamp_materials:
		material.emission_energy_multiplier = material.get_meta("energy") if on and powered else 0.0
