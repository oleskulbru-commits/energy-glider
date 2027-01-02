extends "res://scripts/test/canyons_combat_run.gd"

const Generator := preload("res://scripts/test/procedural_canyons_terrain.gd")
const Layout := Generator.GeneratedPlan
const Board := preload("res://scripts/test/badlands_glider.gd")
const LENGTHS := [2, 4, 8, 12]
@onready var generator: Generator = $"../TerrainManager"
var _last_reach: Terrain.Plan.Reach
var _last_checkpoint := 0
var _complete := false
var _high_entry: Terrain.Plan.Grade
var _has_jumps := false
var _has_elevation := false


func _boot() -> void:
	var board := _rig.get_glider() as Board
	board.canyon_plan = generator.plan
	if generator.course:
		for reach in generator.course.reaches:
			_has_jumps = _has_jumps or reach.grade.ledge_side != 0.0
			_has_elevation = _has_elevation or not reach.grade.label().is_empty()
		first_tower_index = generator.course.stretch.legs[0].tower
		loading.get_node("Label").text = "Generating Canyons"
	await super._boot()


func _start_at(number: int) -> void:
	if generator.course and number == 1 and not startup_complete:
		await _start_at_distance(DUNE_START_M)
	else:
		await super._start_at(number)


func _start_at_distance(west: float) -> void:
	if not generator.course:
		await super._start_at_distance(west)
		return
	# Keep the rig's initial spawn and terrain grid local. Once the rig is
	# ready, map its westward progress onto the selected campaign stretch.
	terrain.run_origin.x = generator.course.stretch.origin_m
	if not generator.world_stretch:
		upgrades.clear_visited_this_life()
	if west > generator.course.stretch.length_m:
		upgrades.mark_visited_this_life(towers[-1].tower_index)
	_complete = false
	_last_checkpoint = 0
	await super._start_at_distance(west)


func _process(delta: float) -> void:
	super._process(delta)
	if _loading or not generator.course:
		return
	if not _complete and course_complete():
		_complete = true
		objective_changed.emit(get_objective_text())
	if generator.world_stretch:
		return
	var layout := generator.course
	var west := -_get_glider().global_position.x
	var reach := layout.reach_at(west) if west < layout.stretch.length_m else null
	var checkpoint := _checkpoint()
	if reach == _last_reach and checkpoint == _last_checkpoint:
		return
	_last_reach = reach
	_last_checkpoint = checkpoint
	var location := "Canyon exit   ·   Shift+End  Look back"
	if reach:
		var feature := layout.features[layout.reaches.find(reach)]
		var label := reach.grade.label()
		location = "%s   ·   %s" % [Layout.REGION_NAMES[reach.region], label if label else Layout.FEATURE_NAMES[feature]]
	var length_key := "   T Length" if _next_count() != towers.size() else ""
	var previews := "   V Elevation" if _has_elevation else ""
	if _has_jumps:
		previews += "   J Jump run"
	var numbers := "1" if towers.size() == 1 else "1–%d" % mini(towers.size(), 9)
	if towers.size() >= 10:
		numbers += ", 0"
	tips.text = "%s   ·   Seed %d   ·   Tower %d/%d   ·   %.1f km\n" % [
			location, generator.world_seed, checkpoint, towers.size(), layout.stretch.length_m / 1000.0]
	tips.text += "N Seed%s   %s Towers   [ ] Cycle   PgDn Region   End Exit   B Underpass%s   R Retry   L Weapons   H Hide" % [
			length_key, numbers, previews]


func _next_count() -> int:
	if not generator.itinerary.is_empty():
		return towers.size()
	var remaining := Generator.Route.Schedule.SEGMENT_COUNT - first_tower_index + 1
	for length: int in LENGTHS:
		if length > towers.size() and length <= remaining:
			return length
	return mini(LENGTHS[0], remaining)


