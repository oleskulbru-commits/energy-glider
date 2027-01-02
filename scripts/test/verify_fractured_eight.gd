extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_fractured_eight.gd
## Append -- --drive for the shelf route or -- --drive --fast for the jump route.
const SCENE := preload("res://scenes/test/fractured_combat_test.tscn")
const Run := preload("res://scripts/test/fractured_combat_run.gd")
const Terrain := Run.Terrain
const Board := Run.Board
var trial: Run
var field: Terrain
var board: Board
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
	var limit := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < limit:
		await process_frame
		if trial.loadout.is_open():
			trial.loadout._rifle_button.pressed.emit()
			trial.loadout._start_button.pressed.emit()
		if trial.startup_complete and not trial._loading and field.course_ready():
			await physics_frame
			return true
		OS.delay_msec(3)
	_check(false, "Timed out loading the course")
	return false


class CountedField extends Terrain.LiveField:
	var evaluations := 0

	func _terrain_height(x: float, z: float) -> float:
		evaluations += 1
		return super(x, z)


func _check_probes() -> void:
	var plan := Terrain.Course.new(7241, LevelRun.tower_x_offsets_from_origin().slice(0, 8))
	var sampler := CountedField.new(7241, plan)
	var reference := Terrain.CourseField.new(7241, plan)
	var x := -roundf(plan.crossings[0].center)
	var z := 48.0
	var y := sampler.sample_height(x, z)
	_check(y == reference.sample_height(x, z), "Cached ground differs from generator")
	_check(sampler.sample_height(x, z) == y and sampler.evaluations == 1, "Duplicate terrain evaluation")
	await physics_frame
	_check(sampler.sample_height(x, z) == y and sampler.evaluations == 2, "Stale height across physics ticks")
	# These two doubles share a float32 key. Neither can stand in for the other.
	var near := x + 0.000001
	_check(sampler.sample_height(near, z) == reference.sample_height(near, z) and sampler.evaluations == 3,
		"Rounded a terrain probe")
	var key := Vector2i(floori(x / ChunkBuilder.CHUNK_SIZE), 0)
	var grid := PackedVector3Array()
	grid.resize(4)
	grid.fill(Vector3.UP * 53.0)
	sampler.cliff_grids[key] = grid
	_check(sampler.sample_height(x, z) == 53.0, "Cached height hid a new cliff grid")
	_check(sampler.lip_height(x, z) == sampler.crust_height(z, 53.0, sampler.badlands_weight(x, z)),
		"Lip ignored the streamed grid")
	sampler.cliff_grids.erase(key)
	_check(sampler.sample_height(x, z) == y, "Height retained a retired grid")
	_check(sampler.lip_height(x, z) == reference.lip_height(x, z), "Lip retained a retired grid")
	# Only dune noise is shared across the centre of the wash. The lip
	# and the crossing grade must still use each probe's own coordinates.
	for lateral: float in [-12.1, -6.1, -6.0, -1.2, 0.0, 1.2, 6.0, 6.1, 12.1]:
		_check(sampler.lip_height(-175.0, lateral) == reference.lip_height(-175.0, lateral),
			"Changed approach height at z=%f" % lateral)
	_check(sampler._wash_dunes.size() == 1, "Centre probes did not reuse their dune")
	await physics_frame
	sampler.lip_height(-178.0, 1.2)
	_check(not sampler._wash_dunes.has(-175.0), "Retained dune samples between physics ticks")
	var terrain := Terrain.new()
	terrain.course = plan
	terrain._height_sampler = sampler
	var snapped := terrain.lip_height(x, 0.0)
	var before := sampler.evaluations
	await physics_frame
	_check(terrain.culling_lip(x, 0.0) == snapped and sampler.evaluations == before,
		"Culling repeated the previous ground snap")
	_check(terrain.culling_lip(near, 0.0) == reference.lip_height(near, 0.0) and sampler.evaluations > before,
		"Culling reused a nearby coordinate")
	var old_lip := terrain.lip_height(x, z)
	await physics_frame
	sampler.cliff_grids[key] = grid
	_check(terrain.culling_lip(x, z) != old_lip and terrain.culling_lip(x, z) == terrain.lip_height(x, z),
		"Culling ignored a newly streamed grid")
	var last := floorf((plan.towers[-1].x - 70.0) / ChunkBuilder.CHUNK_SIZE) * ChunkBuilder.CHUNK_SIZE
	for at: float in [x, near, -0.2, 0.5, last, last + 1.8, -175.0]:
		for lateral: float in [0.0, -12.0, -10.0, 11.9, 12.1, 18.0, z]:
			for e: float in [0.25, 1.0, 2.0]:
				var dx := terrain.lip_height(at - e, lateral) - terrain.lip_height(at + e, lateral)
				var dz := terrain.lip_height(at, lateral - e) - terrain.lip_height(at, lateral + e)
				_check(terrain.sample_normal(at, lateral, e) == Vector3(dx, 2.0 * e, dz).normalized(),
					"Changed surface normal at (%f, %f) with step %f" % [at, lateral, e])
	sampler.cliff_grids.erase(key)
	_check(terrain.culling_lip(x, z) == old_lip, "Culling retained a retired grid")
	terrain.free()


