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
		_check(plan.region_edges == -Vector4(offsets[1], offsets[3], offsets[5], offsets[5]), "Wrong regional transitions")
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
	scene.get_node("SubViewport/Course/TerrainManager").generate_route = false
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


func _check_close_grains(wisps: MultiMeshInstance3D, shaft: Vector4) -> void:
	const Shafts := preload("res://scripts/test/canyons_sun_shafts.gd")
	var fines := wisps.material_override as ShaderMaterial
	var slope: Vector2 = fines.get_shader_parameter(&"sun_slope")
	var far_count: int = fines.get_shader_parameter(&"shaft_count") * Shafts.WISPS_PER_OPENING
	_check(wisps.multimesh.visible_instance_count == far_count, "Distant ray still drawing close dust")
	# Look from inside the light without moving the glider or changing the sun.
	var previous := trial.get_viewport().get_camera_3d()
	var camera := Camera3D.new()
	trial.add_child(camera)
	var y := shaft.z + 3.0
	camera.global_position = Vector3(shaft.x + slope.x * y, y, shaft.y + slope.y * y)
	camera.make_current()
	await physics_frame
	await physics_frame
	var near_count: int = fines.get_shader_parameter(&"shaft_count") * Shafts.WISPS_PER_OPENING
	_check(wisps.is_visible_in_tree() and wisps.multimesh.visible_instance_count == near_count + Shafts.CLOSE_GRAINS,
			"Missing grain field inside the ray")
	previous.make_current()
	camera.free()
	await physics_frame
	await physics_frame
	_check(wisps.multimesh.visible_instance_count == far_count, "Close dust remained after leaving the ray")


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
	var wisps := trial.get_node("../SunShafts/SunlitDust") as MultiMeshInstance3D
	var fines := wisps.material_override as ShaderMaterial
	var reduced: Variant = GameSettings.preferences.get("reduced")
	GameSettings.preferences["reduced"] = false
	# At this bend the morning sun is high enough at 65 s, but behind the rim.
	var initial := Vector2.ZERO
	var morning_light := Vector3.ZERO
	for sec in [100.0, 120.0, 65.0, 1.0, 239.0, 361.0]:
		clock.time_normalized = sec / clock.get_full_cycle_sec()
		clock._apply_time_visuals()
		await physics_frame
		await physics_frame
		var expected: bool = sec == 100.0 or sec == 120.0
		_check(env.volumetric_fog_enabled == expected, "Unexpected sun shafts at %s s" % sec)
		_check(wisps.is_visible_in_tree() == expected, "Sunlit dust disagrees with the rim at %s s" % sec)
		if expected and env.volumetric_fog_enabled:
			var beams: PackedVector4Array = dust.get_shader_parameter(&"shafts")
			var drift: Vector2 = dust.get_shader_parameter(&"drift")
			await physics_frame
			_check(drift != dust.get_shader_parameter(&"drift"), "Dust stopped when the sun was held still")
			_check(fines.get_shader_parameter(&"drift") == dust.get_shader_parameter(&"drift")
					and fines.get_shader_parameter(&"shafts") == dust.get_shader_parameter(&"shafts")
					and wisps.multimesh.visible_instance_count > 0, "Dust drifted out of the sun shafts")
			var light: Vector3 = dust.get_shader_parameter(&"scattered_light")
			_check(light.is_finite() and light.x > 0.0 and light == fines.get_shader_parameter(&"scattered_light"),
					"Fog and windblown dust disagree on sunlight")
			var landing := Vector2(beams[0].x, beams[0].y)
			if sec == 100.0:
				initial = landing
				morning_light = light
				await _check_close_grains(wisps, beams[0])
			else:
				_check(not light.is_equal_approx(morning_light), "Shaft lighting did not follow the changing sun")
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
	_check(not env.volumetric_fog_enabled and not wisps.visible, "Direct sun in local darkness")
	night.free()
	GameSettings.preferences["reduced"] = true
	await physics_frame
	await physics_frame
	_check(env.volumetric_fog_enabled, "Sun did not return after local darkness lifted")
	_check(not wisps.visible, "Reduced effects should suppress airborne wisps")
	if reduced == null:
		GameSettings.preferences.erase("reduced")
	else:
		GameSettings.preferences["reduced"] = reduced


