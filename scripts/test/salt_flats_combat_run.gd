extends "res://scripts/test/biome_combat_run.gd"

const Terrain := preload("res://scripts/test/salt_flats_combat_terrain.gd")
const Board := preload("res://scripts/test/salt_flats_glider.gd")
const BrineSky := preload("res://scripts/test/brine_sky.gd")
const LIGHT_PHASES := [0.36, 0.91, 1.03]
const LIGHT_NAMES := ["Day", "Golden hour", "Blue hour"]
@onready var terrain: Terrain = $"../TerrainManager"
var _ramp: Terrain.Ruins.Ramp
var _light := 0
var _region := ""


func _boot() -> void:
	if terrain.world_stretch:
		$"../SaltFronts".course_length = terrain.world_stretch.length_m
	_rig.get_follow_camera().default_pitch_deg = 13.0
	(_get_glider() as Board)._ramps = terrain.plan.ramps
	_set_light(_light)
	await super._boot()
	if DisplayServer.get_name() != "headless":
		var mirror := BrineSky.new(terrain, _get_glider(), towers, $"../Sun")
		mirror._eye.far = 2300.0
		get_parent().add_child(mirror)


func _process(delta: float) -> void:
	super._process(delta)
	if _loading or terrain.world_stretch:
		return
	var region := terrain.plan.region(-_get_glider().global_position.x)
	if region != _region:
		_region = region
		tips.text = "%s   ·   %d   ·   %s      PgUp  Start    1–8  Towers    J  Ramp    R  Retry    L  Weapons    T  Light    N  Seed    H  Hide" % [
				region, terrain.world_seed, LIGHT_NAMES[_light]]


func _unhandled_key_input(event: InputEvent) -> void:
	if _loading or not event.pressed or event.is_echo() or get_tree().paused:
		return
	match event.keycode:
		KEY_PAGEUP:
			_start_at_distance(0.0)
		KEY_J:
			_next_ramp()
		KEY_T:
			_set_light((_light + 1) % LIGHT_PHASES.size())
		KEY_N:
			if terrain.world_stretch:
				return
			get_viewport().set_input_as_handled()
			_change_seed()
			return
		_:
			super._unhandled_key_input(event)
			return
	get_viewport().set_input_as_handled()


func _set_light(index: int) -> void:
	_light = index
	_region = ""
	_day_night.time_normalized = LIGHT_PHASES[index] * _day_night.get_day_fraction()
	_day_night._apply_time_visuals()


func _change_seed() -> void:
	var tree := get_tree()
	# Let input propagation and pending skeleton updates finish before
	# removing the old viewport and its enemies.
	_loading = true
	loading.show()
	tree.paused = true
	enemies.clear_stream()
	await tree.process_frame
	var packed := load(tree.current_scene.scene_file_path) as PackedScene
	var next := packed.instantiate()
	var manager: Terrain = next.get_node("SubViewport/Course/TerrainManager")
	var seeds := Terrain.Plan.TEST_SEEDS
	manager.world_seed = seeds[(seeds.find(terrain.world_seed) + 1) % seeds.size()]
	var director := next.get_node("SubViewport/Course/EonDirector")
	director.start_tower = _checkpoint()
	director._light = _light
	tree.change_scene_to_node.call_deferred(next)


func _next_ramp() -> void:
	if terrain.plan.ramps.is_empty():
		return
	var x := _get_glider().global_position.x
	_ramp = terrain.plan.ramps[0]
	for candidate in terrain.plan.ramps:
		if candidate.approach().x < x - 1.0:
			_ramp = candidate
			break
	await _start_at_distance(-_ramp.approach().x)
	_ramp = null


func _tower_sites() -> Array[Vector2]:
	return terrain.plan.towers


func _route_z(west: float) -> float:
	if _ramp:
		var start := _ramp.approach()
		return start.z + (west + start.x) * _ramp.uphill.z / -_ramp.uphill.x
	return 0.0


func _start_at_distance(west: float) -> void:
	$"../SaltSkimmer".reset()
	await super._start_at_distance(west)
	$"../SaltWhirl".follow_course(_get_glider())
