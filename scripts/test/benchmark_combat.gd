extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/benchmark_combat.gd
## Wall time for synchronous combat work only. Excludes setup, rendering and frame cleanup.
const RunRandom := preload("res://scripts/game/run_random.gd")
const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const SAMPLES := 11
const ORIGIN := Vector3(0, 1.5, 0)
const WEAPON := UpgradeCatalog.FAMILY_RIFLE

var _world: Node3D
var _stats: RunDamageStats
var _state: RunUpgradeState
var _failed := false


class FixedLaser extends AutoLaser:
	func _muzzle_origin() -> Vector3:
		return ORIGIN

	func _facing_xz() -> Vector3:
		return Vector3.LEFT


func _initialize() -> void:
	call_deferred("_run")


func _create_world() -> void:
	_world = Node3D.new()
	root.add_child(_world)
	current_scene = _world
	_world.add_child(DebrisBudget.new())
	_stats = RunDamageStats.new()
	_world.add_child(_stats)
	_state = RunUpgradeState.new()
	_world.add_child(_state)
	var camera := Camera3D.new()
	_world.add_child(camera)
	camera.position = Vector3(0, 5, 3)
	camera.look_at(Vector3(-16, 0, 0))


func _clear_world() -> void:
	current_scene = null
	_world.free()


func _pack(count: int) -> Array[SwarmPill]:
	var units: Array[SwarmPill] = []
	for i in count:
		var crawler := CRAWLER.instantiate() as SwarmPill
		crawler.position = Vector3(-12 - 1.9 * floori(i / 8.0), 0, 1.9 * (i % 8 - 3.5))
		_world.add_child(crawler)
		crawler.process_mode = Node.PROCESS_MODE_DISABLED
		crawler._hp = 10
		units.append(crawler)
	return units


func _report(label: String, times: Array, detail := "") -> void:
	times.sort()
	print("PERF %s median %.3f ms (n=%d) %s" % [
		label, times[times.size() >> 1] / 1000.0, times.size(), detail
	])


func _kills(count: int, chain: bool, sustained := false) -> void:
	var times := []
	var detail := ""
	for i in SAMPLES + 1:
		if not sustained or i == 0:
			_create_world()
			if chain:
				_state.combat_bonus.activate(&"chain_reaction", 2)
		_stats.reset()
		var units := _pack(count)
		var before := get_node_count()
		var start := Time.get_ticks_usec()
		if chain:
			units[0].take_damage(30, Vector3.LEFT, false, 0.0, WEAPON)
		else:
			for unit in units:
				unit.take_damage(30, Vector3.LEFT, false, 0.0, WEAPON)
		var elapsed := Time.get_ticks_usec() - start
		if i > 0:
			times.append(elapsed)
		if _stats.kills_for(WEAPON) != count or _stats.damage_for(WEAPON) != count * 10:
			push_error("Damage or kill count changed for %d enemies" % count)
			_failed = true
		detail = "kills=%d new_nodes=%d" % [_stats.kills_for(WEAPON), get_node_count() - before]
		if sustained:
			# Let short effects finish, leaving any re-usable resources in the same world.
			await create_timer(1.1).timeout
		if not sustained or i == SAMPLES:
			_clear_world()
		await process_frame
	var kind := "chain" if chain else "direct"
	_report("%d %s%s" % [count, kind, " repeated" if sustained else ""], times, detail)


func _targeting() -> void:
	_create_world()
	var units := _pack(64)
	for unit in units:
		unit._hp = 10000
	var laser := FixedLaser.new()
	_world.add_child(laser)
	laser.set_physics_process(false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1891
	for i in 4:
		var beam := LaserBeam.new()
		laser.add_child(beam)
		beam.begin(100, units[i], 0, 0, rng, 4, 22.5, units, 45)
		laser._beams.append(beam)
		laser._targeting.track(beam, UpgradeCatalog.FAMILY_LASER)
	var timings := {"four beams": [], "one rocket lock": [], "four hops": []}
	for i in 61:
		await physics_frame
		var start := Time.get_ticks_usec()
		# Measure tracking, including beam visuals, separate from periodic damage ticks.
		laser._tick_beams(0.0001)
		var after_beams := Time.get_ticks_usec()
		var scan := laser._targeting.scan_for(self, ORIGIN, Vector3.LEFT)
		var target := scan.pick(UpgradeCatalog.FAMILY_ROCKET, AutoRocket.RANGE_M, false)
		var after_rocket := Time.get_ticks_usec()
		var hops := AutoRifle.build_bounce_chain(units[0], units, 4, 22.5, rng)
		var end := Time.get_ticks_usec()
		var locks := laser._claimed_lock_ids()
		if target == null or locks.has(target.get_instance_id()) or hops.size() != 4 or locks.size() != 4:
			push_error("Expected four unique beams, a separate rocket lock and four hops")
			_failed = true
			break
		if i > 0:
			timings["four beams"].append(after_beams - start)
			timings["one rocket lock"].append(after_rocket - after_beams)
			timings["four hops"].append(end - after_rocket)
	for label in timings:
		if not timings[label].is_empty():
			_report(label, timings[label])
	_clear_world()


func _run() -> void:
	seed(227303)
	RunRandom.reseed(227303)
	var ground := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(250, 0.2, 250)
	collider.shape = box
	ground.position.y = -0.1
	ground.add_child(collider)
	root.add_child(ground)
	await physics_frame
	await physics_frame
	for n in [8, 32, 64]:
		await _kills(n, false)
		await _kills(n, true)
	await _kills(32, true, true)
	await _targeting()
	ground.queue_free()
	await process_frame
	if not _failed:
		print("Combat benchmark passed")
	quit(int(_failed))