func _check_enemy_lighting(board: GliderPlayer, wash: Vector3, bed: Vector3) -> void:
	var terrain := trial.terrain
	var sampler := terrain.get_node("EnemyBounce") as Terrain.EnemyLight
	var crawler := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
	var units: Array[SwarmPill] = []
	var lamps: Dictionary[MeshInstance3D, Array] = {}
	for scene: PackedScene in [crawler, crawler, EnemyStreamSpawner.ChargerPillScene,
			EnemyStreamSpawner.LeaperPillScene, EnemyStreamSpawner.MachineGunDroneScene,
			EnemyStreamSpawner.LaserDroneScene, EnemyStreamSpawner.MissileDroneScene]:
		var unit := scene.instantiate() as SwarmPill
		trial.add_child(unit)
		unit.global_position = wash
		unit.configure(terrain, board)
		units.append(unit)
		if unit is CombatDrone:
			var hull := unit.find_child("Rebel_Drone", true, false) as MeshInstance3D
			lamps[hull] = [hull.get_active_material(1), hull.get_active_material(2)]
	sampler._physics_process(0.0)
	var originals: Dictionary[MeshInstance3D, StandardMaterial3D] = {}
	var finishes: Dictionary[StandardMaterial3D, Material] = {}
	for unit in units:
		var receiver := sampler._receivers[unit]
		_check(receiver.light.x > receiver.light.z and not receiver.originals.is_empty(),
				"Missing sandstone light on " + unit.name)
		if unit is CombatDrone:
			# The hull and weapon now share the fleet atlas. Count both
			# receivers, including all six mounted rounds on the missile drone.
			_check(receiver.originals.size() == (8 if unit is MissileDrone else 2),
					"Missing sandstone light on a drone part: " + unit.name)
		for mesh in receiver.originals:
			var source := receiver.originals[mesh]
			var mat := mesh.get_active_material(0) as ShaderMaterial
			_check(mat.shader == Terrain.EnemyLight.FINISH and mat == finishes.get(source, mat),
					"Expected one shared canyon finish per surface")
			_check(mat.get_shader_parameter(&"base_map") == source.albedo_texture and
					mat.get_shader_parameter(&"normal_map") == source.normal_texture and
					mat.get_shader_parameter(&"orm_map") == source.roughness_texture and
					source.roughness_texture == source.metallic_texture, "Enemy texture maps changed")
			originals[mesh] = source
			finishes[source] = mat
	_check(finishes.size() == 5, "Expected three shells, the shared drone atlas and racked missiles")
	for hull in lamps:
		_check(lamps[hull] == [hull.get_active_material(1), hull.get_active_material(2)],
				"Drone lamps or exhaust lost their original material")
	var shaded := units[0]
	var leaper := units[3] as LeaperPill
	shaded.global_position = bed
	leaper.leap_state = LeaperPill.LeapState.LEAP
	leaper.leap_clearance = 12.0
	leaper.global_position = wash + Vector3.UP * leaper.leap_clearance
	for unit: SwarmPill in [shaded, leaper, units[4]]:
		sampler._sample(unit, sampler._receivers[unit])
		_check(sampler._receivers[unit].light.x < sampler._receivers[units[1]].light.x,
				"Shelter and altitude should reduce the sand return on " + unit.name)
	sampler.set_active(false)
	for mesh in originals:
		_check(mesh.get_active_material(0) == originals[mesh], "Enemy kept canyon finish after exit")
	sampler.set_active(true)
	sampler._physics_process(0.0)
	var clock := trial.get_node("../DayNightCycle") as DayNightCycle
	var saved := clock.time_normalized
	clock.time_normalized = 1.5 * clock.get_day_fraction()
	clock._apply_time_visuals()
	sampler._physics_process(0.0)
	_check(sampler._receivers.is_empty(), "Sandstone light persisted at night")
	clock.time_normalized = saved
	clock._apply_time_visuals()
	sampler._physics_process(0.0)
	_check(sampler._receivers.has(shaded), "Enemy light did not return with daylight")
	var count := sampler._receivers.size()
	for unit in units:
		unit.free()
	_check(sampler._receivers.size() == count - units.size(), "Despawned enemy left lighting data behind")


