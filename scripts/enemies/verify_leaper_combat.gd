extends SceneTree

## Run with --headless --fixed-fps 60 --script res://scripts/enemies/verify_leaper_combat.gd

const LEAPER := preload("res://scenes/enemies/leaper_pill.tscn")
const STEP := 1.0 / 60.0


class MovingTarget extends CharacterBody3D:
	var pushes := 0
	var impulse := Vector3.ZERO

	func queue_knockback(push: Vector3) -> void:
		pushes += 1
		impulse += push


class SeededTerrain extends TerrainManager:
	func _ready() -> void:
		stream_chunks = false
		LevelRun.generate(42)
		_height_sampler = DuneHeight.new(42)


var _ok := true
var _health := PlayerHealth.new()
var _target := MovingTarget.new()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	root.add_child(_health)
	_target.collision_layer = 0
	_target.collision_mask = 0
	root.add_child(_target)
	await _verify_intercept(75.0)
	await _verify_intercept(0.0)
	await _verify_stun()
	await _verify_projectile_hits()
	_verify_dunes()
	if _ok:
		print("Leaper combat verification passed.")
	quit(0 if _ok else 1)


func _spawn(speed: float = 0.0) -> LeaperPill:
	_health.reset_full()
	_target.global_position = Vector3(0.0, 0.755, 0.0)
	_target.velocity = Vector3.LEFT * speed
	_target.pushes = 0
	_target.impulse = Vector3.ZERO
	var pill := LEAPER.instantiate() as LeaperPill
	root.add_child(pill)
	pill.global_position = Vector3.LEFT * 225.0
	pill.global_basis = Basis.looking_at(Vector3.RIGHT)
	pill.configure(null, _target)
	pill._jump_range_m = 199.9
	pill._leap_sec = LeaperPill.leap_sec_for_range(pill._jump_range_m)
	return pill


func _verify_intercept(speed: float) -> void:
	var pill := _spawn(speed)
	var touched_before_landing := false
	for _i in 540:
		await physics_frame
		if pill.leap_state == LeaperPill.LeapState.RECOVER:
			break
		touched_before_landing = _target.pushes > 0
		_target.velocity += _target.impulse
		_target.impulse = Vector3.ZERO
		_target.global_position += _target.velocity * STEP
	_check(pill.leap_state == LeaperPill.LeapState.RECOVER, "Intercept failed to land")
	_check(touched_before_landing == (speed > 0.0), "Expected early body contact only at speed")
	_check(
		_health.current == PlayerHealth.BASE_HEALTH - pill.contact_damage,
		"One leap should deal one hit at %s m/s, HP %d" % [speed, _health.current]
	)
	_check(_target.pushes == 1, "Expected one shove at %s m/s, got %d" % [speed, _target.pushes])
	if speed == 0.0:
		for _i in 32:
			await physics_frame
		_check(_target.pushes == 2, "Ordinary contact should resume after the landing cooldown")
	pill.queue_free()
	await process_frame


func _verify_stun() -> void:
	var pill := _spawn()
	pill.apply_level_hp(33)
	var tesla := AutoTesla.new()
	root.add_child(tesla)
	tesla.set_physics_process(false)
	var struck := -1
	var landed := -1
	var anim := pill.get_node("Visual/AnimationTree") as AnimationTree
	for tick in 600:
		await physics_frame
		var in_flight := pill.leap_state == LeaperPill.LeapState.LEAP
		if struck < 0 and in_flight and pill._distance_to_target() < 19.0:
			tesla._hurt(pill, 0.0, 0.0)
			struck = tick
		if landed < 0 and pill.leap_state == LeaperPill.LeapState.RECOVER:
			landed = tick
			_check(struck >= 0 and pill.is_stunned(), "Expected a live Tesla stun at impact")
			_check(
				is_equal_approx(pill._stun_left, AutoTesla.STUN_SEC - (tick - struck) * STEP),
				"Time in flight must count towards the stun"
			)
		if landed >= 0 and tick == struck + 58:
			_check(
				_health.current == PlayerHealth.BASE_HEALTH and _target.pushes == 0,
				"A stunned leaper must not hurt or shove the player through landing and recovery"
			)
			_check(anim.get(LeaperAnimController.PARAM_RUN_SCALE) == 0.0, "Stunned legs should rest")
		if landed >= 0 and tick == struck + 61:
			_check(not pill.is_stunned(), "Stun should expire one second after the strike")
		if landed >= 0 and pill.leap_state == LeaperPill.LeapState.CHASE:
			_check((tick - landed) * STEP < 1.1, "Recovery should overlap the stun")
			_check(anim.get(LeaperAnimController.PARAM_RUN_SCALE) > 0.0, "Resume the run after stun")
			break
	_check(landed >= 0 and pill.leap_state == LeaperPill.LeapState.CHASE, "Stun test timed out")
	_check(pill._recover_left <= 0.0 and not pill.is_stunned(), "Recovery and stun should finish")
	pill.queue_free()
	tesla.queue_free()
	await process_frame