func _check_seeds() -> void:
	var offsets := LevelRun.tower_x_offsets_from_origin().slice(0, 8)
	var layouts := {}
	for value in Terrain.Plan.TEST_SEEDS:
		var plan := Terrain.Course.new(value, offsets)
		var heights := Terrain.CourseField.new(value, plan)
		var again := Terrain.Course.new(value, offsets)
		_check_weathering(value)
		layouts[plan.route_z(3020.0)] = true
		_check(plan.towers.size() == 8 and plan.crossings.size() == 7, "Missing part of run")
		for site in plan.sites:
			_check(site.p.is_finite(), "Invalid route site")
		for band in plan.crossings:
			_check(band.ramps.size() >= 4, "Missing launch ramps")
			for ramp in band.ramps:
				_check(ramp.lip.distance_to(ramp.slab.p) < 95.0, "Ramp outside its crossing")
			for fast in [true, false]:
				for delta in range(-740, 741, 13):
					var west := band.center + delta
					var z := plan.route_z(west, fast)
					_check(is_equal_approx(z, again.route_z(west, fast)), "Seed did not replay")
		for tower in plan.towers:
			for dx: float in [-25.0, 0.0, 16.0]:
				var p := Vector3(tower.x + dx, 0, tower.y)
				_check(heights.excavation(p, heights.badlands_weight(p.x, p.z)) == 0.0, "Unsafe tower pad")
		print("Seed ", value, " ramps ", plan.ramps.size(), " gaps ", plan.jump_count(false), "/", plan.jump_count(true))
	_check(layouts.size() == Terrain.Plan.TEST_SEEDS.size(), "Identical layouts")


func _check_weathering(value: int) -> void:
	# The weathered ledges reuse the original mesh's vertices. If the
	# sampling stride ever changes, a carved row must not enter collision.
	var base := Terrain.CourseRocks.Formations.new(value)
	var worn := Terrain.CourseRocks.Weathered.new(value)
	var ground := func(_point: Vector3) -> float: return 0.0
	for i in 2:
		var basis := Basis(Vector3.UP, i * 1.3) * Basis.from_scale(Vector3(9, 10, 6))
		var placement := Transform3D(basis, Vector3(i * 32, 0, -56))
		base.add_site(placement, value + i, i == 1, ground)
		worn.add_site(placement, value + i, i == 1, ground)
	_check(base.contact_faces() == worn.contact_faces(), "Weathering changed rock collision")
	_check(base.silhouette(base._horizon) == worn.silhouette(worn._horizon), "Weathering changed the skyline")


func _check_lighting() -> void:
	var light := Terrain.Slabs.LIGHTING
	_check(field._surface.get_shader_parameter("plate_light") == light.plates, "Plate bake missing")
	_check(field._outcrops.strata.get_shader_parameter("formation_light") == light.formations,
		"Formation bake missing")
	_check(light.plates.size() == 6 and light.plates[0].x > light.plates[3].x
		and light.plates[3].z > light.plates[0].z, "Missing sky or bank bounce at the undercut")
	_check(light.formations.size() == 12 and light.formations[5].w > light.formations[11].w
		and light.formations[4].w > light.formations[1].w, "Flat light on the crown, foot or joints")
	for i in 4:
		var mesh := field._outcrops._model(i)
		_check(mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0] == light.chips[Terrain.CourseRocks.Light.COMBAT + i],
			"Rock %d lost its baked transfer" % i)
	for teeth in [false, true]:
		var points := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT * 2.0, Vector3.RIGHT * 0.3])
		var uv := PackedVector2Array([Vector2(0, -8), Vector2(37, 2), Vector2(0, -4)])
		light.shade_cap(points, uv, 0, 2, Transform3D.IDENTITY, teeth)
		_check(uv[0].x < -0.3 and uv[2].x < 0.0 and uv[2].y == -4.0 and uv[1] == Vector2(37, 2),
			"Missing formation contact or changed rim coordinates")


