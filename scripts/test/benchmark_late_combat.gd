extends SceneTree

## godot --fixed-fps 60 --disable-vsync --script res://scripts/test/benchmark_late_combat.gd
## Add --headless for CPU only. Wall time includes physics, combat, HUD and
## streaming. Run with the same renderer and window size for comparisons.
## For a longer run past the first laser drone, append -- --sustained.
## Omit --fixed-fps 60 to measure with the normal simulation clock.
const RunRandom := preload("res://scripts/game/run_random.gd")
const WORLD := preload("res://scenes/main.tscn")
const START_X := -10210.0
const WARMUP := 210
const FRAMES := 600
const SUSTAINED_FRAMES := 3300


class TestTerrain extends TerrainManager:
	func _apply_session_seed() -> void:
		world_seed = 3353798674

	# Skip loading home. Normal streaming starts at the rig.
	func _request_initial_chunks() -> void:
		pass


class TestRig extends PlayerRig:
	func _setup_west_start_pose() -> void:
		var pos := Vector3(START_X, _terrain_manager.sample_height(START_X, 15.0) + 0.85, 15.0)
		_glider.teleport_to(pos, SPAWN_YAW_WEST)
		_glider.velocity = Vector3.LEFT * 22.0
		snap_camera_now()

	func capture_look_mouse() -> void:
		pass


var _shots := 0
var _enemies := 0


func _seed_bullet(bullet: RifleBullet, _speed: float) -> void:
	_shots += 1
	bullet._rng.seed = 5600 + _shots


func _seed_enemy(enemy: Node) -> void:
	if enemy is SwarmPill:
		_enemies += 1
		enemy.ready.connect(_seed_unit.bind(enemy, _enemies), CONNECT_ONE_SHOT)


