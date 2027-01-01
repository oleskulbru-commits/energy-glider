extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_salt_flats_combat.gd
const SCENE := preload("res://scenes/test/salt_flats_combat_test.tscn")
const Trial := preload("res://scripts/test/salt_flats_combat_run.gd")
const Terrain := Trial.Terrain
const Dunes := preload("res://scripts/test/dunes_combat_terrain.gd")
const Plan := Terrain.Plan
const Spec := Plan.Route.Spec
var trial: Trial
var failed := false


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
	var exit := PlayerRig.in_front_xz(tower.global_position)
	_check(Vector2(board.global_position.x, board.global_position.z).distance_to(exit) < 1.0,
			"Tower did not release the glider on its west side")


func _check_combat() -> void:
	var rig := trial.get_node("../PlayerRig") as PlayerRig
	var board := rig.get_glider()
	var health := rig.get_node("PlayerHealth") as PlayerHealth
	var hud := rig.get_node("GliderHUD") as GliderHUD
	for level in range(1, 9):
		_press(KEY_1 + level - 1)
		if not await _loaded():
			break
		_check(trial.towers.size() == 8 and trial.progress.current_level == level, "Wrong tower at %d" % level)
		_check(trial.is_run_active() and not board.freeze and not board.is_run_ended(), "Inactive glider")
		_check(trial.enemies._active.is_empty() and trial.enemies._active_drones.is_empty(), "Enemy carryover")
		_check_stream(board)
		if level == 8:
			_check_enemy_light(board)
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
			_check(trial.boss.is_defeated(8) and hud._readouts._title == "SALT FLATS COMPLETE",
					"Tower 8 completion failed")


func _check_sand(terrain: Terrain, offset: float) -> void:
	var surface := terrain._surface
	var edges: Vector4 = surface.get_shader_parameter("region_edges")
	var fade: float = surface.get_shader_parameter("region_fade")
	_check(edges.is_equal_approx(terrain.plan.edges + Vector4.ONE * offset), "Salt shading left the route")
	var previous := offset
	for i in 4:
		_check(fade > 0.0 and 2.0 * fade < edges[i] - previous, "Overlapping salt regions")
		previous = edges[i]
	_check(edges.w + fade < offset - terrain.plan.towers[-1].x, "Dead Sea sand fade extends past the final tower")
	var dunes := Terrain.DuneSurface.new(terrain.sand_material, terrain.world_seed)
	for key in ["sand", "ripples", "roughness_map", "occlusion", "sand_tint", "sand_scale",
			"normal_strength", "sand_noise", "wind_offset", "rover_tint", "bedrock", "bedrock_surface"]:
		var value: Variant = surface.get_shader_parameter(key)
		_check(value != null and value == dunes.material.get_shader_parameter(key), "Salt sand differs on " + key)


func _check_sand_routes() -> void:
	# The same biome can occur twice, shifted by a different number of chunks.
	var route := Plan.Route.build(7241, [
		Spec.new(Spec.Biome.DUNES, 1),
		Spec.new(Spec.Biome.SALT_FLATS, 1),
		Spec.new(Spec.Biome.CANYONS, 2),
		Spec.new(Spec.Biome.SALT_FLATS, 5),
	])
	_check(route.size() == 4, "Could not build the repeated Salt Flats route")
	var start := 0.0
	for visit in route:
		var finish := Terrain.Band.boundary_after(visit)
		if visit.biome == Spec.Biome.SALT_FLATS:
			var terrain := Terrain.new()
			terrain.campaign_band = Terrain.Band.new(visit, start, finish)
			terrain.world_stretch = terrain.campaign_band.layout
			terrain.sand_material = trial.terrain.sand_material
			terrain.world_seed = 7241
			terrain._prewarm_height_cache()
			terrain._request_initial_chunks()
			_check_sand(terrain, start)
			terrain.free()
		start = finish


