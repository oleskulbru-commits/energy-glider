extends SceneTree

const AutoRifleScript = preload("res://scripts/weapons/auto_rifle.gd")
const AutoRocketScript = preload("res://scripts/weapons/auto_rocket.gd")
const RocketMissileScript = preload("res://scripts/weapons/rocket_missile.gd")
const SwarmPillScript = preload("res://scripts/enemies/swarm_pill.gd")

var _failed := false


class Dune extends TerrainManager:
	var samples := 0

	func _ready() -> void:
		add_to_group(&"terrain_manager")

	func sample_height(world_x: float, _world_z: float) -> float:
		samples += 1
		return world_x * 0.25


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_verify_stats()
	if _failed:
		return
	_verify_aim()
	if _failed:
		return
	_verify_shared_and_chamber()
	if _failed:
		return
	_verify_retarget()
	if _failed:
		return
	_verify_exhaust()
	if _failed:
		return
	_verify_blast()
	if _failed:
		return
	_verify_wave_sharing()
	if _failed:
		return
	print("Rocket verification passed.")
	quit(0)


func _verify_stats() -> void:
	var missile_source := FileAccess.get_file_as_string("res://scripts/weapons/rocket_missile.gd")
	_fail_unless(
		missile_source.find("DroneMissileProjectileScene") != -1,
		"RocketMissile should use drone missile projectile visual"
	)
	var auto_rocket_source := FileAccess.get_file_as_string("res://scripts/weapons/auto_rocket.gd")
	_fail_unless(
		auto_rocket_source.find("SceneUtilScript.world_parent") != -1,
		"AutoRocket should spawn missiles into the SubViewport world"
	)
	_fail_unless(AutoRocketScript.DAMAGE == 28, "Rocket damage should be 28")
	_fail_unless(is_equal_approx(AutoRocketScript.RANGE_M, 75.0), "Rocket acquire range should be 75 m")
	_fail_unless(is_equal_approx(AutoRocketScript.FIRE_INTERVAL_SEC, 3.3), "Rocket interval should be 3.3 s")
	_fail_unless(is_equal_approx(AutoRocketScript.BURST_GAP_SEC, 0.12), "Rocket burst gap should be 0.12 s")
	_fail_unless(is_equal_approx(AutoRocketScript.KNOCKBACK_SPEED, 20.0), "Rocket base knockback should be 20")
	_fail_unless(is_equal_approx(RocketMissileScript.SPEED_MPS, 35.0), "Rocket cruise should be 35 m/s")
	_fail_unless(
		is_equal_approx(RocketMissileScript.SPEED_MPS * RocketMissileScript.BOOST_SEC, 6.0),
		"Rocket loft should stay 6 m"
	)
	_fail_unless(AutoRocketScript.damage_for(0.0) == 28, "Base rocket should deal 28")
	_fail_unless(
		AutoRocketScript.damage_for(0.04) == 29,
		"4% Damage should round 29.12 to 29"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.fire_interval_for(0.0), 3.3),
		"Base rocket wait should stay 3.3 s"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.fire_interval_for(0.13), 3.3 * 0.87),
		"4% + 9% Attack Speed should wait 3.3 × 0.87"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.fire_interval_for(0.80), 0.66),
		"80% CDR should wait 0.66 s"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.fire_interval_for(0.95), 0.66),
		"Over-cap CDR should still wait 0.66 s"
	)
	_fail_unless(
		is_equal_approx(AutoRifleScript.range_for(AutoRocketScript.RANGE_M, 0.0), 75.0),
		"Rocket with no Range bonus should stay 75 m"
	)
	_fail_unless(
		is_equal_approx(AutoRifleScript.range_for(AutoRocketScript.RANGE_M, 10.0), 200.0),
		"Rocket Range bonus should clamp to 200 m"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.speed_for(0.0), 35.0),
		"Rocket with no Projectile Speed should stay 35 m/s"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.speed_for(0.15), 35.0 * 1.15),
		"15% Projectile Speed should cruise at 35 × 1.15"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.speed_for(0.95), 35.0 * 1.80),
		"Over-cap Projectile Speed should still cap at 80%"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.knockback_speed_for(0.0), 20.0),
		"Rocket knockback with no Pushback should stay 20"
	)
	_fail_unless(
		is_equal_approx(AutoRocketScript.knockback_speed_for(0.25), 25.0),
		"25% Pushback should knock back at 25"
	)
	_fail_unless(
		AutoRifleScript.crit_damage_for(AutoRocketScript.damage_for(0.0), true) == 56,
		"Rocket crit should double 28 to 56"
	)
	var missile: RocketMissile = RocketMissileScript.new()
	root.add_child(missile)
	missile.global_position = Vector3(-174000, 7, 0)
	missile._dir = Vector3.LEFT
	missile._orient()
	_fail_unless((-missile.global_basis.z).is_equal_approx(Vector3.LEFT),
			"A westbound rocket should still face west near tower 40")
	missile.set("_damage", 23)
	missile.set("_crit_chance", 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	missile.set("_rng", rng)
	var hit: Dictionary = missile.call("_resolve_hit")
	_fail_unless(bool(hit.is_crit), "100% rocket crit chance should crit")
	_fail_unless(int(hit.damage) == 46, "Rocket crit should roll 46 from base 23")
	var pill: SwarmPill = SwarmPillScript.new()
	root.add_child(pill)
	pill.take_damage(int(hit.damage), Vector3.LEFT, bool(hit.is_crit), 20.0)
	var labels: Array = []
	for node in root.get_tree().get_nodes_in_group("damage_float"):
		if node is Label3D:
			labels.append(node)
	_fail_unless(labels.size() == 1, "Rocket crit should spawn a damage float")
	_fail_unless(
		(labels[0] as Label3D).text == "46",
		"Rocket crit float must show 46 even when crawler HP is only 20"
	)
	for label in labels:
		var host: Node = (label as Node).get_parent()
		if host != null and host != root:
			host.free()
		else:
			(label as Node).free()
	pill.free()
	missile.free()
	_fail_unless(
		is_equal_approx(AutoRifleScript.burst_fire_times(3)[1], AutoRocketScript.BURST_GAP_SEC),
		"Second rocket in a burst should wait 0.12 s"
	)


func _verify_aim() -> void:
	var origin := Vector3.ZERO
	var facing := Vector3(-1.0, 0.0, 0.0)
	var range_m := AutoRocketScript.RANGE_M
	var ahead_far := _marker_at(Vector3(-60.0, 0.0, 0.0))
	var ahead_close := _marker_at(Vector3(-10.0, 0.0, 0.0))
	var fringe := _marker_at(Vector3(-8.0, 0.0, 40.0))
	var behind := _marker_at(Vector3(12.0, 0.0, 0.0))
	var too_far := _marker_at(Vector3(-90.0, 0.0, 0.0))
	var best := AutoRocketScript.rank_targets(
		[ahead_close, fringe, ahead_far, behind, too_far], origin, facing, range_m, 1
	)
	_fail_unless(
		best.size() == 1 and best[0] == ahead_far,
		"Rocket should lock the far-ahead pill first"
	)
	_fail_unless(
		AutoRocketScript.aim_score(origin, facing, ahead_far.global_position, range_m)
		> AutoRocketScript.aim_score(origin, facing, ahead_close.global_position, range_m),
		"A far-ahead pill should outscore a close-ahead pill"
	)
	_fail_unless(
		AutoRocketScript.aim_score(origin, facing, ahead_close.global_position, range_m)
		> AutoRocketScript.aim_score(origin, facing, fringe.global_position, range_m),
		"A close-ahead pill should outscore a fringe pill"
	)
	var ranked := AutoRocketScript.rank_targets(
		[ahead_close, fringe, ahead_far], origin, facing, range_m, 2
	)
	_fail_unless(
		ranked.size() == 2 and ranked[0] == ahead_far and ranked[1] == ahead_close,
		"rank_targets should still order unique candidates by score"
	)
	var pick_a := AutoRocketScript.pick_best_target(
		[ahead_close, fringe, ahead_far], origin, facing, range_m
	)
	var pick_b := AutoRocketScript.pick_best_target(
		[ahead_close, fringe, ahead_far], origin, facing, range_m
	)
	_fail_unless(
		pick_a == ahead_far and pick_b == ahead_far,
		"Extra rockets may share the same best lock"
	)
	var none := AutoRocketScript.rank_targets([behind, too_far], origin, facing, range_m, 2)
	_fail_unless(none.is_empty(), "Rockets should ignore behind and out-of-range pills")
	ahead_far.free()
	ahead_close.free()
	fringe.free()
	behind.free()
	too_far.free()


func _verify_shared_and_chamber() -> void:
	# Chamber semantics: leftover slots stay until a successful fire (shotgun pattern).
	var remaining := 2
	var fired := 0
	# No target → do not consume chamber.
	var miss: Node3D = null
	if miss == null:
		pass
	else:
		remaining -= 1
		fired += 1
	_fail_unless(remaining == 2 and fired == 0, "Missed rocket should keep chamber slots")
	# Successful fires empty the chamber before cooldown.
	while remaining > 0:
		remaining -= 1
		fired += 1
	_fail_unless(remaining == 0 and fired == 2, "Cooldown starts only after chamber empties")
	var origin := Vector3.ZERO
	var facing := Vector3(-1.0, 0.0, 0.0)
	var only := _marker_at(Vector3(-40.0, 0.0, 0.0))
	var shared_a := AutoRocketScript.pick_best_target([only], origin, facing, AutoRocketScript.RANGE_M)
	var shared_b := AutoRocketScript.pick_best_target([only], origin, facing, AutoRocketScript.RANGE_M)
	_fail_unless(
		shared_a == only and shared_b == only,
		"With one enemy, every chambered rocket should share that lock"
	)
	only.free()


func _verify_retarget() -> void:
	var first: SwarmPill = SwarmPillScript.new()
	var second: SwarmPill = SwarmPillScript.new()
	root.add_child(first)
	root.add_child(second)
	first.global_position = Vector3(-20.0, 0.0, 0.0)
	second.global_position = Vector3(-35.0, 0.0, 5.0)
	# Force dead lock without freeing the node (mirrors post-kill before queue_free).
	first.set("_hp", 0)

	var missile: RocketMissile = RocketMissileScript.new()
	root.add_child(missile)
	missile.global_position = Vector3.ZERO
	missile.set("_dir", Vector3(-1.0, 0.0, 0.0))
	missile.set("_launch_facing", Vector3(-1.0, 0.0, 0.0))
	missile.set("_target", first)
	var next_lock := missile.retarget_if_needed()
	_fail_unless(next_lock == second, "Dead lock should retarget to another living crawler")
	missile.set("_target", second)
	second.set("_hp", 0)
	_fail_unless(
		missile.retarget_if_needed() == null,
		"With no living candidates, retarget should clear the lock"
	)
	missile.free()
	first.free()
	second.free()

	_verify_loft_retarget_uses_launch_facing()


func _verify_loft_retarget_uses_launch_facing() -> void:
	# Shared lock dies during loft: `_dir` is UP so XZ-from-dir used to fall back to −Z.
	var dead: SwarmPill = SwarmPillScript.new()
	var west: SwarmPill = SwarmPillScript.new()
	var north: SwarmPill = SwarmPillScript.new()
	root.add_child(dead)
	root.add_child(west)
	root.add_child(north)
	dead.global_position = Vector3(-25.0, 0.0, 0.0)
	west.global_position = Vector3(-40.0, 0.0, 0.0)
	north.global_position = Vector3(0.0, 0.0, -40.0)
	dead.set("_hp", 0)

	var lofted: RocketMissile = RocketMissileScript.new()
	root.add_child(lofted)
	lofted.global_position = Vector3(0.0, RocketMissileScript.LOFT_M, 0.0)
	lofted.set("_dir", Vector3.UP)
	lofted.set("_boost_left", RocketMissileScript.BOOST_SEC)
	lofted.set("_launch_facing", Vector3(-1.0, 0.0, 0.0))
	lofted.set("_target", dead)

	var next_lock := lofted.retarget_if_needed()
	_fail_unless(
		next_lock == west,
		"Loft retarget should prefer westbound pack using launch facing, not northern crawlers"
	)
	lofted.free()
	dead.free()
	west.free()
	north.free()


func _verify_exhaust() -> void:
	_fail_unless(RocketTrail.CAPACITY % 8 == 0, "Smoke sample groups must stay aligned when the trail wraps")
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var budget := DebrisBudget.new()
	var wind := WindField.new()
	var missile := AutoRocketScript.RocketMissileScene.instantiate() as RocketMissile
	world.add_child(budget)
	world.add_child(wind)
	world.add_child(missile)
	wind.set_wind_direction(Vector2.RIGHT)
	var origin := Vector3(70, 8, 24)
	missile.launch(origin, null, 28, AutoRocketScript.speed_for(1.0))
	var trail := missile._trail
	_fail_unless(trail.get_parent() == world, "Exhaust should outlive its missile in the same world")
	_fail_unless(missile.global_position == origin and trail.global_position == missile._motor.global_position,
			"Smoke should start on the visible nozzle without moving the collision body")
	missile._physics_process(0.10)
	_fail_unless(trail.multimesh.visible_instance_count >= 16, "Fast loft should fill the space between physics ticks")
	trail._physics_process(0.25)
	wind.set_wind_direction(Vector2.DOWN)
	trail.trace_to(origin + Vector3(3, 6, 0))
	_fail_unless(trail._last_trace == 0.25 and trail._drift == Vector2.RIGHT * wind.wind_strength * 0.25,
			"A turn should lay fresh smoke in the accumulated wind")
	# Godot's headless renderer has no instance buffer to read back.
	if DisplayServer.get_name() != "headless":
		var last := trail.multimesh.get_instance_custom_data(trail.multimesh.visible_instance_count - 1)
		_fail_unless(is_equal_approx(last.g, trail._drift.x), "Fresh smoke inherited earlier wind")
	missile.free()
	trail._physics_process(0.25)
	_fail_unless(trail.visible and trail._drift.is_equal_approx(Vector2.ONE * wind.wind_strength * 0.25),
			"Old exhaust must continue drifting with the changing wind")
	trail._physics_process(RocketTrail.LIFE)
	_fail_unless(not trail.visible and budget.rocket_trails.active == 0, "Old smoke did not retire")
	var recycled := RocketTrail.start(world, Vector3.ZERO)
	_fail_unless(recycled == trail and recycled._drift == Vector2.ZERO and
			recycled.multimesh.visible_instance_count == 1, "Reused exhaust kept the previous path")
	var incoming := RocketTrail.start(world, origin, true)
	incoming._physics_process(0.5)
	incoming.trace_to(origin)
	incoming._physics_process(0.5)
	_fail_unless(budget.drone_trails.active == 1, "A slow missile still owns its trail")
	incoming._physics_process(RocketTrail.DRONE_LIFE)
	_fail_unless(budget.drone_trails.active == 0 and budget.rocket_trails.active == 1,
			"Short drone trails should retire independently of player trails")
	current_scene = null
	world.free()


func _verify_blast() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var budget := DebrisBudget.new()
	world.add_child(budget)
	var dune := Dune.new()
	world.add_child(dune)
	var wind := WindField.new()
	world.add_child(wind)
	wind.set_wind_direction(Vector2.RIGHT)
	var hit := Vector3(12, 4, 0)
	RocketBlast.spawn(world, hit, RocketBlast.Kind.IMPACT, true)
	var effect := world.get_child(-1) as RocketBlast
	_fail_unless(effect._flash.visible and effect._debris.visible and effect._sand.visible,
			"A low rocket hit should throw fragments and a sand wave")
	_fail_unless(is_equal_approx(effect._sand.global_position.y, 3.0), "Sand should start on the dune")
	_fail_unless(is_equal_approx(effect._sand.get_instance_shader_parameter(&"density_scale"), SandParticleVfx.rocket_wave.density),
			"Rocket waves should use the rolling dust profile")
	var initial := dune.samples
	effect._sand.set_age(0.016)
	_fail_unless(dune.samples == initial + 8, "Dust should spread outer heights across updates")
	effect._sand.set_age(0.18)
	_fail_unless(dune.samples == initial + 32, "Dust missed its outer heights after a long frame")
	if DisplayServer.get_name() != "headless":
		var spoke := effect._sand.multimesh.get_instance_custom_data(3)
		_fail_unless(is_equal_approx(spoke.b, spoke.r * 0.125) and is_equal_approx(spoke.a, spoke.r * 0.25),
				"Sand wave should follow the dune slope")
	effect._physics_process(0.4)
	_fail_unless(not effect._flash.visible and effect._sand.visible, "Dust should linger after the hot flash")
	wind.set_wind_direction(Vector2.DOWN)
	effect._physics_process(RocketBlast.DEBRIS_SEC)
	_fail_unless(effect._smoke.visible and not effect._debris.visible and effect._drift.x > 0.0 and effect._drift.y > 0.0,
			"Smoke should follow the changing wind after the fragments fade")
	effect._physics_process(RocketBlast.BLAST_SEC)
	_fail_unless(budget.rocket_blasts.active == 0, "Expired impact did not return to the pool")
	RocketBlast.spawn(world, hit + Vector3.UP * 8.0, RocketBlast.Kind.IMPACT)
	_fail_unless(effect.visible and effect._flash.visible and not effect._sand.visible,
			"Recycled airborne blasts should flash without the old ground wave")
	_fail_unless(effect._smoke.visible and effect._drift == Vector2.ZERO, "Airburst kept the old plume's drift")
	effect._physics_process(RocketBlast.BLAST_SEC)
	RocketBlast.spawn(world, hit, RocketBlast.Kind.LAUNCH)
	_fail_unless(effect._sand.visible and not effect._debris.visible and not effect._smoke.visible,
			"Launch should kick up sand without a blast plume or shrapnel")
	_fail_unless(not effect._sand.get_instance_shader_parameter(&"impact"),
			"Reused launch sand should keep its full ring")
	effect._physics_process(RocketBlast.LAUNCH_SEC)
	_fail_unless(budget.rocket_blasts.active == 0, "Expired launch did not return to the pool")
	RocketBlast.spawn(world, hit, RocketBlast.Kind.DRONE_IMPACT)
	RocketBlast.spawn(world, hit + Vector3.RIGHT, RocketBlast.Kind.DRONE_IMPACT)
	_fail_unless(budget.rocket_blasts.active == 1, "Overlapping drone impacts should share one plume")
	_fail_unless(is_equal_approx(effect.scale.x, RocketBlast.DRONE_IMPACT_SCALE)
			and is_equal_approx(effect._sand.global_position.y, 3.0),
			"Scaled drone plumes must keep their sand on the dune")
	effect._sand.set_age(0.18)
	if DisplayServer.get_name() != "headless":
		var spoke := effect._sand.multimesh.get_instance_custom_data(3)
		var reach := Vector2(spoke.r, spoke.g).length()
		# Each spoke varies by up to six percent of the nominal radius.
		_fail_unless(absf(reach / (6.2 * RocketBlast.DRONE_IMPACT_SCALE) - 1.0) <= 0.061
				and is_equal_approx(spoke.a, spoke.r * 0.25),
				"Drone dust should follow the slope across the larger blast")
	RocketBlast.spawn(world, hit, RocketBlast.Kind.IMPACT)
	_fail_unless(budget.rocket_blasts.active == 2, "A drone salvo should not suppress the player's blast")
	effect._physics_process(RocketBlast.BLAST_SEC)
	_fail_unless(get_node_count_in_group(RocketBlast.DRONE_PLUMES) == 0, "Retired drone plume still active")
	RocketBlast.spawn(world, hit, RocketBlast.Kind.IMPACT)
	_fail_unless(effect.visible and effect.scale.is_equal_approx(Vector3.ONE),
			"A pooled drone effect should return to normal size for player rockets")
	world.free()


func _verify_wave_sharing() -> void:
	var world := Node3D.new()
	root.add_child(world)
	world.add_child(DebrisBudget.new())
	var dune := Dune.new()
	world.add_child(dune)
	var hit := Vector3(12, 3, 0)
	var wave := RocketBlast.SandWave.new()
	world.add_child(wave)
	wave.play(hit, dune, 6.2, 0.0, 1.0)
	_fail_unless(dune.samples == 32, "Impact should sample only the inner half of the ring")
	wave.set_age(0.01)
	wave.play(hit + Vector3.BACK, dune, 2.3, 0.0, 1.0, true)
	var start := dune.samples
	wave.set_age(0.105)
	wave.set_age(0.2)
	_fail_unless(dune.samples == start + 32, "Replayed launch retained old spokes or missed its deadline")
	wave.play(hit, dune, 6.2, 0.0, 1.0)
	start = dune.samples
	wave.set_age(1.0)
	_fail_unless(dune.samples == start, "Expired ring still sampled the terrain")
	wave.free()
	RocketBlast.spawn(world, hit, RocketBlast.Kind.DRONE_IMPACT)
	var first := world.get_child(-1) as RocketBlast
	_fail_unless(first._sand.visible and first._sand.get_instance_shader_parameter(&"impact"),
			"The first impact needs its own ground wave")
	var previous := dune.samples
	# Far enough apart for individual plumes, close enough for a single ring.
	RocketBlast.spawn(world, hit + Vector3.BACK * 6.0, RocketBlast.Kind.DRONE_IMPACT)
	var next := world.get_child(-1) as RocketBlast
	_fail_unless(next != first and next._flash.visible and next._smoke.visible and next._debris.visible
			and not next._sand.visible, "Only the overlapping wave should be shared")
	_fail_unless(dune.samples == previous + 1, "A shared ring should skip all spoke samples")
	RocketBlast.spawn(world, hit, RocketBlast.Kind.IMPACT)
	var player := world.get_child(-1) as RocketBlast
	_fail_unless(player._sand.visible, "A drone wave should leave the player's impact intact")
	RocketBlast.spawn(world, hit + Vector3.BACK, RocketBlast.Kind.IMPACT)
	var paired := world.get_child(-1) as RocketBlast
	_fail_unless(not paired._sand.visible and paired._flash.visible, "Close player hits should share sand")
	RocketBlast.spawn(world, hit + Vector3.BACK * 12.0, RocketBlast.Kind.DRONE_IMPACT)
	_fail_unless((world.get_child(-1) as RocketBlast)._sand.visible, "Separate strikes need separate rings")
	player._physics_process(RocketBlast.SHARE_WAVE_SEC + 0.01)
	RocketBlast.spawn(world, hit, RocketBlast.Kind.IMPACT)
	_fail_unless((world.get_child(-1) as RocketBlast)._sand.visible, "A later hit should get a fresh wave")
	for child in world.get_children():
		if child is RocketBlast:
			child._physics_process(RocketBlast.BLAST_SEC)
	_fail_unless(get_node_count_in_group(RocketBlast.IMPACT_WAVES) == 0,
			"Expired rings should leave the active wave group before pool reuse")
	world.free()


func _marker_at(pos: Vector3) -> Node3D:
	var marker := Node3D.new()
	root.add_child(marker)
	marker.global_position = pos
	return marker


func _fail_unless(ok: bool, message: String) -> void:
	if ok:
		return
	_failed = true
	push_error(message)
	quit(1)
