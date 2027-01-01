extends SceneTree

## Check the fast paths against ordered, exhaustive searches in the same scene.
const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const ORIGIN := Vector3(0, 1.5, 0)

var _failed := false


class TestRig extends PlayerRig:
	var aiming := false

	func is_weapon_aiming() -> bool:
		return aiming

	func weapon_facing_xz() -> Vector3:
		return Vector3.LEFT


class AimedLaser extends AutoLaser:
	func is_weapon_aiming() -> bool:
		return true


class MissileScan extends WeaponTargeting.Scan:
	var blocked: Array[int] = []
	var probes := 0

	func _visible(i: int) -> bool:
		return i not in blocked

	func _distance(i: int, shotgun: bool) -> float:
		probes += 1
		return super(i, shotgun)


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	_verify_loadout()
	_verify_freed_laser_lock()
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
	_verify_swarm_retarget(targets)
	_verify_same_tick(world, targets)
	_verify_search(targets)
	current_scene = null
	world.free()
	if not _failed:
		print("Combat targeting verification passed")
	quit(int(_failed))


func _verify_loadout() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var state := RunUpgradeState.new()
	world.add_child(state)
	state.has_rifle = true
	state.has_shotgun = true
	state.has_laser = true
	state.has_tesla = true
	state.has_rocket = true
	var rig := TestRig.new()
	world.add_child(rig)
	var shotgun := AutoShotgun.new()
	var laser := AutoLaser.new()
	var tesla := AutoTesla.new()
	var rocket := AutoRocket.new()
	var rifle := AutoRifle.new()
	for weapon in [shotgun, laser, tesla, rocket, rifle]:
		rig.add_child(weapon)
	var targets: Array[SwarmPill] = []
	for pos in [Vector3(-2, 0, -7), Vector3(-8, 0, -9), Vector3(-12, 0, 6),
			Vector3(-13, 0, 7), Vector3(-14, 0, 8), Vector3(-60, 0, 0)]:
		var unit := SwarmPill.new()
		unit.position = pos
		unit._max_health = 1000
		world.add_child(unit)
		targets.append(unit)
	targets[1]._max_health = 2000
	var scan := rig.weapon_targeting.scan_for(self, Vector3.ZERO, Vector3.LEFT)
	_check(scan == rig.weapon_targeting.scan_for(self, Vector3.ZERO, Vector3.LEFT), "Same muzzle should share a scan")
	shotgun._recent_shots.record(targets[1])
	var laser_family := UpgradeCatalog.FAMILY_LASER
	_check(scan.pick(laser_family, 45, false) != targets[1], "Ignore another weapon's recent primary")
	var other := WeaponTargeting.new().scan_for(self, Vector3.ZERO, Vector3.LEFT)
	_check(other.pick(laser_family, 45, false) == targets[1], "Different players must not share claims")
	shotgun._recent_shots.advance(WeaponTargeting.INSTANT_MARKER_SEC)
	_check(scan.pick(laser_family, 45, false) == targets[1], "Expired hits must release their lock")

	_check(shotgun._fire_volley(), "Shotgun did not fire")
	_check(laser._spawn_beam(), "Laser did not fire")
	_check(tesla._fire_one(), "Tesla did not fire")
	_check(rocket._fire_one(), "Rocket did not fire")
	_check(rifle._fire_at_current_target(), "Rifle did not fire")
	laser._tick_beams(0.01)
	var fired: Array[Node3D] = []
	var missile: RocketMissile
	var bullet: RifleBullet
	for source in get_nodes_in_group(WeaponTargeting.RETICLE_SOURCES):
		source.append_reticle_targets(fired)
		if source is RocketMissile:
			missile = source
		if source is RifleBullet:
			bullet = source
	_check(fired.size() == 5, "Expected five active primary shots")
	if missile == null or bullet == null or laser._beams.is_empty():
		_check(false, "Failed to capture live shots")
		current_scene = null
		world.free()
		return
	for target in fired:
		_check(fired.count(target) == 1, "Two weapons claimed the same available primary")
	var instant: Array[Node3D] = []
	shotgun.append_reticle_targets(instant)
	tesla.append_reticle_targets(instant)
	_check(instant == [targets[0], targets[2]], "Shotgun should cover close threats and Tesla a group")
	_check(laser._beams[0]._target == targets[1], "Sustained laser lost the toughest target")
	var newcomer := SwarmPill.new()
	newcomer.position = Vector3(-30, 0, 3)
	newcomer._max_health = 3000
	world.add_child(newcomer)
	laser._tick_beams(0.01)
	_check(laser._beams[0]._target == targets[1], "An uncontested beam should sustain contact")
	newcomer.free()
	_check(missile._target in [targets[3], targets[4]], "Rocket ignored the cluster")
	_check(bullet._target in [targets[3], targets[4], targets[5]], "Rifle took an occupied lock")

	rig.aiming = true
	for weapon in [shotgun, laser, tesla, rifle]:
		_check(weapon.preview_lock() == targets[0], "Held aim should ignore other weapons' shots")
	_check(rocket.preview_lock() == targets[5], "Rocket preview lost the forward aim bias")
	missile.aimed_at_launch = true
	missile._retarget()
	_check(missile._target == targets[5], "Aimed missile should retain its launch preference")
	laser._tick_beams(0.01)
	_check(laser._beams[0]._target == targets[0], "Aimed beam did not follow its preview")
	rig.aiming = false
	targets[2].add_to_group(WeaponTargeting.BOSS_GROUP)
	laser._tick_beams(0.01)
	_check(laser._beams[0]._target == targets[2], "A boss should override another weapon's claim")
	for family in [&"rifle", &"shotgun", &"laser", &"tesla", &"rocket"]:
		_check(scan.pick(family, 45, false, rifle._rng) == targets[2], "Boss priority lost for %s" % family)
	for i in range(1, targets.size()):
		targets[i]._hp = 0
	laser._tick_beams(0.01)
	_check(laser._beams[0]._target == targets[0], "A lone enemy must remain available to all weapons")
	missile._retarget()
	_check(missile._target == targets[0], "Retargeting missile failed to share the last enemy")
	_check(rifle._fire_at_current_target(), "Claims must not block a rifle shot on the last enemy")
	var exclude := {targets[0].get_instance_id(): true}
	_check(scan.pick(&"tesla", 20, false, null, exclude) == null, "Tesla repeated a volley target")
	_check(not laser._spawn_beam(), "A second beam ignored the first beam's lock")
	_check(laser._spawn_beam(true), "Double Trouble should allow another beam on one enemy")
	current_scene = null
	world.free()


