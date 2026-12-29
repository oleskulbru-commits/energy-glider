extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons_combat.gd
const SCENE := preload("res://scenes/test/canyons_combat_test.tscn")
const Trial := preload("res://scripts/test/canyons_combat_run.gd")
const Terrain := Trial.Terrain
const Plan := Terrain.Plan
var trial: Trial
var failed := false
var _seams := {}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	root.push_input(event)


func _loaded() -> bool:
	for i in 6000:
		await process_frame
		if trial.loadout.is_open():
			trial.loadout._rifle_button.pressed.emit()
			trial.loadout._start_button.pressed.emit()
		if trial.startup_complete and not trial._loading and not paused:
			return true
		OS.delay_msec(3)
	_check(false, "Checkpoint load timed out")
	return false


func _check_plans() -> void:
	var offsets := LevelRun.tower_x_offsets_from_origin().slice(0, 8)
	var layouts := {}
	for s in Plan.TEST_SEEDS:
		var plan := Plan.new(s, 1.0, 0, offsets)
		var field := Terrain.CourseField.new(s, plan)
		var replay := Plan.new(s, 1.0, 0, offsets)
		_check_approach(plan, field)
		layouts[plan.route_z(350)] = true
		_check(plan.reaches.size() == 12, "Long legs need additional bends")
		_check(plan.region_edges == -Vector3(offsets[1], offsets[3], offsets[5]), "Wrong regional transitions")
		_check(plan.spans.size() == 7, "Missing overhead formations")
		var final := plan.reaches[-1]
		_check(final.half_width(final.arena - 535.0) <= 16.0 and final.half_width(final.arena) > 300.0,
				"Lost the narrow approach or open amphitheatre at Tower 8")
		for i in offsets.size():
			var site := plan.towers[i]
			_check(site == Vector2(offsets[i], 0.0), "Incorrect campaign tower position")
			for dx in [-75.0, -55.0, 0.0, 25.0]:
				var p := site + Vector2(dx, 0)
				_check(is_equal_approx(field.sample_height(p.x, p.y), 8.0) and not plan.clear_for_rock(p, 1.0),
						"Unsafe tower pad or departure at %s" % p)
		var banks: Array[float] = []
		var repeated := false
		var double_bends := 0
		for reach in plan.reaches:
			var pair := reach.lines(reach.fork)
			banks.append(signf(pair.x - pair.y))
			if banks.size() >= 2 and banks[-1] == banks[-2]:
				repeated = true
				_check(banks.size() == 2 or banks[-1] != banks[-3], "Three consecutive forks on the same side")
			if reach.second_apex != 0.0:
				double_bends += 1
			_check_fork_view(plan, field, reach)
			_check(absf(pair.y - pair.x) > 110.0, "Missing route choice")
			_check(field.sample_height(-reach.fork, (pair.x + pair.y) * 0.5) > 25.0, "Missing divider")
			for side: float in [-1.0, 1.0]:
				_check(field.sample_height(-reach.sweep, side * 350.0) > 355.0, "Lost high wall")
		_check(repeated and double_bends == 3, "Lost varied banks or double bends")
		for west in range(360, roundi(-offsets[-1]), 5):
			for inner in [false, true]:
				var z := plan.route_z(west, inner)
				_check(z == replay.route_z(west, inner), "Route changed on replay")
				_check(plan.bank_distance(west, z) <= -10.0 and field.sample_height(-west, z) < 25.0,
						"Obstructed line at %d, seed %d" % [west, s])
		var arena := Vector2(BossDirector.spawn_x_for_tower(offsets[-1]), 0)
		for i in 16:
			var p := arena + Vector2.from_angle(i * TAU / 16.0) * 240.0
			_check(plan.bank_distance(-p.x, p.y) < -10.0 and not plan.clear_for_rock(p, 5.0),
					"Boss arena blocked at %s" % p)
	_check(layouts.size() == Plan.TEST_SEEDS.size(), "Repeated canyon layouts")


func _check_approach(plan: Plan, field: Terrain.CourseField) -> void:
	var dune := DuneHeight.new(field.world_seed)
	var edge := Terrain.FOOTHILL_START
	for z: float in [-230.0, 0.0, 230.0]:
		_check(is_equal_approx(field.sample_height(edge, z), dune.sample_height(edge, z)),
				"Approach does not join the original dunes")
	_check(field.sample_height(0, 230) - field.sample_height(0, -230) > 150.0,
			"Missing staggered headlands")
	var highest := 0.0
	for x in range(80, 800, 8):
		var y := field.sample_height(x, 0)
		_check((y - field.sample_height(x + 8.0, 0)) / 8.0 < 0.25, "Steep entrance climb at %d" % x)
		_check(not plan.clear_for_rock(Vector2(x, 40.0), 5.0), "Rock encroaches on the approach")
		if x >= 300 and x <= 600:
			highest = maxf(highest, maxf(field.sample_height(x, 230), field.sample_height(x, -230)) - y)
	_check(highest > 30.0, "Missing canyon foothills")
	_check_headlands(field)


