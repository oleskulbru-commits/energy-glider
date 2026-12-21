extends SceneTree

## Check the fast paths against ordered, exhaustive searches in the same scene.
const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const ORIGIN := Vector3(0, 1.5, 0)

var _failed := false


class AimedLaser extends AutoLaser:
	func is_weapon_aiming() -> bool:
		return true


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	world.add_child(DebrisBudget.new())
	var targets: Array[SwarmPill] = []
	for i in 80:
		var unit := CRAWLER.instantiate() as SwarmPill
		unit.position = Vector3(-4 - floori(i / 2.0) * 2, 0, -2 if i % 2 == 0 else 2)
		world.add_child(unit)
		unit.process_mode = Node.PROCESS_MODE_DISABLED
		unit._hp = 10000
		targets.append(unit)
	await physics_frame
	_verify_rocket_ties(targets)
	_verify_same_tick(world, targets)
	_verify_search(targets)
	current_scene = null
	world.free()
	if not _failed:
		print("Combat targeting verification passed")
	quit(int(_failed))


func _verify_rocket_ties(targets: Array) -> void:
	var candidates := AutoRifle.collect_candidates(targets, ORIGIN, Vector3.LEFT, 45.0)
	candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return _score(a) > _score(b)
	)
	_check(_score(candidates[0]) == _score(candidates[1]), "Test needs a tied score")
	var lock := AutoRocket.pick_best_target(targets, ORIGIN, Vector3.LEFT, 45.0)
	_check(lock == candidates[0], "Rocket tie winner changed")
	var ranked := AutoRocket.rank_targets(targets, ORIGIN, Vector3.LEFT, 45.0, 8)
	_check(ranked == candidates.slice(0, 8), "Rocket ranking changed")


func _score(target: Node3D) -> float:
	return AutoRocket.aim_score(ORIGIN, Vector3.LEFT, WeaponTargeting.lock_point(target, ORIGIN), 45.0)


func _verify_same_tick(world: Node, targets: Array) -> void:
	var laser := AimedLaser.new()
	world.add_child(laser)
	laser.set_physics_process(false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 245
	var first := AutoRifle.preview_primary_target(targets, ORIGIN, Vector3.LEFT, 45.0)
	var scan := AutoLaser.LockScan.new()
	var beams: Array[LaserBeam] = []
	for i in 2:
		var beam := LaserBeam.new()
		laser.add_child(beam)
		beam.begin(1.0, first, 0, 0, rng, 0, 0, targets, 45.0)
		beams.append(beam)
	(first as SwarmPill)._hp = 1
	beams[0]._next_tick = 0
	for beam in beams:
		beam.advance(0.001, ORIGIN, Vector3.LEFT, targets, rng, 0, 0, 45.0, scan)
	var replacement := AutoRifle.preview_primary_target(targets, ORIGIN, Vector3.LEFT, 45.0)
	_check(replacement != first and beams[1]._target == replacement, "Second beam kept a dead lock")
	var core := beams[1]._core_ribbon.mesh_instance
	var glow := beams[1]._glow_ribbon.mesh_instance
	var endpoint := WeaponTargeting.lock_point(replacement, ORIGIN)
	_check(core.mesh == glow.mesh, "Beam layers rebuilt separate geometry")
	for layer: MeshInstance3D in [core, glow]:
		_check(layer.to_global(Vector3.DOWN * 0.5).is_equal_approx(ORIGIN), "Beam missed the muzzle")
		_check(layer.to_global(Vector3.UP * 0.5).is_equal_approx(endpoint), "Beam missed the lock")
	_check(is_equal_approx(core.global_basis.x.length(), LaserBeam.BEAM_CORE_WIDTH), "Core width changed")
	_check(is_equal_approx(glow.global_basis.x.length(), LaserBeam.BEAM_GLOW_WIDTH), "Glow width changed")


func _verify_search(targets: Array) -> void:
	targets[5].add_to_group(WeaponTargeting.LASER_DRONE_GROUP)
	targets[6].add_to_group(WeaponTargeting.BOSS_GROUP)
	targets[7].add_to_group(WeaponTargeting.FINGER_GROUP)
	var col := targets[14].get_node("CollisionShape3D") as CollisionShape3D
	col.shape = BoxShape3D.new()
	col.position.x += 1.5
	col.scale = Vector3.ONE * 3.0
	var grid := WeaponTargeting.NearbyTargets.new(targets, 8.0)
	for i in range(-90, 10):
		var center := Vector3(i * 0.97, 1, -1)
		var nearby := grid.near(center)
		for unit in targets:
			var in_blast: bool = unit.distance_to_hitbox(center) <= 8.0
			_check(unit.within_blast(center, 8.0) == in_blast, "Blast range changed at %s" % center)
			if unit.is_alive() and in_blast:
				_check(unit in nearby, "Grid lost a hit at %s" % center)
	for i in range(2, 80, 3):
		var reference := RandomNumberGenerator.new()
		var actual := RandomNumberGenerator.new()
		reference.seed = 714 + i
		actual.seed = reference.seed
		var expected := _exhaustive(targets[i], targets, reference)
		var hops := AutoRifle.build_bounce_chain(targets[i], targets, 8, 10.0, actual)
		_check(expected == hops and actual.state == reference.state, "Bounce sequence changed at %d" % i)


func _exhaustive(start: Node3D, targets: Array, rng: RandomNumberGenerator) -> Array[Node3D]:
	var exclude := {start.get_instance_id(): true}
	var point := WeaponTargeting.lock_point(start, start.global_position)
	var chain: Array[Node3D] = []
	for i in 8:
		var next := WeaponTargeting.find_magnet_bounce(targets, point, 10.0, exclude)
		if next == null:
			var candidates: Array[Node3D] = []
			for unit in targets:
				if not unit.is_alive() or exclude.has(unit.get_instance_id()):
					continue
				if WeaponTargeting.in_xz_range(point, unit, 10.0):
					candidates.append(unit)
			if candidates.is_empty():
				break
			next = candidates[rng.randi_range(0, candidates.size() - 1)]
		chain.append(next)
		exclude[next.get_instance_id()] = true
		point = WeaponTargeting.lock_point(next, point)
	return chain