func _check_receivers(ramp: Terrain.Plan.Ramp) -> void:
	var clock := trial.get_node("../DayNightCycle") as DayNightCycle
	var saved_time := clock.time_normalized
	clock.time_normalized = clock.get_day_fraction() * 0.5
	clock._apply_time_visuals()
	var saved_position := board.global_position
	var saved_yaw := board.get_yaw()
	var coat := board.get_node("SandAccumulation") as GliderPlayer.GliderSandScript
	var sampler := field.get_node("EnemyBounce") as Terrain.EnemyLight
	var axis := ramp.lip.direction_to(ramp.start)
	var p := ramp.lip + axis * 2.0
	var foot := Vector3(p.x, field.sample_height(p.x, p.y), p.y)
	var launch := foot + Vector3.UP * GliderPhysics.BASE_HEIGHT
	board.teleport_to(launch, saved_yaw)
	var light := field.sample_rider_bounce(launch, GliderPhysics.BASE_HEIGHT)
	_check(light.x > 0.0 and coat._bounce == light, "Wrong support plane on a warp to a ramp")
	for mat in coat._bounce_surfaces:
		_check(mat.get_shader_parameter(&"sandstone_bounce") == light, "Rider or rig missed the rim light")
	_check(field.sample_rider_bounce(launch + Vector3.UP * 30.0, 30.0) == Vector4.ZERO,
			"Plate light reached a high jump")
	var over := field.sample_rider_bounce(launch, Terrain.FloorField.CHASM_DEPTH)
	var deep := field.sample_rider_bounce(launch - Vector3.UP * 25.0, 175.0)
	_check(over.x > 0.0 and deep.x < over.x * 0.32, "Rim return failed to fade inside the fissure")

	var units: Array[SwarmPill] = []
	for scene: PackedScene in [preload("res://scenes/enemies/crawler/swarm_pill.tscn"),
			EnemyStreamSpawner.ChargerPillScene, EnemyStreamSpawner.LeaperPillScene,
			EnemyStreamSpawner.MachineGunDroneScene, EnemyStreamSpawner.LaserDroneScene,
			EnemyStreamSpawner.MissileDroneScene]:
		var unit := scene.instantiate() as SwarmPill
		trial.add_child(unit)
		unit.global_position = foot
		unit.configure(field, board)
		units.append(unit)
		sampler._sample(unit, null)
		var receiver: Terrain.EnemyLight.Receiver = sampler._receivers.get(unit)
		_check(receiver != null and not receiver.originals.is_empty(), "No light on " + unit.name)
		if receiver:
			for mesh in receiver.originals:
				_check(mesh.get_instance_shader_parameter(&"sandstone_bounce") == receiver.light,
						"Wrong Wasteland light on " + mesh.name)
			if unit is CombatDrone:
				_check(receiver.light.length() < light.length(), "Drone missed altitude falloff")
	clock.time_normalized += 0.5
	clock._apply_time_visuals()
	coat.update_bounce(true)
	sampler._physics_process(0.0)
	_check(sampler._receivers.is_empty() and coat._bounce == Vector4.ZERO, "Daylight persisted at night")
	for unit in units:
		unit.free()
	clock.time_normalized = saved_time
	clock._apply_time_visuals()
	board.teleport_to(saved_position, saved_yaw)


func _visit(tower: UpgradeTower) -> void:
	var menu := trial.get_node("../UpgradeTowerMenu") as UpgradeTowerMenu
	for i in 220:
		await process_frame
		if menu.is_open() and menu._reels.is_empty():
			break
	_check(menu.is_open() and paused, "No upgrade menu at tower %d" % tower.tower_index)
	if not menu.is_open():
		return
	for slot in trial.upgrades.get_offers(tower.tower_index).size():
		menu._on_card_pressed(slot)
		if menu._selected_slots.size() == menu._pick_limit:
			break
	for i in 240:
		if not menu._rolling_rewards:
			break
		await process_frame
	menu._confirm_and_close(false)
	for i in 120:
		await process_frame
		if not menu.is_open():
			break
	var exit := PlayerRig.in_front_xz(tower.global_position)
	_check(not paused and not menu.is_open(), "Stuck in tower menu")
	_check(Vector2(board.global_position.x, board.global_position.z).distance_to(exit) < 1.0, "Bad departure")
	_check(field.lip_height(exit.x, exit.y) - field.sample_height(exit.x, exit.y) <= Terrain.OPEN_DROP, "Exit into gap")