func _check_headlands(field: Terrain.CourseField) -> void:
	# The same landmarks should survive changes to the seed and fine detail.
	var summit := field.sample_height(-180, 330)
	_check(summit > 520.0, "Lost high plateau")
	for x in range(-160, 1, 16):
		_check(absf(field.sample_height(x, 330) - summit) < 25.0, "Broken plateau crest at %d" % x)
	var shoulders := minf(field.sample_height(250, 187), field.sample_height(250, 263))
	_check(shoulders - field.sample_height(250, 218) > 55.0, "Missing gully on the left headland")
	var block := field.sample_height(172, -273)
	var foot := maxf(field.sample_height(172, -175), field.sample_height(172, -377))
	_check(block - foot > 140.0, "Right block merged with the rim")
	for site: Vector2 in [Terrain.Headlands.LEFT_BLOCK, Terrain.Headlands.RIGHT_BLOCK]:
		var downhill := Vector2(1.0, -signf(site.y) * Terrain.Headlands.FAN_DRIFT)
		var head := site + downhill * 160.0
		var toe := site + downhill * 290.0
		_check(field.sample_height(head.x, head.y) - field.sample_height(toe.x, toe.y) > 22.0,
				"Missing debris fan below %s" % site)


func _check_fork_view(plan: Plan, field: Terrain.CourseField, reach: Plan.Reach) -> void:
	# Check both channels from the middle of the approach, 90 m before the divider.
	var eye := Vector2(-reach.preview, reach.lines(reach.preview).dot(Vector2(0.5, 0.5)))
	var height := field.sample_height(eye.x, eye.y) + 3.0
	for inside in [false, true]:
		var end := Vector2(-reach.nose - 25.0, plan.route_z(reach.nose + 25.0, inside))
		var target := field.sample_height(end.x, end.y) + 0.5
		var samples := ceili(eye.distance_to(end))
		for i in range(1, samples):
			var t := float(i) / samples
			var p := eye.lerp(end, t)
			if field.sample_height(p.x, p.y) > lerpf(height, target, t):
				_check(false, "Hidden fork near %s on seed %d" % [p, field.world_seed])
				break


func _check_window(board: GliderPlayer) -> void:
	var terrain := trial.terrain
	var field := terrain._height_sampler as Terrain.CourseField
	var window := terrain._cliff_window()
	_check(terrain._active_chunks.size() <= 60 and window.has_point(terrain._world_to_chunk(board.global_position)),
			"Unbounded terrain streaming")
	for key in field.cliff_grids:
		_check(terrain._active_chunks.has(key), "Stale collision grid")
		var neighbour := key + Vector2i.LEFT
		if not field.cliff_grids.has(neighbour) or ChunkBuilder.verts_per_side_for_chunk(key.x) \
				== ChunkBuilder.verts_per_side_for_chunk(neighbour.x):
			continue
		# Both grids must describe the same edge, including between shared vertices.
		_seams[key.x] = true
		var x := key.x * ChunkBuilder.CHUNK_SIZE
		for i in int(ChunkBuilder.CHUNK_SIZE):
			var z := key.y * ChunkBuilder.CHUNK_SIZE + i
			if absf(field._triangle_height(x, z, key) - field._triangle_height(x, z, neighbour)) > 0.01:
				_check(false, "Open cliff seam at %s" % Vector2(x, z))
				break
	var pieces := 0
	for x in range(window.position.x, window.end.x):
		for z in range(window.position.y, window.end.y):
			var key := Vector2i(x, z)
			var chunk: Node3D = terrain._active_chunks.get(key)
			_check(chunk != null and not chunk.get_meta("collision_pending"), "Missing ready chunk %s" % key)
			if terrain._has_cliffs(key):
				_check(field.cliff_grids.has(key), "Missing board probe grid")
			if chunk and chunk.has_node("CliffDetail"):
				pieces += 1
	_check(pieces > 0, "Missing canyon cliff meshes")
	var p := board.global_position
	var y := terrain.sample_height(p.x, p.z)
	var ray := PhysicsRayQueryParameters3D.create(Vector3(p.x, y + 1, p.z), Vector3(p.x, y - 1, p.z), 1)
	var hit := board.get_world_3d().direct_space_state.intersect_ray(ray)
	_check(not hit.is_empty() and absf(hit.position.y - y) < 0.02, "Collision disagrees with glider probe")