func _check_span_lighting(board: GliderPlayer) -> void:
	var terrain := trial.terrain
	var clock := trial.get_node("../DayNightCycle") as DayNightCycle
	var saved := clock.time_normalized
	var coat := board.get_node("SandAccumulation") as GliderPlayer.GliderSandScript
	var span := terrain.plan.spans[0]
	var bed := Vector3(-span.west, 8.0, span.z)
	var west := span.west - span.length - 10.0
	var wash := Vector3(-west, 8.0, terrain.plan.route_z(west))
	for fraction: float in [0.12, 0.88, 1.02, 1.5]:
		clock.time_normalized = fraction * clock.get_day_fraction()
		clock._apply_time_visuals()
		var light: Basis = terrain._cliff_surface.get_shader_parameter(&"canyon_light")
		_check(light == terrain._surface.get_shader_parameter(&"canyon_light") and
				light == terrain._skyline_material.get_shader_parameter(&"canyon_light") and
				light == terrain._rock_material.get_shader_parameter(&"canyon_light"), "Canyon materials disagree on time of day")
		var bounce := terrain.sample_rider_bounce(wash, GliderPhysics.BASE_HEIGHT)
		var shade := terrain.sample_rider_bounce(bed, GliderPhysics.BASE_HEIGHT)
		if fraction == 0.12:
			_check_enemy_lighting(board, wash, bed)
		coat.update_bounce()
		var actual := terrain.sample_rider_bounce(board.global_position, board.get_smoothed_clearance())
		for mat in [coat._gear[0], coat._motion.jacket, coat._motion.hair, coat._sail[0], coat._sail_motion.material]:
			_check(mat.get_shader_parameter(&"sandstone_bounce") == actual, "Glider and rider lighting disagree")
		if fraction < 1.0:
			_check(light.y.x > light.y.z and (light.z.x > light.y.x) == (fraction < 0.5),
					"Sandstone bounce should favour the sunward opening")
			_check(bounce.x > bounce.y and bounce.y > bounce.z and shade.x < bounce.x and shade.x > 0.0,
					"Rider should lose most of the warm wash light under the span")
			_check(terrain.sample_rider_bounce(wash + Vector3.UP * 16.0, 16.0).x < bounce.x,
					"Rider kept full sand bounce high above the wash")
		else:
			_check(light.y.is_zero_approx() and light.z.is_zero_approx() and
					light.x.is_zero_approx() == (fraction > 1.1), "Expected blue sky fill at twilight and no glow at midnight")
			_check(bounce == Vector4.ZERO and shade == Vector4.ZERO, "Rider glows after sunset")
	clock.time_normalized = saved
	clock._apply_time_visuals()
	coat.update_bounce()
	for kind in Plan.Roof.values():
		var baked := Terrain.SPANS.meshes[kind]
		var original := Terrain.CliffRocks.build_roof(kind).upload(null)
		var arrays := baked.surface_get_arrays(0)
		_check(original.get_faces() == baked.get_faces() and
				original.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] == arrays[Mesh.ARRAY_TEX_UV],
				"Stale roof collision or cavity tones. Rebake profile %d" % kind)
		var transfer: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
		var peaks := [0, 0, 0, 0]
		for i in transfer.size():
			peaks[i % 4] = maxi(peaks[i % 4], transfer[i])
		_check(transfer.size() == 4 * baked.surface_get_array_len(0) and peaks.min() > 64,
				"Missing sky and sandstone transfer on roof %d" % kind)