func _fall() -> void:
	# Find space for the entire board over a real crevasse. A single
	# unsupported ray can still have the nose resting on solid rock.
	trial.enemies.clear_stream()
	trial.enemies.set_physics_process(false)
	var point := Vector3.ZERO
	for x in range(505, 940):
		var clear := true
		for dx in range(-4, 5):
			for dz in range(-2, 3):
				if field.lip_height(-x + dx, dz) - field.sample_height(-x + dx, dz) < 190.0:
					clear = false
					break
			if not clear:
				break
		if clear:
			point = Vector3(-x, field.lip_height(-x, 0.0) + 1.2, 0.0)
			break
	_check(point != Vector3.ZERO, "No deep gap across the first fork")
	var bottom := Vector3(point.x, field.sample_height(point.x, point.z), point.z)
	_check(field.sample_rider_bounce(bottom, 0.0) == Vector4.ZERO, "The buried floor returned daylight")
	board.teleport_to(point, PlayerRig.SPAWN_YAW_WEST)
	for i in 480:
		await physics_frame
		if trial.awaiting_death_choice:
			break
	trial.enemies.set_physics_process(true)
	print("Fall at ", board.global_position, " depth ", board.fall_depth, " m")
	var coat := board.get_node("SandAccumulation") as GliderPlayer.GliderSandScript
	_check(coat._bounce.length() < 0.06, "The glider carried plate light into the depths")
	_check(trial._descent.active and board.fall_depth >= Board.FATAL_DROP and trial.awaiting_death_choice, "Fall did not kill the rider")
	if trial.awaiting_death_choice:
		trial.request_try_again()
	else:
		_press(KEY_R)
	if await _loaded():
		_check(not trial._descent.active and not board.is_run_ended() and board.fall_depth == 0.0, "Fall retry failed")


func _check_routes(index: int) -> void:
	# Stream each fork in full and probe both lines against real collision
	# triangles, including plate fragments owned by neighbouring chunks.
	var band := field.course.crossings[index]
	paused = true
	var eye := Node3D.new()
	field.add_child(eye)
	eye.global_position.x = -band.center + 128.0
	field.set_track_node(eye)
	if await _loaded():
		if index == 1:
			_check_receivers(band.ramps[0])
		for fast in [false, true]:
			var longest := 0
			var span := 0
			var jumps := 0
			for step in range(-625, 626):
				var west := band.center + step
				var z := field.course.route_z(west, fast)
				var depth := field.lip_height(-west, z) - field.sample_height(-west, z)
				if depth > Terrain.OPEN_DROP:
					if span == 0:
						jumps += 1
					span += 1
					longest = maxi(longest, span)
				else:
					span = 0
			print("Crossing ", index + 1, " fast ", fast, " gaps ", jumps, " widest ", longest)
			_check(jumps > 0 and longest <= 24, "Broken route at crossing %d" % (index + 1))
		_check(field._active_chunks.size() <= 56 and field._height_sampler.cliff_grids.size() <= 56, "Unbounded stream")
	field.set_track_node(board)
	eye.queue_free()
	paused = false


