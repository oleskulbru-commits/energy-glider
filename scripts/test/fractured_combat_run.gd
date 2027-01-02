extends "res://scripts/test/biome_combat_run.gd"

const Terrain := preload("res://scripts/test/fractured_combat_terrain.gd")
const Board := preload("res://scripts/test/fractured_wasteland_glider.gd")
const Descent := preload("res://scripts/test/fractured_fall.gd")
const START_M := 48.0

@onready var terrain: Terrain = $"../TerrainManager"
var _descent := Descent.new()


func _boot() -> void:
	process_physics_priority = 1
	add_child(_descent)
	_descent.setup(_rig.get_glider() as Board)
	var camera := _rig.get_follow_camera()
	camera.distance_presets = [3.8, 6.0, 10.0, 18.0, 32.0]
	camera.max_zoom_distance = 32.0
	camera.zoom_wheel_step = 1.5
	camera.default_pitch_deg = 27.0
	camera.cycle_distance_preset()
	var env := ($"../WorldEnvironment" as WorldEnvironment).environment
	env.fog_light_color = Color("a67864")
	env.fog_density = 0.00105
	_day_night.set_horizon_haze(Color(env.fog_light_color, 0.38))
	terrain.set_haze(env.fog_light_color.lerp(Color("e5b799"), env.fog_aerial_perspective), env.fog_density)
	await super._boot()


func _physics_process(delta: float) -> void:
	if _loading:
		return
	var board := _rig.get_glider() as Board
	if board.fall_depth > 0.0:
		_descent.track(board, _rig.get_follow_camera(), delta)
	else:
		_descent.reset()


func _tower_sites() -> Array[Vector2]:
	return terrain.course.towers


func _route_z(west: float) -> float:
	return terrain.course.route_z(west)


func _start_at(number: int) -> void:
	_descent.reset()
	# Start each leg on the previous tower's departure pad. Starting a
	# fixed distance from the next tower can put the board over a chasm.
	var west := START_M if number == 1 else -towers[number - 2].position.x + PlayerRig.SPAWN_WEST_OFFSET_M
	await _start_at_distance(west)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.keycode != KEY_HOME:
		super._unhandled_key_input(event)
	elif not _loading and event.pressed and not event.is_echo() and not get_tree().paused:
		upgrades.reset_run()
		_start_at(1)
		get_viewport().set_input_as_handled()