func _check_crossing_light() -> void:
	const Bridge := Plan.Grade.Bridge
	var bake := Terrain.SPANS
	if bake.crossing_transfer.size() != 2 or bake.crossing_coverage.size() != 2:
		_check(false, "Rebake both orientations of the rideable bridge")
		return
	for bend: float in [-36.0, 36.0]:
		var bridge := Bridge.new(1250.0, 980.0, bend)
		var span := Plan.Span.new(Plan.Roof.BRIDGE, bridge.west, bend, 2.0 * Bridge.HALF_SPAN, 104, Bridge.SOFFIT)
		span.crossing = bridge
		var index := bridge.light_profile()
		var transfer := bake.crossing_transfer[index]
		var raw := bridge.build_mesh()
		if transfer.size() != raw.surface_get_array_len(0) * 4 or bake.crossing_coverage[index].size() != bake.SIDE * bake.SIDE:
			_check(false, "Stale rideable bridge bake %d" % index)
			continue
		var mesh := bridge.build_mesh(transfer)
		var arrays := mesh.surface_get_arrays(0)
		_check(mesh.get_faces() == raw.get_faces() and arrays[Mesh.ARRAY_CUSTOM0] == transfer,
				"Crossing transfer changed the collision surface or lost its vertex order")
		var sky := 0
		var bounce := 0
		for i in mesh.surface_get_array_len(0):
			var vertex: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
			var up: float = arrays[Mesh.ARRAY_NORMAL][i].y
			var at := bridge.west - vertex.x
			if up > 0.95:
				var pair := Vector2(bridge.wash_z(at), bridge.upper_z(at))
				if not pair.is_equal_approx(arrays[Mesh.ARRAY_TEX_UV2][i]):
					_check(false, "Deck sediment channels disagree with the sloping approach")
					break
				sky += transfer[4 * i] - transfer[4 * i + 1] - transfer[4 * i + 2]
			elif up < -0.75 and absf(vertex.x) < 10.0:
				bounce += transfer[4 * i + 1] + transfer[4 * i + 2] - transfer[4 * i]
		_check(sky > 0 and bounce > 0, "Expected sky above the bridge and sand return below it")
		var bed := Vector3(-bridge.west, 0, bend)
		_check(bake.shelter(span, bed) > 0.35 and bake.shelter(span, bed + Vector3.UP * Bridge.DECK) == 0.0
				and bake.shelter(span, bed + Vector3.RIGHT * bake.CROSSING_EXTENT.x) == 0.0,
				"Crossing shade leaked onto the deck or outside the opening")


func _check_passages(board: GliderPlayer) -> void:
	_check_crossing_light()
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
		if span == plan.spans[0]:
			_check_span_lighting(board)
		var shelf := span.kind == Plan.Roof.SHELF
		var roof := terrain.get_node("CanyonSpan_%d" % roundi(span.west)) as MeshInstance3D
		if span.crossing:
			_check(roof.mesh == terrain._crossings[span] and roof.material_override == terrain._surface,
					"Rideable span and collision must share the same deck")
			_check((roof.layers & TerrainManager.GROUND_LIGHT_MASK) != 0, "Cloud shadows stop at the bridge")
			_check(roof.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0] == Terrain.SPANS.crossing_transfer[span.crossing.light_profile()],
					"Rideable span uses the wrong lighting profile")
		else:
			_check(roof.mesh == Terrain.SPANS.meshes[span.kind] and roof.material_override == terrain._cliff_surface,
					"Roof should use the shared bake and the local clock")
		var bed := Vector3(-span.west, 8.0, span.z)
		var shelter := Terrain.SPANS.shelter(span, bed)
		_check(shelter > 0.35 and is_equal_approx(terrain._ground_color(terrain._height_sampler, bed).a, 1.0 - shelter),
				"Roof and wash disagree on exposure")
		_check(Terrain.SPANS.shelter(span, bed + Vector3.RIGHT * (span.length + 1.0)) == 0.0,
				"Roof shadow leaked outside the baked area")
		var west := -board.global_position.x
		_check(absf(west - (span.west - span.length * 0.5 - 100.0)) < 1.0 and
				absf(board.global_position.z - plan.route_z(west, shelf)) < 1.0, "Wrong bridge checkpoint")
		for dz: float in [-4.0, 0.0, 4.0]:
			var at := Vector3(-span.west, 0, span.z + dz)
			at.y = terrain.sample_height(at.x, at.z)
			var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.UP * 200.0, 1)
			var hit := space.intersect_ray(ray)
			_check(not hit.is_empty() and hit.position.y - at.y >= 15.0, "Missing or low roof at %s" % at)
			if span.crossing:
				var top := at + Vector3.UP * (span.crossing.DECK - at.y)
				var down := PhysicsRayQueryParameters3D.create(top + Vector3.UP * 3.0, top - Vector3.UP, 1)
				var deck := space.intersect_ray(down)
				_check(not deck.is_empty() and absf(deck.position.y - top.y) < 0.05, "Missing rideable deck")
				_check(Terrain.SPANS.shelter(span, top) == 0.0, "Underside shade applied on top")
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