func _seed_unit(enemy: SwarmPill, index: int) -> void:
	enemy._rng.seed = 8900 + index
	if enemy is LeaperPill:
		enemy._jump_range_m = enemy._rng.randf_range(LeaperPill.LEAP_RANGE_MIN_M, LeaperPill.LEAP_RANGE_MAX_M)
		enemy._leap_sec = LeaperPill.leap_sec_for_range(enemy._jump_range_m)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	seed(51927)
	RunRandom.reseed(51927)
	# Avoid writing the weapon history to the player's settings.
	GameSettings.save_path = "user://benchmark_late_combat.cfg"
	GameSettings.preferences.clear()
	var main := WORLD.instantiate()
	var view := main.get_node("SubViewport") as SubViewport
	var world := view.get_node("GameWorld")
	var terrain := world.get_node("TerrainManager") as TerrainManager
	var material := terrain.sand_material
	terrain.set_script(TestTerrain)
	terrain.sand_material = material
	terrain.track_node_path = ^"../PlayerRig/Glider"
	var rig := world.get_node("PlayerRig") as PlayerRig
	rig.set_script(TestRig)
	rig.terrain_manager_path = ^"../TerrainManager"
	world.get_node("WeaponSelectMenu").staging = true
	world.get_node("TowerVisitController").set_process(false)
	var spawner := world.get_node("EnemyStreamSpawner") as EnemyStreamSpawner
	var director := world.get_node("EonDirector") as EonDirector
	var state := world.get_node("RunUpgradeState") as RunUpgradeState
	var stats := world.get_node("RunDamageStats") as RunDamageStats
	root.add_child(main)
	current_scene = main
	paused = true
	await process_frame
	var start := Time.get_ticks_usec()
	while not director.startup_complete or terrain._active_chunks.size() < (2 * TerrainManager.LOAD_RADIUS + 1) ** 2:
		OS.delay_msec(5)
		await process_frame
		if Time.get_ticks_usec() - start > 45000000:
			push_error("Loading timed out")
			quit(1)
			return
	var glider := rig.get_glider()
	print("PERF loading %.0f ms, x=%.1f viewport=%s" % [
		(Time.get_ticks_usec() - start) * 0.001, glider.global_position.x, view.size])
	var families := [&"rifle", &"tesla", &"rocket", &"laser"]
	for family in families:
		state.grant_weapon(family)
	state.extra_projectiles = 3
	state.bounce_count = 3
	state.attack_speed_reduction = 0.50
	state.range_bonus = 0.5
	state.damage_bonus = 0.5
	state.combat_bonus.activate(&"chain_reaction", 2)
	state.combat_bonus.activate(&"overdrive", 1)
	rig.get_node("PlayerHealth").invulnerable = true
	for child in rig.get_children():
		if child is AutoRifle or child is AutoLaser or child is AutoTesla:
			child._rng.seed = 100 + child.get_index()
	rig.get_node("AutoRifle").fired.connect(_seed_bullet)
	spawner.child_entered_tree.connect(_seed_enemy)
	director._on_eon_collected()
	spawner._rng.seed = 501
	spawner._grace_left = 0.0
	# Refill defeated units faster to keep all four weapons busy under load.
	spawner.spawn_interval_sec = 0.1
	Input.action_press("move_forward")
	paused = false
	var frames: Array[float] = []
	var multi_kills: Array[float] = []
	var streaming: Array[float] = []
	var clear: Array[float] = []
	var calls: Array[float] = []
	var enemies := 0
	var peak_nodes := 0
	var rendered := DisplayServer.get_name() != "headless"
	var sustained := OS.get_cmdline_user_args().has("--sustained")
	var frame_count := SUSTAINED_FRAMES if sustained else FRAMES
	var previous_kills := 0
	var last := Time.get_ticks_usec()
	for frame in WARMUP + frame_count:
		await process_frame
		var now := Time.get_ticks_usec()
		var elapsed := (now - last) * 0.001
		last = now
		if sustained:
			var kills := 0
			for family in families:
				kills += stats.kills_for(family)
			if frame >= WARMUP and kills - previous_kills >= 3:
				multi_kills.append(elapsed)
			previous_kills = kills
		if frame < WARMUP:
			continue
		frames.append(elapsed)
		if terrain._pending_chunks.is_empty() and terrain._collision_pending.is_empty():
			clear.append(elapsed)
		else:
			streaming.append(elapsed)
		peak_nodes = maxi(peak_nodes, get_node_count())
		enemies = maxi(enemies, get_node_count_in_group("swarm_pill"))
		if rendered:
			calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_report("all", frames)
	_report("streaming", streaming)
	_report("clear", clear)
	_report("draws", calls)
	if sustained:
		_report("3+ kills", multi_kills)
		for budget_ms in [1000.0 / 60.0, 1000.0 / 30.0, 50.0, 100.0]:
			var missed := 0
			for ms in frames:
				if ms > budget_ms:
					missed += 1
			print("PERF over %.2f ms = %d/%d" % [budget_ms, missed, frame_count])
	print("PERF x=%.1f peak enemies=%d nodes=%d damage=%s kills=%s" % [
		glider.global_position.x, enemies, peak_nodes, stats._damage, stats._kills])
	var failed := glider.global_position.x >= START_X - 200.0 or enemies < 5 or streaming.is_empty()
	for family in families:
		if stats.damage_for(family) <= 0:
			push_error("No damage from %s" % family)
			failed = true
	Input.action_release("move_forward")
	paused = true
	terrain.set_process(false)
	while terrain._pending_chunks.size() > terrain._mesh_ready_queue.size():
		OS.delay_msec(5)
		await process_frame
	current_scene = null
	main.queue_free()
	await process_frame
	await process_frame
	quit(int(failed))


func _report(label: String, values: Array[float]) -> void:
	if values.is_empty():
		return
	values.sort()
	var n := values.size()
	print("PERF %s n=%d mean=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f" % [
		label, n, values.reduce(func(a, b): return a + b) / n, values[n / 2],
		values[n * 95 / 100], values[n * 99 / 100], values[-1]])
