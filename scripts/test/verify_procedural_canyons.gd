extends "res://scripts/test/verify_canyons_combat.gd"

## Run with -- --drive for a continuous physics crossing of both route choices.
const Generator := preload("res://scripts/test/procedural_canyons_terrain.gd")
const Spec := Generator.Spec


func _run() -> void:
	var driving := "--drive" in OS.get_cmdline_user_args()
	var scene := SCENE.instantiate()
	scene.get_node("SubViewport/Course/TerrainManager").generate_route = true
	root.add_child(scene)
	current_scene = scene
	trial = scene.get_node("SubViewport/Course/EonDirector")
	if await _loaded():
		if driving:
			for system in ["TowerVisitController", "BossDirector", "EnemyStreamSpawner", "PlayerRig/GliderHUD"]:
				trial.get_node("../" + system).process_mode = Node.PROCESS_MODE_DISABLED
			for inside in [true, false]:
				await _drive(inside)
		else:
			await _exercise_course()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Procedural Canyons verification passed.")
	quit(int(failed))


func _reload(key: Key) -> bool:
	_press(key)
	for tick in 300:
		await process_frame
		if current_scene and not is_instance_valid(trial):
			trial = current_scene.get_node("SubViewport/Course/EonDirector")
			return await _loaded()
	_check(false, "Regeneration timed out")
	return false


func _exercise_course() -> void:
	var board := trial._rig.get_glider()
	_check(trial.towers.size() == 8 and trial.progress.current_level == 1, "Unexpected default stretch")
	_check(trial.loadout._god_mode_menu != null, "Missing God Mode")
	_check_window(board)
	await _check_exit()
	_press(KEY_HOME)
	if not await _loaded():
		return
	var layout := (trial.terrain as Generator).course
	for zone in [Plan.Region.NARROWS, Plan.Region.FRACTURE, Plan.Region.ABYSS, Plan.Region.DESCENT]:
		_press(KEY_PAGEDOWN)
		if not await _loaded():
			return
		_check(layout.reach_at(-board.global_position.x).region == zone, "Incorrect region checkpoint")
		_check_interior_skyline(trial.terrain as Generator)
	await _check_passages(board)
	_press(KEY_3)
	if not await _loaded():
		return
	var old_seed := trial.terrain.world_seed
	if not await _reload(KEY_N):
		return
	_check(trial.terrain.world_seed == old_seed + 1 and trial.progress.current_level == 3, "Seed or checkpoint lost")
	_check(layout.route_z(400.0) != trial.terrain.plan.route_z(400.0), "Regeneration left the old curves in place")
	if not await _reload(KEY_T):
		return
	_check(trial.towers.size() == 12 and trial.progress.current_level == 1, "Expected a longer course")
	_press(KEY_9)
	if not await _loaded():
		return
	_check(trial.boss.is_defeated(8) and not trial.course_complete(), "Tower 8 ended a longer course")
	board = trial._rig.get_glider()
	board.teleport_to(trial.towers[8].global_position + Vector3(150, 5, 0), PlayerRig.SPAWN_YAW_WEST)
	for tick in 30:
		await physics_frame
	_check(trial.boss._living_tower_index == 9, "Tower 9 encounter did not trigger")
	_press(KEY_BRACKETRIGHT)
	if not await _loaded():
		return
	_check(trial.progress.current_level == 10 and not trial.boss.has_living_boss(), "Next tower left a boss behind")
	await _check_late_combat(10)
	if not await _reload(KEY_T):
		return
	_check(trial.towers.size() == 2, "Length did not wrap")
	_press(KEY_8)
	await process_frame
	_check(not trial._loading and trial.progress.current_level == 1, "Accepted a missing tower")
	_press(KEY_2)
	if not await _loaded():
		return
	board = trial._rig.get_glider()
	var last := trial.towers[-1]
	board.teleport_to(last.global_position + Vector3(16, 3, 0), PlayerRig.SPAWN_YAW_WEST)
	await _visit(board, last, false)
	_check(trial.course_complete(), "Visiting the final regular tower did not complete the course")
	await _check_exit()
	# Reload the same scene with a custom itinerary that revisits Canyons.
	var manager := trial.terrain as Generator
	manager.itinerary = [Spec.new(Spec.Biome.CANYONS, 4), Spec.new(Spec.Biome.BADLANDS, 28),
			Spec.new(Spec.Biome.CANYONS, 8)]
	manager.canyon_visit = 2
	if not await _reload(KEY_N):
		return
	_check(trial.towers[0].tower_index == 33 and trial.towers[-1].tower_index == 40, "Wrong itinerary visit")
	_check(trial.progress.current_level == 34 and trial.next_upgrade_tower_label == "34", "Incorrect campaign offset")
	_check(trial.boss.is_defeated(33) and not trial.course_complete(), "Skipped bosses not cleared")
	await _check_late_combat(34)
	_press(KEY_8)
	if not await _loaded():
		return
	_check(trial.progress.current_level == 40 and trial._checkpoint() == 8, "Missing campaign finale")
	_check_window(trial._rig.get_glider())
	await _check_exit()