func _visit(board: GliderPlayer, tower: UpgradeTower, rest: bool) -> void:
	var menu := trial.get_node("../UpgradeTowerMenu") as UpgradeTowerMenu
	for i in 220:
		await process_frame
		if menu.is_open() and menu._reels.is_empty():
			break
	_check(menu.is_open() and paused, "Missing tower visit")
	if not menu.is_open():
		return
	for slot in trial.upgrades.get_offers(tower.tower_index).size():
		menu._on_card_pressed(slot)
		if menu._selected_slots.size() == menu._pick_limit:
			break
	# Selecting a card reveals the reward reels. Let them finish before confirming.
	for i in 240:
		if not menu._rolling_rewards:
			break
		await process_frame
	menu._confirm_and_close(rest)
	for i in 120:
		await process_frame
		if not menu.is_open():
			break
	_check(not paused and not menu.is_open(), "Tower menu did not release the glider")
	var env: Environment = trial.get_node("../WorldEnvironment").environment
	var sky := env.sky.sky_material as ShaderMaterial
	var dust: Color = sky.get_shader_parameter("horizon_haze")
	_check(dust.a > 0.0 and Color(dust, 1.0).is_equal_approx(env.fog_light_color),
			"Tower departure left the sky and canyon with different haze")
	var exit := PlayerRig.in_front_xz(tower.global_position)
	_check(Vector2(board.global_position.x, board.global_position.z).distance_to(exit) < 1.0,
			"Tower did not release the glider on its west side")


func _run() -> void:
	var scene := SCENE.instantiate()
	root.add_child(scene)
	current_scene = scene
	trial = scene.get_node("SubViewport/Course/EonDirector")
	trial.enemies._rng.seed = 450
	_check_plans()
	if await _loaded():
		if "--drive" in OS.get_cmdline_user_args():
			# Isolate continuous streaming and driving from combat and menu pauses.
			for system in ["TowerVisitController", "BossDirector", "EnemyStreamSpawner", "PlayerRig/GliderHUD"]:
				trial.get_node("../" + system).process_mode = Node.PROCESS_MODE_DISABLED
			for inside in [true, false]:
				await _drive(inside)
		else:
			await _check_combat()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Canyons combat verification passed.")
	quit(1 if failed else 0)


func _drive_line(plan: Plan, west: float, inside: bool) -> float:
	# Pass alongside the solid tower supports on the flat sand.
	var distance := absf(west + plan.nearest_tower(west).x)
	return plan.route_z(west, inside) + 38.0 * (1.0 - smoothstep(30.0, 165.0, distance))


func _drive(inside: bool) -> void:
	_press(KEY_PAGEUP)
	if not await _loaded():
		return
	var board := trial._rig.get_glider()
	var terrain := trial.terrain
	var plan := terrain.plan
	var deviation := 0.0
	var peak := 0
	Input.action_press("move_forward")
	for tick in 50000:
		await physics_frame
		var p := board.global_position
		var chunk := terrain._active_chunks.get(terrain._world_to_chunk(p)) as Node3D
		if not chunk or chunk.get_meta("collision_pending"):
			_check(false, "Missing collision beneath glider at %s" % p)
			break
		peak = maxi(peak, terrain._active_chunks.size())
		deviation = maxf(deviation, absf(p.z - _drive_line(plan, -p.x, inside)))
		var clearance := p.y - terrain.sample_height(p.x, p.z)
		if deviation > 16.0 or clearance <= 0.0 or clearance > 25.0:
			_check(false, "Lost driving line at %s" % p)
			break
		if p.x <= plan.towers[-1].x:
			break
		var aim := atan2(-32.0, _drive_line(plan, -p.x + 32.0, inside) - p.z)
		var turn := angle_difference(aim, board.get_yaw()) * 2.65 + board.get_yaw_velocity() * 0.18
		Input.action_press("steer_right", clampf(turn, 0.0, 1.0))
		Input.action_press("steer_left", clampf(-turn, 0.0, 1.0))
	for action in ["move_forward", "steer_left", "steer_right"]:
		Input.action_release(action)
	print("Inside" if inside else "Outside", " finish ", board.global_position, " deviation ", deviation, " peak chunks ", peak)
	_check(board.global_position.x <= plan.towers[-1].x and peak <= 60, "Continuous crossing failed")