func _combat() -> void:
	for level in range(1, 9):
		_press(KEY_1 + level - 1)
		if not await _loaded():
			return
		_check(trial.progress.current_level == level and not board.freeze and trial.is_run_active(), "Incorrect checkpoint")
		_check(trial.enemies._active.is_empty() and trial.enemies._active_drones.is_empty(), "Enemy carryover")
		if level == 1:
			Input.action_press("move_forward")
		for i in 315:
			await physics_frame
		Input.action_release("move_forward")
		# physics_frame runs before the spawner retires last frame's kills.
		# Take a read-only snapshot without advancing the wave.
		var counts := Vector3i.ZERO
		for unit in trial.enemies._active:
			if not is_instance_valid(unit) or unit.is_queued_for_deletion():
				continue
			if unit.is_in_group(&"charger_pill"):
				counts.y += 1
			elif unit.is_in_group(&"leaper_pill"):
				counts.z += 1
			else:
				counts.x += 1
		print("Leg ", level, " at ", board.global_position.round(), " enemies ", counts, " chunks ", field._active_chunks.size())
		_check(not board.is_run_ended() and board.fall_depth == 0.0, "Unsafe spawn")
		_check(counts != Vector3i.ZERO, "No combat on leg %d" % level)
		if level == 1:
			_check(trial.stats.kills_for(&"rifle") > 0, "Rifle did not kill a crawler")
			await _fall()
		else:
			await _check_routes(level - 2)
		if level == 4:
			_press(KEY_L)
			_check(trial.upgrades.owned_weapon_count() == 4, "Missing combat loadout")
		var tower := trial.towers[level - 1]
		if level == 8:
			# Move the stream to the encounter before releasing physics.
			trial._start_at_distance(-tower.position.x - 150.0)
			if not await _loaded():
				return
			for i in 100:
				await physics_frame
			_check(trial.boss.has_living_boss(), "No tower eight boss")
			if trial.boss.has_living_boss():
				trial.boss._living.take_damage(100000)
				await _visit(tower)
			_check(trial.boss.is_defeated(8), "Boss not defeated")
		else:
			trial._start_at_distance(-tower.position.x - 80.0)
			if not await _loaded():
				return
			board.teleport_to(tower.global_position + Vector3(16, 3, 0), PlayerRig.SPAWN_YAW_WEST)
			await _visit(tower)
	_press(KEY_HOME)
	if await _loaded():
		_check(trial.progress.current_level == 1 and not trial.boss.is_defeated(8), "Home failed")


func _drive(fast: bool) -> void:
	# Normal steering, thrust and one jump at the lip. Separate traversal
	# from enemy damage and the shop pause on each tower approach.
	for path in ["TowerVisitController", "BossDirector", "EnemyStreamSpawner", "PlayerRig/GliderHUD"]:
		trial.get_node("../" + path).process_mode = Node.PROCESS_MODE_DISABLED
	for level in range(1, 9):
		_press(KEY_1 + level - 1)
		if not await _loaded():
			return
		var tower := trial.towers[level - 1]
		var jumps := 0
		var last := 0.0
		var off_line := 0.0
		Input.action_press("move_forward")
		for tick in 8000:
			await physics_frame
			var p := board.global_position
			if TowerVisitController.xz_distance(p, tower.global_position) <= TowerVisitController.VISIT_RADIUS_M or board.is_run_ended():
				break
			if tick % 240 == 0:
				if last != 0.0 and absf(p.x - last) < 1.5:
					break
				last = p.x
			off_line = maxf(off_line, absf(p.z - field.course.route_z(-p.x, fast)))
			var aim := atan2(-32.0, field.course.route_z(-p.x + 32.0, fast) - p.z)
			var turn := angle_difference(aim, board.get_yaw()) * 2.65 + board.get_yaw_velocity() * 0.18
			Input.action_press("steer_right", clampf(turn, 0.0, 1.0))
			Input.action_press("steer_left", clampf(-turn, 0.0, 1.0))
			if Input.is_action_pressed("jump"):
				Input.action_release("jump")
			elif board.is_grounded() and field.region_at(p) > 0.5:
				var ahead := p + Vector3(board.velocity.x, 0, board.velocity.z).normalized() * 5.5
				if field.lip_height(ahead.x, ahead.z) - field.sample_height(ahead.x, ahead.z) > Terrain.OPEN_DROP:
					Input.action_press("jump")
					jumps += 1
		for action in ["move_forward", "steer_left", "steer_right", "jump"]:
			Input.action_release(action)
		print("Drive ", level, " fast ", fast, " at ", board.global_position.round(), " jumps ", jumps, " max deviation ", off_line, " depth ", board.fall_depth)
		var distance := TowerVisitController.xz_distance(board.global_position, tower.global_position)
		_check(distance <= TowerVisitController.VISIT_RADIUS_M and not board.is_run_ended(), "Did not reach tower %d" % level)


func _run() -> void:
	await _check_probes()
	var scene := SCENE.instantiate()
	root.add_child(scene)
	current_scene = scene
	trial = scene.get_node("SubViewport/Course/EonDirector")
	trial.enemies._rng.seed = 450
	field = trial.terrain
	board = trial._rig.get_glider() as Board
	_check_seeds()
	if await _loaded():
		_check_lighting()
		if "--drive" in OS.get_cmdline_user_args():
			await _drive("--fast" in OS.get_cmdline_user_args())
		else:
			await _combat()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Eight-tower Fractured Wasteland passed.")
	quit(1 if failed else 0)