func _check_plans() -> void:
	var offsets := LevelRun.tower_x_offsets_from_origin().slice(0, 8)
	var layouts := {}
	for value in Plan.TEST_SEEDS:
		var plan := Plan.new(value, offsets)
		var replay := Plan.new(value, offsets)
		var field := Terrain.CourseField.new(value, plan)
		# On dry ground beyond the shoreline, the basin datum is the only
		# difference from the original Dunes profile on either side.
		var dunes := Dunes.Banks.new(value, value)
		for z: float in [-512.0, 512.0]:
			var samples := 0
			for west in range(1024, int(plan.edges.w), 128):
				if field._basin(-west, z) < 1.3:
					continue
				var expected := Terrain.Field.FLOOR_M + dunes.sample_height(-west, z)
				_check(is_equal_approx(field.sample_height(-west, z), expected),
						"Dry shore differs from Dunes at %s on seed %s" % [Vector2(-west, z), value])
				samples += 1
			_check(samples > 0, "No dry dune samples on bank %s" % z)
		layouts[plan.ramps[0].site] = true
		_check(plan.rocks == replay.rocks and plan.rocks.size() > 75, "Unstable or empty island placement")
		_check(plan.ramps.size() == 6 and plan.works.size() >= 18, "Missing waterworks")
		for i in plan.ramps.size():
			var ramp := plan.ramps[i]
			_check(ramp.site == replay.ramps[i].site and ramp.uphill == replay.ramps[i].uphill, "Jump changed on replay")
			var p := ramp.site
			_check(is_equal_approx(field.sample_height(p.x, p.y), Terrain.Field.FLOOR_M), "Uneven ramp base")
		for site in plan.rocks:
			_check(plan.clear_for_rock(Vector2(site[0], site[1]), site[3], site[2]), "Obstructed approach")
		for i in offsets.size():
			_check(plan.towers[i] == Vector2(offsets[i], 0.0), "Tower outside campaign layout")
			for dx in [-20.0, 0.0, 20.0]:
				var x: float = offsets[i] + dx
				var p := Vector3(x, field.sample_height(x, 0.0), 0.0)
				_check(is_equal_approx(p.y, Terrain.Field.FLOOR_M), "Uneven tower pad")
				_check(field.surface_at(p, field.deposits(x, 0)).x < 0.4, "Wet tower pad")
		var wet := 0
		var peak := 0.0
		var grade := 0.0
		var last := field.sample_height(-560, 0)
		for west in range(564, roundi(-offsets[-1]), 4):
			var p := Vector3(-west, field.sample_height(-west, 0), 0)
			grade = maxf(grade, absf(last - p.y) / 4.0)
			last = p.y
			if west > plan.edges.x and west < plan.edges.y:
				if field.surface_at(p, field.deposits(p.x, 0)).x > 0.60:
					wet += 4
			if west > plan.edges.z and west < plan.edges.w:
				peak = maxf(peak, field.sample_height(p.x, 168))
			if west > -offsets[-1] - 750.0 and west < -offsets[-1] - 85.0:
				_check(field.surface_at(p, field.deposits(p.x, 0)).x > 0.65, "Broken Dead Sea mirror")
		for i in 36:
			var point := plan.arena + Vector2.from_angle(TAU * i / 36.0) * 240.0
			_check(not plan.clear_for_rock(point, 1.0) and absf(field.sample_height(point.x, point.y) - 8) < 0.6,
					"Uneven boss arena at %s" % point)
		_check(grade < 0.17 and wet > 450 and peak > 15.0, "Missing crossing, pools or shelves")
		print("Seed ", value, "   islands ", plan.rocks.size(), "   pools (m) ", wet, "   peak ", peak, "   grade ", grade)
	_check(layouts.size() == Plan.TEST_SEEDS.size(), "Repeated seed layouts")