# Orthographic projection makes any change in the rock's pixel height a
# geometry change. Alpha also catches holes in the overlapping ground grids.
func _check_lod() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var terrain := trial.terrain
	var view := SubViewport.new()
	view.size = Vector2i(256, 256)
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.set_orthogonal(256.0, 0.1, 3000.0)
	view.add_child(camera)
	var ledge := MeshInstance3D.new()
	var rock := BoxMesh.new()
	rock.size = Vector3(90, 180, 2)
	ledge.mesh = rock
	ledge.material_override = terrain._cliff_surface
	view.add_child(ledge)
	for distance_m: float in [300.0, 360.0, 395.0, 430.0, 470.0]:
		camera.position = Vector3(0, 0, distance_m)
		await RenderingServer.frame_post_draw
		var frame := view.get_texture().get_image()
		var bounds := frame.get_used_rect()
		if distance_m >= 465.0:
			_check(not bounds.has_area(), "Retired cliff is still drawing")
			continue
		_check(absi(bounds.size.y - 180) <= 2 and absi(bounds.size.x - 90) <= 2,
				"Cliff changed size at %d m: %s" % [distance_m, bounds])
		if distance_m == 395.0:
			var covered := 0
			for y in range(88, 168):
				for x in range(88, 168):
					if frame.get_pixel(x, y).a > 0.5:
						covered += 1
			_check(covered > 3000 and covered < 3400, "Expected half coverage at the middle of the cliff fade")
	ledge.free()
	camera.set_orthogonal(1100.0, 0.1, 500.0)
	camera.position = Vector3(-1000, 250, 0)
	camera.rotation.x = -PI * 0.5
	for surface in [terrain._surface, terrain._skyline_material]:
		var ground := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(1152, 1152)
		plane.subdivide_width = 71
		plane.subdivide_depth = 71
		ground.mesh = plane
		ground.material_override = surface
		ground.position = Vector3(-1000, 8, 0)
		view.add_child(ground)
	await RenderingServer.frame_post_draw
	var wash := view.get_texture().get_image()
	for y in range(32, 224):
		for x in 256:
			if wash.get_pixel(x, y).a < 0.99:
				_check(false, "Gap between canyon grids at pixel %s" % Vector2i(x, y))
				view.free()
				return
	for child in view.get_children():
		if child is MeshInstance3D:
			child.free()

	# Clip everything below the riverbed. The background desert must
	# remain visible outside the canyon and disappear under both approaches.
	var dunes := terrain._distant_dunes
	var sand := MeshInstance3D.new()
	sand.mesh = dunes.mesh
	sand.material_override = dunes.material_override
	sand.position.x = -3500.0
	view.add_child(sand)
	camera.set_orthogonal(4608.0, 0.1, 100.0)
	camera.position = Vector3(-3500, 100, 0)
	await RenderingServer.frame_post_draw
	var rim := view.get_texture().get_image()
	for x in [14, 40, 216, 242]:
		_check(rim.get_pixel(x, 128).a < 0.01, "Distant sand protrudes through the canyon wash")
	_check(rim.get_pixel(128, 40).a > 0.99, "Distant sand missing beyond the canyon")
	view.free()


func _check_combat() -> void:
	await _check_lod()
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
