extends "res://scripts/test/biome_combat_run.gd"

const Terrain := preload("res://scripts/test/canyons_combat_terrain.gd")
const DUNE_START_M := 48.0
const APPROACH_M := -1120.0
@onready var terrain: Terrain = $"../TerrainManager"
var _inside_cut := false


func _boot() -> void:
	# Match the view and depth haze of the short canyon preview.
	_rig.get_follow_camera().default_pitch_deg = 12.0
	var world := $"../WorldEnvironment" as WorldEnvironment
	world.environment.fog_light_color = Terrain.HAZE_COLOR
	world.environment.fog_density = Terrain.HAZE_DENSITY
	world.environment.fog_aerial_perspective = Terrain.AERIAL_PERSPECTIVE
	_day_night.set_horizon_haze(Color(Terrain.HAZE_COLOR, Terrain.HORIZON_OPACITY))
	await super._boot()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.keycode not in [KEY_PAGEUP, KEY_HOME, KEY_B]:
		super._unhandled_key_input(event)
	elif not _loading and event.pressed and not event.is_echo() and not get_tree().paused:
		if event.keycode == KEY_PAGEUP:
			_start_at_distance(APPROACH_M)
		elif event.keycode == KEY_HOME:
			# The normal Tower 1 checkpoint is already past the descent.
			_start_at_distance(DUNE_START_M)
		else:
			_next_bridge()
		get_viewport().set_input_as_handled()


func _start_at(number: int) -> void:
	if number == towers.size() or BossDirector.is_boss_tower(towers[number - 1].tower_index):
		# Start before the last turn, instead of spawning under its roof.
		await _start_at_distance(-towers[number - 1].position.x - 770.0)
	else:
		await super._start_at(number)


func _next_bridge() -> void:
	var spans := terrain.plan.spans
	var west := -_rig.get_glider().global_position.x
	var next := spans[0]
	for span in spans:
		if span.west - 0.5 * span.length - 100.0 > west + 1.0:
			next = span
			break
	# The shelf shortcuts have an open alternative. Aim down the covered
	# line for this one checkpoint, leaving normal spawns on the broad bank.
	_inside_cut = next.kind == Terrain.Plan.Roof.SHELF
	await _start_at_distance(next.west - 0.5 * next.length - 100.0)
	_inside_cut = false


func _tower_sites() -> Array[Vector2]:
	return terrain.plan.towers


func _route_z(west: float) -> float:
	return terrain.plan.route_z(west, _inside_cut)