func _verify_freed_laser_lock() -> void:
	var rig := TestRig.new()
	rig.aiming = true
	root.add_child(rig)
	var laser := AutoLaser.new()
	rig.add_child(laser)
	var primary := SwarmPill.new()
	var replacement := SwarmPill.new()
	primary.position = Vector3.LEFT * 8.0
	replacement.position = Vector3.LEFT * 16.0
	rig.add_child(primary)
	rig.add_child(replacement)
	_check(laser._spawn_beam() and laser._spawn_beam(), "Aimed beams should share a lock")
	for beam in laser._beams:
		_check(beam._target == primary, "Both beams should start on the closer enemy")

	# The enemy can be fully freed between physics ticks, even while aim stays held.
	primary.free()
	laser._tick_beams(0.1)
	for beam in laser._beams:
		_check(beam._target == replacement, "Aimed beam failed to replace a freed lock immediately")
		_check(is_equal_approx(beam._next_tick, AutoLaser.TICK_SEC - 0.1), "Retargeting reset the damage clock")
	replacement.free()
	laser._tick_beams(0.1)
	for beam in laser._beams:
		_check(not beam.has_contact() and not beam.finished, "A beam without targets should keep searching")
		_check(not beam._core_ribbon.mesh_instance.visible, "Lost lock left the beam visible")
	rig.free()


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


func _verify_swarm_retarget(targets: Array) -> void:
	# Scattered targets first, then a single dense pack. The second missile
	# should only test that pack unless another weapon or a wall rules it out.
	var roster: Array = [targets[0], targets[12], targets[24], targets[36]]
	roster.append_array(targets.slice(52, 58))
	var first := MissileScan.new(roster, ORIGIN, Vector3.LEFT)
	var winner := first.pick(&"rocket", 75.0, false)
	var next := MissileScan.new(roster, ORIGIN, Vector3.LEFT)
	next.clusters = first.clusters
	_check(next.pick(&"rocket", 75.0, false) == winner, "Volley changed a tied rocket lock")
	_check(next.probes == 6 and first.probes == 10, "Rocket rechecked lower density hitboxes")
	var taken: Array[Node3D] = [winner]
	for offset: float in [0.0, -22.0, -60.0]:
		var muzzle := ORIGIN + Vector3.RIGHT * offset
		for blocked: Array in [[], [4, 5], [4, 5, 6, 7, 8, 9]]:
			var reference := MissileScan.new(roster, muzzle, Vector3.LEFT)
			var shared := MissileScan.new(roster, muzzle, Vector3.LEFT)
			shared.clusters = first.clusters
			reference.blocked.assign(blocked)
			shared.blocked.assign(blocked)
			var expected := reference._best_single(&"rocket", 75.0, false, null, {}, taken)
			_check(shared._best_single(&"rocket", 75.0, false, null, {}, taken) == expected,
					"Shared density changed a missile's own line of sight, range or claims")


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