func _check_stream(board: GliderPlayer) -> void:
	var terrain := trial.terrain
	_check_sand(terrain, 0.0)
	# Even from the shore, the remote tower needs its Dead Sea return.
	var last := trial.towers[-1].get_node("OutpostVisual") as UpgradeTower.OutpostVisual
	var sea := last.ground_light
	_check(sea.w > 0.9 and sea.z > sea.y and sea.y > sea.x, "Dead Sea tower lost its cool light")
	var p := board.global_position
	var coat := board.get_node("SandAccumulation") as GliderPlayer.GliderSandScript
	coat.update_bounce(true)
	var light := terrain.sample_rider_bounce(p, board.get_bounce_clearance(true))
	_check(light.x > 0.0 and coat._bounce == light, "Missing lake-bed light at %s" % p)
	for mat in coat._bounce_surfaces:
		_check(mat.get_shader_parameter(&"sandstone_bounce") == light, "Wrong rider or rig light at %s" % p)
	if trial.progress.current_level == 1:
		_check(light.x > light.z, "Sand on the approach should return warm light")
	var airborne := terrain.sample_rider_bounce(p + Vector3.UP * 8, 8.0)
	_check(airborne.x > 0.0 and airborne.x < light.x
			and terrain.sample_rider_bounce(p + Vector3.UP * 25, 25.0) == Vector4.ZERO,
			"Lake-bed light must fade during a jump")
	for finish in [terrain._rock_material, terrain._enamel]:
		if finish:
			for key in [&"region_edges", &"region_fade", &"region_order", &"works_sky", &"works_salt",
					&"bed_tints", &"salt_tints"]:
				_check(finish.get_shader_parameter(key) == terrain._surface.get_shader_parameter(key),
						"Salt materials disagree on %s" % key)
	var field := terrain._height_sampler as Terrain.CourseField
	_check(terrain._active_chunks.size() == 49 and terrain.course_ready(), "Wrong streamed area")
	for key in field.cliff_grids:
		_check(terrain._active_chunks.has(key), "Unloaded lake grid retained")
	var at := terrain._world_to_chunk(board.global_position)
	var here := field.cliff_grids[at]
	var west := field.cliff_grids[at + Vector2i.LEFT]
	var n := ChunkBuilder.RENDER_VERTS_NEAR
	for row in n:
		_check(here[n * row] == west[n * (row + 1) - 1], "Crack at streamed boundary")
	if trial.progress.current_level == 8:
		_check(light.z > light.x, "Missing cool Dead Sea bounce")
		_check(terrain.surface_at(board.global_position).x > 0.8, "Dry Dead Sea checkpoint")
		if DisplayServer.get_name() != "headless":
			var mirror := trial.get_node("../BrineSky") as Trial.BrineSky
			mirror._process(0.0)
			_check(mirror.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "No Dead Sea reflection")


func _check_enemy_light(board: GliderPlayer) -> void:
	var terrain := trial.terrain
	var sampler := terrain.get_node("EnemyBounce") as Terrain.EnemyLight
	var foot := board.global_position
	foot.y = terrain.sample_height(foot.x, foot.z)
	var light := terrain.sample_rider_bounce(foot, 0.0)
	var units: Array[SwarmPill] = []
	for scene: PackedScene in [preload("res://scenes/enemies/crawler/swarm_pill.tscn"),
			EnemyStreamSpawner.ChargerPillScene, EnemyStreamSpawner.LeaperPillScene,
			EnemyStreamSpawner.MachineGunDroneScene, EnemyStreamSpawner.LaserDroneScene,
			EnemyStreamSpawner.MissileDroneScene]:
		var unit := scene.instantiate() as SwarmPill
		trial.add_child(unit)
		unit.global_position = foot
		unit.configure(terrain, board)
		units.append(unit)
	sampler._physics_process(0.0)
	for unit in units:
		var receiver: Terrain.EnemyLight.Receiver = sampler._receivers.get(unit)
		_check(receiver != null and not receiver.originals.is_empty(), "No brine light on " + unit.name)
		if receiver:
			var height := unit.global_position.y - unit._ground_height if unit is CombatDrone else 0.0
			_check(receiver.light == terrain.sample_rider_bounce(unit.global_position, height)
					and (receiver.light.z < light.z) == (unit is CombatDrone), "Wrong falloff on " + unit.name)
			for mesh in receiver.originals:
				_check(mesh.get_instance_shader_parameter(&"sandstone_bounce") == receiver.light,
						"Missing brine light on " + mesh.name)
	var clock := trial.get_node("../DayNightCycle") as DayNightCycle
	var saved := clock.time_normalized
	clock.time_normalized = 0.5 + clock.get_day_fraction() * 0.5
	clock._apply_time_visuals()
	var coat := board.get_node("SandAccumulation") as GliderPlayer.GliderSandScript
	coat.update_bounce(true)
	sampler._physics_process(0.0)
	_check(sampler._receivers.is_empty() and coat._bounce == Vector4.ZERO, "Brine still lighting actors at night")
	for unit in units:
		unit.free()
	clock.time_normalized = saved
	clock._apply_time_visuals()
	coat.update_bounce(true)


