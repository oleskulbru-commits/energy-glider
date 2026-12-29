extends "res://scripts/test/badlands_test.gd"

## Standalone F6 course. Restart at the dune ridge with R or drop straight
## onto the old shoreline, open pan or one of the silt channels with 4–6.
const Basin := preload("res://scripts/test/salt_flats_terrain.gd")
const BrineSky := preload("res://scripts/test/brine_sky.gd")
const SHORE := Vector3(-482.0, 0.0, 0.0)
const PAN := Vector3(-816.0, 0.0, 0.0)
const BRINE_RUN := Vector3(-906.0, 0.0, 0.0)
const CHANNEL := Vector3(-1220.0, 0.0, 149.0)
# Approach alongside the structures so forward input clears the pipe and pier.
const INTAKE := Vector3(-994.0, 0.0, -138.0)
const ISLAND := Vector3(-1266.0, 0.0, 193.0)
const PIER := Vector3(-1466.0, 0.0, 239.0)
const LIGHT_PHASES := [0.36, 0.91, 1.03]
const LIGHT_NAMES := ["Day", "Golden hour", "Blue hour"]
var _light := 0
@onready var cycle: DayNightCycle = $DayNightCycle


func _ready() -> void:
	super._ready()
	var camera := rig.get_follow_camera()
	camera.default_pitch_deg = 13.0
	camera.reset_follow_state()
	_set_light(0)
	if DisplayServer.get_name() != "headless":
		add_child(BrineSky.new(terrain as Basin, glider, towers, $Sun))
	# Let PlayerRig save the original full-course spawn first.
	_jump_to.call_deferred(PAN)


func _jump_facing(point: Vector3, yaw: float) -> void:
	$SaltSkimmer.reset()
	super._jump_facing(point, yaw)


func _set_light(index: int) -> void:
	_light = index
	cycle.time_normalized = LIGHT_PHASES[index] * cycle.get_day_fraction()
	cycle._apply_time_visuals()
	$HUD/Info/Rows/Hint.text = (
		"1–3  Towers    4  Shore    5  Flats    6  Channel    R  Full run\n"
		+ "7  Pump station    8  Salt island    9  Broken pier    0  Brine run\n"
		+ "J  Pier jump    P  Pump jump    Shift  Boost\n"
		+ "L  Light (%s)    Space  Jump    C  View    H  Hide" % LIGHT_NAMES[index]
	)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.is_echo():
		return
	match event.keycode:
		KEY_4:
			_jump_to(SHORE)
		KEY_5:
			_jump_to(PAN)
		KEY_6:
			_jump_facing(CHANNEL, atan2(-1.0, 0.68))
		KEY_7:
			_jump_to(INTAKE)
		KEY_8:
			_jump_to(ISLAND)
		KEY_9:
			_jump_to(PIER)
		KEY_0:
			_jump_to(BRINE_RUN)
		KEY_J, KEY_P:
			var ramp := Basin.Ruins.pier if event.keycode == KEY_J else Basin.Ruins.pump
			_jump_facing(ramp.approach(), atan2(ramp.uphill.x, ramp.uphill.z))
		KEY_L:
			_set_light((_light + 1) % LIGHT_PHASES.size())
		_:
			super._unhandled_key_input(event)
			return
	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if loading.visible:
		if not terrain.course_ready():
			return
		for tower in towers:
			tower.snap_to_terrain()
		rig.snap_camera_now()
		glider.freeze = false
		loading.hide()
	var point := glider.global_position
	var blend := terrain.region_at(point)
	var region := "SALT FLATS" if blend > 0.93 else ("SHORELINE" if blend > 0.07 else "DUNES")
	var target := "Route complete"
	for tower in towers:
		var west := point.x - tower.position.x
		if west >= 0.0:
			target = "Tower %d    %d m" % [tower.tower_index, ceili(west)]
			break
	title.text = "%s    /    %s    /    %d m/s" % [region, target, roundi(glider.get_horizontal_speed())]
