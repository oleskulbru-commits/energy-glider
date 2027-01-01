extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_dune_lighting.gd
const SCENE := preload("res://scenes/test/dunes_combat_test.tscn")
const Trial := preload("res://scripts/test/dunes_combat_run.gd")
const Grid := Trial.Dunes.DuneLight.Grid
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _check_seam(field: DuneHeight, column: int) -> void:
	var left := ChunkBuilder.build(field, column - 1, 0)
	var right := ChunkBuilder.build(field, column, 0)
	var a := Grid.new()
	var b := Grid.new()
	a.bake(left, field)
	b.bake(right, field)
	var n: int = left.verts_per_side
	var m: int = right.verts_per_side
	_check(n != m, "Expected a change in render density")
	var west: PackedByteArray = left.mesh_arrays[Mesh.ARRAY_CUSTOM0]
	var east: PackedByteArray = right.mesh_arrays[Mesh.ARRAY_CUSTOM0]
	for row in Grid.SIDE:
		var p := Vector2(0, row * Grid.STEP)
		var probe := b.sample(p)
		var i := (row * (n - 1) / (Grid.SIDE - 1) + 1) * n - 1
		var j := row * (m - 1) / (Grid.SIDE - 1) * m
		_check(left.mesh_arrays[Mesh.ARRAY_NORMAL][i].is_equal_approx(right.mesh_arrays[Mesh.ARRAY_NORMAL][j]),
				"Split ground normal at density change in column %d" % column)
		_check(a.sample(p + Vector2.RIGHT * ChunkBuilder.CHUNK_SIZE).is_equal_approx(probe),
				"Split actor light across column %d" % column)
		_check(west.decode_u32(4 * i) == east.decode_u32(4 * j)
				and east.decode_u32(4 * j) == probe.to_abgr32(), "Packed ground light disagrees at seam")


func _check_receivers(trial: Trial) -> void:
	var board := trial._get_glider()
	var terrain := trial._terrain as Trial.Dunes
	var sampler := terrain.get_node("EnemyBounce") as Trial.Dunes.EnemyLight
	var clock := trial.get_node("../DayNightCycle") as DayNightCycle
	var coat := board.get_node("SandAccumulation") as GliderPlayer.GliderSandScript
	clock.time_normalized = clock.get_day_fraction() * 0.5
	clock._apply_time_visuals()
	var pose := board.global_position
	terrain.set_surface_preview(2)
	var red := terrain.sample_rider_bounce(pose, 0.0)
	terrain.set_surface_preview(1)
	var pale := terrain.sample_rider_bounce(pose, 0.0)
	_check(red.x > red.z and pale.y > red.y, "Clean drifts should return paler light")
	terrain.set_surface_preview(0)
	coat.update_bounce(true)
	var light := terrain.sample_rider_bounce(pose, board.get_bounce_clearance(true))
	for mat in coat._bounce_surfaces:
		_check(mat.get_shader_parameter(&"sandstone_bounce") == light, "Rider or sail missed sand bounce")
	_check(terrain._surface.get_shader_parameter(&"dune_light") == terrain._shale.get_shader_parameter(&"dune_light"),
			"Shale and sand use different light")
	var units: Array[SwarmPill] = []
	pose.y = terrain.sample_height(pose.x, pose.z)
	for scene: PackedScene in [preload("res://scenes/enemies/crawler/swarm_pill.tscn"),
			EnemyStreamSpawner.ChargerPillScene, EnemyStreamSpawner.LeaperPillScene,
			EnemyStreamSpawner.MachineGunDroneScene, EnemyStreamSpawner.LaserDroneScene,
			EnemyStreamSpawner.MissileDroneScene]:
		var unit := scene.instantiate() as SwarmPill
		trial.add_child(unit)
		unit.global_position = pose
		unit.configure(terrain, board)
		units.append(unit)
	sampler._physics_process(0.0)
	for unit in units:
		var receiver: Trial.Dunes.EnemyLight.Receiver = sampler._receivers.get(unit)
		_check(receiver != null and not receiver.originals.is_empty(), "No light on " + unit.name)
		if receiver:
			_check(receiver.light.x > 0.0 and (receiver.light.x < light.x) == (unit is CombatDrone),
					"Wrong height fade for " + unit.name)
			for part in receiver.originals:
				_check(part.get_instance_shader_parameter(&"sandstone_bounce") == receiver.light,
						"Missing light on " + part.name)
	clock.time_normalized += 0.5
	clock._apply_time_visuals()
	coat.update_bounce(true)
	sampler._physics_process(0.0)
	_check(coat._bounce == Vector4.ZERO and sampler._receivers.is_empty(), "Dune light persisted at night")
	for unit in units:
		unit.free()


func _run() -> void:
	var field := DuneHeight.new(7241, LevelRunGenerator.generate(7241))
	_check_seam(field, -20)
	_check_seam(field, -35)
	var game := SCENE.instantiate()
	root.add_child(game)
	current_scene = game
	var trial := game.get_node("SubViewport/Course/EonDirector") as Trial
	for frame in 6000:
		await process_frame
		if trial.loadout.is_open():
			trial.loadout._rifle_button.pressed.emit()
			trial.loadout._start_button.pressed.emit()
		if trial.startup_complete and not trial._loading and not paused:
			break
		OS.delay_msec(3)
	if trial.startup_complete:
		_check_receivers(trial)
	else:
		_check(false, "Timed out loading Dunes")
	_check(await preload("res://scripts/test/audio_teardown.gd").new().unload_scene(self), "Dunes teardown")
	if not failed:
		print("Dune lighting verification passed.")
	quit(int(failed))