func _check_sun_shafts() -> void:
	var clock := trial.get_node("../DayNightCycle") as DayNightCycle
	var env: Environment = trial.get_node("../WorldEnvironment").environment
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		_check(not env.volumetric_fog_enabled, "Volumetric dust requires Forward+")
		return
	var dust := (trial.get_node("../SunShafts") as FogVolume).material as ShaderMaterial
	var saved := clock.time_normalized
	trial._start_at_distance(-trial.towers[1].position.x - 240.0)
	if not await _loaded():
		return
	# At this bend the morning sun is high enough at 65 s, but behind the rim.
	var initial := Vector2.ZERO
	for sec in [100.0, 120.0, 65.0, 1.0, 239.0, 361.0]:
		clock.time_normalized = sec / clock.get_full_cycle_sec()
		clock._apply_time_visuals()
		await physics_frame
		await physics_frame
		var expected: bool = sec == 100.0 or sec == 120.0
		_check(env.volumetric_fog_enabled == expected, "Unexpected sun shafts at %s s" % sec)
		if expected and env.volumetric_fog_enabled:
			var beams: PackedVector4Array = dust.get_shader_parameter(&"shafts")
			var landing := Vector2(beams[0].x, beams[0].y)
			if sec == 100.0:
				initial = landing
			else:
				_check(landing.distance_to(initial) > 25.0, "Shaft did not move with the sun")
	clock.time_normalized = saved
	clock._apply_time_visuals()
	var night := NightVolume.new()
	night.follow_host = false
	trial.add_child(night)
	night.global_position = trial._rig.get_follow_camera().global_position
	night.set_fade(1.0)
	await physics_frame
	await physics_frame
	_check(not env.volumetric_fog_enabled, "Direct sun in local darkness")
	night.free()
	await physics_frame
	await physics_frame
	_check(env.volumetric_fog_enabled, "Sun did not return after local darkness lifted")


func _check_passages(board: GliderPlayer) -> void:
	var terrain := trial.terrain
	var plan := terrain.plan
	var space := board.get_world_3d().direct_space_state
	# Check streamed collision too. A clear height field alone would miss a placed rock.
	var first := plan.reaches[0]
	var eye := Vector3(-first.preview, 0, first.lines(first.preview).dot(Vector2(0.5, 0.5)))
	eye.y = terrain.sample_height(eye.x, eye.z) + 3.0
	for inside in [false, true]:
		var target := Vector3(-first.nose - 25.0, 0, plan.route_z(first.nose + 25.0, inside))
		target.y = terrain.sample_height(target.x, target.z) + 0.5
		_check(space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, target, 1)).is_empty(),
				"First fork occluded by streamed terrain")
	for span in plan.spans:
		_press(KEY_B)
		if not await _loaded():
			return
		await physics_frame
		var shelf := span.kind == Plan.Roof.SHELF
		var west := -board.global_position.x
		_check(absf(west - (span.west - span.length * 0.5 - 100.0)) < 1.0 and
				absf(board.global_position.z - plan.route_z(west, shelf)) < 1.0, "Wrong bridge checkpoint")
		for dz: float in [-4.0, 0.0, 4.0]:
			var at := Vector3(-span.west, 0, span.z + dz)
			at.y = terrain.sample_height(at.x, at.z)
			var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.UP * 200.0, 1)
			var hit := space.intersect_ray(ray)
			_check(not hit.is_empty() and hit.position.y - at.y >= 15.0, "Missing or low roof at %s" % at)
		if shelf:
			var wide := Vector3(-span.west, 0, plan.route_z(span.west))
			wide.y = terrain.sample_height(wide.x, wide.z)
			var ray := PhysicsRayQueryParameters3D.create(wide + Vector3.UP, wide + Vector3.UP * 200.0, 1)
			_check(space.intersect_ray(ray).is_empty(), "Shortcut roof also blocks open route")


func _check_skyline(skyline: MeshInstance3D) -> void:
	# Compare the distant mesh with the actual loaded triangles at their
	# common vertices, including both slides, the gully and the dune crest.
	var field := trial.terrain._height_sampler as Terrain.CourseField
	var vertices: PackedVector3Array = skyline.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var checked := 0
	for point in vertices:
		if point.x < 0.0 or point.x > 640.0 or absf(point.z) > 416.0:
			continue
		var key := trial.terrain._world_to_chunk(point)
		if not field.cliff_grids.has(key) or absf(field._triangle_height(point.x, point.z, key) - point.y) > 0.02:
			_check(false, "Skyline does not match playable terrain at %s" % point)
			return
		checked += 1
	_check(checked > 0, "Skyline does not cover the approach")