func _verify_projectile_hits() -> void:
	var pill := _spawn()
	var first := -1
	var fragments := _fragment_count()
	for tick in 600:
		await physics_frame
		if first < 0 and pill.leap_state == LeaperPill.LeapState.LEAP and pill._leap_t > 0.8:
			first = tick
			_verify_weapon_collision(pill)
			pill.take_damage(1, Vector3.LEFT, true)
			pill.take_damage(1, Vector3.LEFT, true)
			_check(_fragment_count() == fragments + 1, "Coalesce simultaneous critical hit bursts")
		elif first >= 0 and tick == first + 9:
			pill.take_damage(1, Vector3.LEFT, true)
			_check(_fragment_count() == fragments + 2, "A later critical hit should shed new debris")
		if pill.leap_state == LeaperPill.LeapState.RECOVER:
			_check(pill._hit_velocity.is_zero_approx(), "Midair push remained queued at landing")
			break
	_check(first >= 0 and pill.leap_state == LeaperPill.LeapState.RECOVER, "Rifle test timed out")
	pill.take_damage(1, Vector3.BACK)
	await physics_frame
	_check(pill.velocity.z > 0.0, "Grounded knockback should start during recovery")
	for _tick in 80:
		await physics_frame
		if pill.leap_state == LeaperPill.LeapState.CHASE:
			break
	_check(
		pill.leap_state == LeaperPill.LeapState.CHASE and pill._hit_velocity.is_zero_approx(),
		"Old impulses must not fire on the first chase step"
	)
	pill.queue_free()
	await process_frame


func _verify_weapon_collision(pill: LeaperPill) -> void:
	var space := pill.get_world_3d().direct_space_state
	var skel := pill.get_node("Visual/Model/Leaper_Rig/Skeleton3D") as Skeleton3D
	var chest := skel.to_global(skel.get_bone_global_pose(skel.find_bone("spine.004")).origin)
	var ray := PhysicsRayQueryParameters3D.create(chest + Vector3.BACK, chest + Vector3.FORWARD, 8)
	_check(space.intersect_ray(ray).get("collider") == pill, "Projectile ray missed airborne chest")
	var feet := pill.global_position + Vector3.UP * 0.34
	ray.from = feet + Vector3.BACK
	ray.to = feet + Vector3.FORWARD
	_check(space.intersect_ray(ray).is_empty(), "Old airborne hitbox still blocks projectiles")


func _fragment_count() -> int:
	var count := 0
	for child in root.get_children():
		if child is EnemyHitFragmentVfx:
			count += 1
	return count


func _verify_dunes() -> void:
	var terrain := SeededTerrain.new()
	root.add_child(terrain)
	for x in [-30400.0, -173400.0]:
		var pill := _spawn()
		pill.set_physics_process(false)
		_target.global_position = Vector3(x, terrain.sample_height(x, 0.0) + 0.755, 0.0)
		pill.global_position.x = x - 196.0
		pill.configure(terrain, _target)
		pill._begin_leap()
		var base := LeaperPill.loft_for_span(pill._leap_origin, pill._leap_impact)
		_check(pill._leap_loft > base, "Plan a higher arc before reaching the ridge")
		var lowest := INF
		for _i in 119:
			pill._tick_leap(STEP)
			var pos := pill.global_position
			lowest = minf(lowest, pos.y - terrain.sample_height(pos.x, pos.z))
		_check(lowest >= 0.0, "Leap at X=%s went below terrain by %.2f m" % [x, -lowest])
		_check(pill.leap_state == LeaperPill.LeapState.LEAP, "Dune clearance shortened the flight")
		pill._tick_leap(STEP)
		_check(
			pill.leap_state == LeaperPill.LeapState.RECOVER and pill.global_position.x == x,
			"Dune clearance changed the landing time or target"
		)
		pill.free()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_ok = false
		push_error(message)