func _unhandled_key_input(event: InputEvent) -> void:
	if not generator.course:
		super._unhandled_key_input(event)
		return
	if _loading or not event.pressed or event.is_echo() or get_tree().paused:
		return
	if generator.world_stretch and event.keycode in [KEY_N, KEY_T]:
		return
	match event.keycode:
		KEY_V:
			_next_elevation()
		KEY_J:
			_next_elevation(true, event.shift_pressed)
		KEY_END:
			_preview_exit(event.shift_pressed)
		KEY_N:
			_regenerate(-1 if event.shift_pressed else 1, generator.tower_count)
		KEY_T:
			var next_count := _next_count()
			if next_count == towers.size():
				return
			_regenerate(0, next_count)
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT, KEY_COMMA, KEY_PERIOD:
			var step := -1 if event.keycode in [KEY_BRACKETLEFT, KEY_COMMA] else 1
			_start_at(wrapi(_checkpoint() + step, 1, towers.size() + 1))
		KEY_PAGEDOWN:
			var west := -_get_glider().global_position.x
			var target := DUNE_START_M
			for i in 4:
				var cut := terrain.plan.region_edges[i]
				if cut > west + 1.0 and cut < generator.course.stretch.length_m:
					target = cut + DUNE_START_M
					break
			_start_at_distance(target)
		_:
			super._unhandled_key_input(event)
			return
	get_viewport().set_input_as_handled()


func _next_elevation(jumps_only := false, retry := false) -> void:
	var here := -_get_glider().global_position.x
	var first: Terrain.Plan.Grade
	for reach in generator.course.reaches:
		var g := reach.grade
		if jumps_only and g.ledge_side == 0.0:
			continue
		if g.label().is_empty() or (g.tower and g.start > g.climb.y):
			continue
		if not first:
			first = g
		if retry:
			if g.jump_checkpoint() <= here + 2.0:
				first = g
			continue
		if (g.jump_checkpoint() if jumps_only else g.checkpoint()) > here + 2.0:
			first = g
			break
	if first:
		if first.bridge or jumps_only or (first.ledge_side != 0.0 and first.rise == 0.0):
			_high_entry = first
		_inside_cut = first.channel > 0.0
		await _start_at_distance(first.jump_checkpoint() if jumps_only else first.checkpoint())
		_inside_cut = false
		_high_entry = null


func _route_z(west: float) -> float:
	if _high_entry:
		if _high_entry.bridge:
			return _high_entry.bridge.upper_z(west)
		return super._route_z(west) + _high_entry.ledge_offset(west)
	return super._route_z(west)


func _preview_exit(look_back: bool) -> void:
	var distance := -APPROACH_M if look_back else 55.0
	await _start_at_distance(generator.course.stretch.length_m + distance)
	if look_back:
		var board := _rig.get_glider()
		board.teleport_to(board.global_position, -PlayerRig.SPAWN_YAW_WEST)
		var camera := _rig.get_follow_camera()
		camera.reset_follow_state()
		camera.snap_follow_yaw(-PlayerRig.SPAWN_YAW_WEST)
		_rig.snap_camera_now()


func _regenerate(seed_delta: int, count: int) -> void:
	# Replace the complete test so in-flight mesh jobs never see a new plan.
	var tree := get_tree()
	_loading = true
	loading.show()
	tree.paused = true
	enemies.clear_stream()
	await tree.process_frame
	var next := (load(tree.current_scene.scene_file_path) as PackedScene).instantiate()
	var manager: Generator = next.get_node("SubViewport/Course/TerrainManager")
	manager.generate_route = true
	manager.world_seed = generator.world_seed + seed_delta
	manager.first_tower = generator.first_tower
	manager.tower_count = count
	manager.difficulty_bias = generator.difficulty_bias
	manager.width_scale = generator.width_scale
	manager.itinerary = generator.itinerary
	manager.canyon_visit = generator.canyon_visit
	var director := next.get_node("SubViewport/Course/EonDirector")
	director.start_tower = _checkpoint() if seed_delta != 0 else 1
	tree.change_scene_to_node.call_deferred(next)