func _check_combat() -> void:
	var rig := trial.get_node("../PlayerRig") as PlayerRig
	var board := rig.get_glider()
	var health := rig.get_node("PlayerHealth") as PlayerHealth
	var hud := rig.get_node("GliderHUD") as GliderHUD
	await _check_sun_shafts()
	_press(KEY_PAGEUP)
	if not await _loaded():
		return
	_check(absf(board.global_position.x + Trial.APPROACH_M) < 1.0, "Missing approach checkpoint")
	var skyline := trial.terrain.get_node_or_null("CanyonSkyline") as MeshInstance3D
	_check(skyline != null and skyline.is_visible_in_tree() and skyline.get_aabb().size.y > 400.0
			and skyline.get_child_count() == 0, "Expected a distant ridge without physics")
	if skyline:
		_check_skyline(skyline)
	_check(trial.terrain._cliff_window().position.x >= 0, "Test must start before the canyon walls load")
	var outcrops := 0
	for chunk: Node3D in trial.terrain._active_chunks.values():
		for rocks in chunk.get_children():
			if rocks.name.begins_with("Formation_"):
				outcrops += 1
	_check(outcrops > 0, "No sandstone on the dune approach")
	_press(KEY_HOME)
	if not await _loaded():
		return
	_check(-board.global_position.x < trial.terrain.plan.reaches[0].start, "Home skipped first fork")
	await _check_passages(board)
	for level in range(1, 9):
		_press(KEY_1 + level - 1)
		if not await _loaded():
			break
		_check(trial.towers.size() == 8 and trial.progress.current_level == level, "Wrong tower at %d" % level)
		_check(trial.is_run_active() and not board.freeze and not board.is_run_ended(), "Inactive glider")
		_check(trial.enemies._active.is_empty() and trial.enemies._active_drones.is_empty(), "Enemy carryover")
		_check_window(board)
		if level == 1:
			Input.action_press("move_forward")
		for tick in 315:
			await physics_frame
		Input.action_release("move_forward")
		# physics_frame resumes before the spawner's update. Match its
		# daylight cleanup before counting casualties from the last tick.
		trial.enemies._cull_active(false)
		var ground := trial.enemies._ground_counts()
		var drones := trial.enemies._drones_spawned_in_level
		print("Tower ", level, " ground ", ground, " drones ", drones, " chunks ", trial.terrain._active_chunks.size())
		_check(ground.x > 0 and (ground.y > 0) == (level >= 4) and (ground.z > 0) == (level >= 2),
				"Incorrect ground enemy schedule at %d" % level)
		_check(drones <= CombatDrone.drone_cap_for_level(level), "Drone cap exceeded")
		_check(hud._bonus_radar_phase == GliderHUD.RADAR_IDLE, "Unexpected bonus tower on radar")
		if level == 1:
			_check(trial.stats.kills_for(&"rifle") > 0, "Starter rifle did not kill a crawler")
			health.take_damage(health.current)
			for i in 180:
				await physics_frame
			_check(trial.awaiting_death_choice, "Missing death screen")
			trial.request_try_again()
			if not await _loaded():
				break
			_check(health.current == health.get_max() and not board.is_run_ended(), "Death retry failed")
		if level == 1 or level == 2:
			var tower := trial.towers[level - 1]
			board.teleport_to(tower.global_position + Vector3(16, 3, 0), PlayerRig.SPAWN_YAW_WEST)
			await _visit(board, tower, level == 2)
		if level == 4:
			_press(KEY_L)
			_check(trial.upgrades.owned_weapon_count() == 4, "Missing combat loadout")
		if level == 8:
			_check(drones > 0, "Missing late-game drones")
			var encounter := trial.towers[-1].global_position + Vector3(150, 5, 0)
			board.teleport_to(encounter, PlayerRig.SPAWN_YAW_WEST)
			for i in 100:
				await physics_frame
			_check(trial.boss.has_living_boss(), "Tower 8 encounter did not trigger")
			_press(KEY_R)
			if not await _loaded():
				break
			_check(not trial.boss.has_living_boss() and trial.progress.current_level == 8, "Boss retry failed")
			board.teleport_to(encounter, PlayerRig.SPAWN_YAW_WEST)
			for i in 100:
				await physics_frame
			if trial.boss.has_living_boss():
				trial.boss._living.take_damage(100000)
				await _visit(board, trial.towers[-1], false)
			_check(trial.boss.is_defeated(8) and hud._readouts._title == "CANYONS COMPLETE",
					"Tower 8 completion failed")
	_check(_seams.size() == 2, "Did not stream both changes in terrain density")