func _ride_jump(index: int) -> void:
	_press(KEY_J)
	if not await _loaded():
		return
	var ramp := trial.terrain.plan.ramps[index]
	var board := trial._get_glider() as Trial.Board
	var approach := ramp.approach()
	_check(Vector2(board.global_position.x, board.global_position.z).distance_to(Vector2(approach.x, approach.z)) < 1.0,
			"Wrong ramp checkpoint")
	var support := false
	var airborne := false
	var distance := 0.0
	Input.action_press("move_forward")
	for tick in 480:
		await physics_frame
		var p := board.global_position
		var along := (p - ramp.crest()).dot(ramp.uphill)
		if not support and board.over_walkway() and along > -ramp.run * 0.5:
			var space := board.get_world_3d().direct_space_state
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 3.0, 1))
			_check(not hit.is_empty() and absf(hit.position.y - board._get_ground_y(p.x, p.z)) < 0.02,
					"Ramp collision and board support differ")
			support = true
		if support and board.is_gliding():
			airborne = true
		elif airborne and board.is_grounded():
			distance = along
			break
	Input.action_release("move_forward")
	print("Ramp ", index, " at ", ramp.site, "   landing beyond lip (m) ", distance)
	_check(distance > ramp.deck + 10.0, "Failed ramp ride %d" % index)


func _drive() -> void:
	# Isolate continuous streaming and collision from encounters and shops.
	for system in ["TowerVisitController", "BossDirector", "EnemyStreamSpawner", "PlayerRig/GliderHUD"]:
		trial.get_node("../" + system).process_mode = Node.PROCESS_MODE_DISABLED
	var board := trial._get_glider()
	var terrain := trial.terrain
	var peak := 0
	Input.action_press("move_forward")
	Input.action_press("boost")
	for tick in 50000:
		await physics_frame
		var p := board.global_position
		var chunk := terrain._active_chunks.get(terrain._world_to_chunk(p)) as Node3D
		if not chunk or chunk.get_meta("collision_pending") or p.y < terrain.sample_height(p.x, p.z):
			_check(false, "Lost ground under glider at %s" % p)
			break
		peak = maxi(peak, terrain._active_chunks.size())
		if p.x <= terrain.plan.towers[-1].x:
			break
		# Pass beside each tower on the clear strip along the centreline.
		var aim := atan2(-46.0, 35.0 - p.z)
		var turn := angle_difference(aim, board.get_yaw()) * 2.65 + board.get_yaw_velocity() * 0.18
		Input.action_press("steer_right", clampf(turn, 0.0, 1.0))
		Input.action_press("steer_left", clampf(-turn, 0.0, 1.0))
	for action in ["move_forward", "boost", "steer_left", "steer_right"]:
		Input.action_release(action)
	print("Crossing finish ", board.global_position, "   peak chunks ", peak)
	_check(board.global_position.x <= terrain.plan.towers[-1].x and peak <= 49, "Continuous crossing failed")


func _check_seed_switches() -> void:
	_press(KEY_T)
	for next in range(1, Plan.TEST_SEEDS.size()):
		_press(KEY_N)
		for tick in 300:
			await process_frame
			if current_scene and not is_instance_valid(trial):
				break
		if not current_scene or is_instance_valid(trial):
			_check(false, "Seed switch timed out")
			return
		trial = current_scene.get_node("SubViewport/Course/EonDirector")
		if not await _loaded():
			return
		_check(trial.terrain.world_seed == Plan.TEST_SEEDS[next] and trial._light == 1, "Seed or light switch failed")
		_check(trial.progress.current_level == 8, "Lost checkpoint after seed switch")
		_check_stream(trial._get_glider())
		print("Dead Sea checkpoint loaded on seed ", trial.terrain.world_seed)


func _run() -> void:
	var scene := SCENE.instantiate()
	root.add_child(scene)
	current_scene = scene
	trial = scene.get_node("SubViewport/Course/EonDirector")
	trial.enemies._rng.seed = 450
	_check_plans()
	_check_sand_routes()
	if await _loaded():
		_press(KEY_PAGEUP)
		if await _loaded():
			_check(absf(trial._get_glider().global_position.x) < 1.0, "Missing approach checkpoint")
		if "--drive" in OS.get_cmdline_user_args():
			await _drive()
		else:
			for i in 6:
				await _ride_jump(i)
			await _check_combat()
			await _check_seed_switches()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Salt Flats combat verification passed.")
	quit(1 if failed else 0)