func _check_interior_skyline(terrain: Generator) -> void:
	var span := terrain._strip_range
	_check(span.y > span.x and terrain._strips.size() == span.y - span.x
			and terrain._strips.size() <= 7, "Unbounded or incomplete canyon skyline")
	var field := terrain._height_sampler as Generator.CourseField
	var shared := 0
	for id in range(span.x, span.y):
		var strip := terrain._strips.get(id) as MeshInstance3D
		if not strip:
			_check(false, "Missing canyon skyline strip %d" % id)
			continue
		_check(strip.get_child_count() == 0 and strip.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"Distant cliffs should have no collision or shadow pass")
		var vertices: PackedVector3Array = strip.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for p in vertices:
			var key := terrain._world_to_chunk(p)
			if not field.cliff_grids.has(key):
				continue
			if absf(field._triangle_height(p.x, p.z, key) - p.y) > 0.02:
				_check(false, "Interior skyline left the playable grid at %s" % p)
				return
			shared += 1
	if terrain._get_track_position().x < -terrain.MOUTH_LENGTH and terrain._get_track_position().x > terrain.plan.towers[-1].x + terrain.MOUTH_LENGTH:
		_check(shared > 0, "The ridge does not overlap the live canyon")


func _check_exit() -> void:
	var board := trial._rig.get_glider()
	var end_x := trial.towers[-1].position.x
	_press(KEY_END)
	if not await _loaded():
		return
	_check(absf(board.global_position.x - end_x + 55.0) < 1.0 and trial.course_complete(),
			"Exit checkpoint must start beyond the last tower")
	_check_window(board)
	var field := trial.terrain._height_sampler as Terrain.CourseField
	var skyline := trial.terrain.get_node("CanyonExitSkyline") as MeshInstance3D
	var points: PackedVector3Array = skyline.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var samples := 0
	for p in points:
		if p.x > end_x or p.x < end_x - 640.0 or absf(p.z) > 416.0:
			continue
		var key := trial.terrain._world_to_chunk(p)
		if not field.cliff_grids.has(key) or absf(field._triangle_height(p.x, p.z, key) - p.y) > 0.02:
			_check(false, "Exit skyline differs from collision terrain at %s" % p)
			break
		samples += 1
	_check(samples > 2000 and skyline.get_child_count() == 0, "Missing exit skyline or extra physics")
	var event := InputEventKey.new()
	event.keycode = KEY_END
	event.shift_pressed = true
	event.pressed = true
	root.push_input(event)
	if not await _loaded():
		return
	_check(absf(board.global_position.x - end_x - Trial.APPROACH_M) < 1.0 and sin(board.get_yaw()) > 0.99,
			"Shift+End should face back into the canyon from the dunes")
	_check(not trial.boss.has_living_boss() and trial.terrain._active_chunks.size() <= 60, "Exit leaked encounter or chunks")


func _check_late_combat(level: int) -> void:
	for tick in 250:
		await physics_frame
	trial.enemies._cull_active(false)
	var ground := trial.enemies._ground_counts()
	print("Tower ", level, " ground ", ground, " chunks ", trial.terrain._active_chunks.size())
	_check(ground.x > 0 and ground.y > 0 and ground.z > 0, "No late-game ground combat at %d" % level)
