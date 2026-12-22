extends SceneTree

const AutoRifleScript = preload("res://scripts/weapons/auto_rifle.gd")
const AutoShotgunScript = preload("res://scripts/weapons/auto_shotgun.gd")
const SandWake = preload("res://scripts/vfx/rifle_sand_wake.gd")
const RIG = preload("res://scenes/player/player_rig.tscn")

var _failed := false


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_verify_stats()
	if _failed:
		return
	_verify_cone()
	if _failed:
		return
	_verify_airborne_aim()
	if _failed:
		return
	await _verify_volley()
	if _failed:
		return
	print("Shotgun verification passed.")
	quit(0)


func _verify_stats() -> void:
	_fail_unless(AutoShotgunScript.DAMAGE == 32, "Shotgun damage should be 32")
	_fail_unless(is_equal_approx(AutoShotgunScript.RANGE_M, 15.0), "Shotgun acquire range should be 15 m")
	_fail_unless(is_equal_approx(AutoShotgunScript.FIRE_INTERVAL_SEC, 2.5), "Shotgun interval should be 2.5 s")
	_fail_unless(is_equal_approx(AutoShotgunScript.BURST_GAP_SEC, 0.5), "Extra shotgun volley should wait 0.5 s")
	_fail_unless(
		is_equal_approx(AutoShotgunScript.burst_gap_for(0.0), 0.5),
		"Shotgun with no Attack Speed should wait 0.5 s between volleys"
	)
	_fail_unless(
		is_equal_approx(AutoShotgunScript.burst_gap_for(0.13), 0.5 * (1.0 - 0.13 * 0.20)),
		"Attack Speed should apply 20% of its percent to volley gap"
	)
	_fail_unless(
		is_equal_approx(AutoShotgunScript.burst_gap_for(0.80), 0.5 * (1.0 - 0.80 * 0.20)),
		"80% Attack Speed should wait 0.5 × 0.84 between volleys"
	)
	_fail_unless(
		AutoShotgunScript.burst_gap_for(20.0) >= AutoShotgunScript.BURST_GAP_MIN_SEC - 0.0001,
		"Volley gap should not drop below 0.2 s"
	)
	_fail_unless(is_equal_approx(AutoShotgunScript.KNOCKBACK_SPEED, 28.0), "Shotgun base knockback should be 28")
	_fail_unless(is_equal_approx(AutoShotgunScript.CONE_HALF_DEG, 22.0), "Shotgun cone half-angle should be 22 deg")
	_fail_unless(AutoShotgunScript.PELLET_COUNT == 16, "Shotgun should spray 16 visual pellets")
	_fail_unless(is_equal_approx(AutoShotgunScript.PELLET_TRAVEL_M, 32.0), "Pellets should fly 32 m before vanishing")
	_fail_unless(AutoShotgunScript.damage_for(0.0) == 32, "Base shotgun should deal 32")
	_fail_unless(
		AutoShotgunScript.damage_for(0.04) == 33,
		"4% Damage should round 33.28 to 33"
	)
	_fail_unless(
		is_equal_approx(AutoShotgunScript.fire_interval_for(0.0), 2.5),
		"Base shotgun wait should stay 2.5 s"
	)
	_fail_unless(
		is_equal_approx(AutoShotgunScript.fire_interval_for(0.13), 2.5 * 0.87),
		"4% + 9% Attack Speed should wait 2.5 × 0.87"
	)
	_fail_unless(
		is_equal_approx(AutoShotgunScript.fire_interval_for(0.80), 0.50),
		"80% CDR should wait 0.50 s"
	)
	_fail_unless(
		is_equal_approx(AutoShotgunScript.fire_interval_for(0.95), 0.50),
		"Over-cap CDR should still wait 0.50 s"
	)
	_fail_unless(
		is_equal_approx(AutoRifleScript.range_for(AutoShotgunScript.RANGE_M, 0.0), 15.0),
		"Shotgun with no Range bonus should stay 15 m"
	)
	_fail_unless(
		is_equal_approx(AutoRifleScript.range_for(AutoShotgunScript.RANGE_M, 20.0), 200.0),
		"Shotgun Range bonus should clamp to 200 m"
	)
	_fail_unless(
		is_equal_approx(AutoShotgunScript.knockback_speed_for(0.0), 28.0),
		"Shotgun knockback with no Pushback should stay 28"
	)
	_fail_unless(
		is_equal_approx(AutoShotgunScript.knockback_speed_for(0.25), 35.0),
		"25% Pushback should knock back at 35"
	)
	_fail_unless(
		AutoRifleScript.crit_damage_for(AutoShotgunScript.damage_for(0.0), true) == 64,
		"Shotgun crit should double 32 to 64"
	)
	_fail_unless(
		AutoRifleScript.projectile_count_for(1) == 2,
		"One Extra Projectile should queue a second volley"
	)


func _verify_cone() -> void:
	var origin := Vector3.ZERO
	var aim := Vector3(-1.0, 0.0, 0.0)
	var range_m := AutoShotgunScript.RANGE_M
	var half := deg_to_rad(AutoShotgunScript.CONE_HALF_DEG)
	var ahead := _marker_at(Vector3(-10.0, 0.0, 0.0))
	var in_fringe := _marker_at(Vector3(-10.0, 0.0, 3.5))
	var out_fringe := _marker_at(Vector3(-10.0, 0.0, 6.0))
	var behind := _marker_at(Vector3(8.0, 0.0, 0.0))
	var too_far := _marker_at(Vector3(-20.0, 0.0, 0.0))
	var hit := AutoShotgunScript.pills_in_cone(
		origin, aim, range_m, half, [ahead, in_fringe, out_fringe, behind, too_far]
	)
	_fail_unless(ahead in hit, "A pill dead ahead inside range should take the blast")
	_fail_unless(in_fringe in hit, "A pill inside the cone lip should take the blast")
	_fail_unless(out_fringe not in hit, "A pill outside the cone should miss")
	_fail_unless(behind not in hit, "A pill behind the glider should miss")
	_fail_unless(too_far not in hit, "A pill past 15 m should miss")
	ahead.free()
	in_fringe.free()
	out_fringe.free()
	behind.free()
	too_far.free()


func _verify_airborne_aim() -> void:
	var facing := Vector3(-1.0, 0.0, 0.0)
	var range_m := AutoShotgunScript.RANGE_M
	var half := deg_to_rad(AutoShotgunScript.CONE_HALF_DEG)
	var high := Vector3(0.0, 12.0, 0.0)
	var below := _marker_at(Vector3(-8.0, 0.0, 0.0))
	var aim := AutoShotgunScript.aim_vector(high, below.global_position, facing)
	_fail_unless(aim.y < -0.01, "Airborne shotgun should pitch down at sand-level enemies")
	_fail_unless(aim.x < -0.01, "Airborne shotgun should still aim forward at ahead enemies")
	var in_range := AutoShotgunScript.collect_candidates([below], high, facing, range_m)
	_fail_unless(
		below in in_range,
		"3D range should allow a crest jump shot when the slant distance is within 15 m"
	)
	var blasted := AutoShotgunScript.pills_in_cone(high, aim, range_m, half, [below])
	_fail_unless(below in blasted, "A downward cone should hit the enemy below")

	var too_high := Vector3(0.0, 20.0, 0.0)
	var out_of_reach := AutoShotgunScript.collect_candidates([below], too_high, facing, range_m)
	_fail_unless(
		out_of_reach.is_empty(),
		"Shotgun must not fire while 3D distance is still past range"
	)
	var flat_aim := Vector3(-1.0, 0.0, 0.0)
	var miss_flat := AutoShotgunScript.pills_in_cone(high, flat_aim, range_m, half, [below])
	_fail_unless(
		below not in miss_flat,
		"A level cone from crest height should not falsely hit sand-level pills"
	)

	var under := _marker_at(Vector3(0.0, 0.0, 0.0))
	var from_above := Vector3(0.0, 10.0, 0.0)
	var under_cands := AutoShotgunScript.collect_candidates([under], from_above, facing, range_m)
	_fail_unless(
		under in under_cands,
		"An enemy almost directly below should still acquire once inside 3D range"
	)
	below.free()
	under.free()


func _verify_volley() -> void:
	var game := SubViewportContainer.new()
	var viewport := SubViewport.new()
	viewport.name = "SubViewport"
	var world := Node3D.new()
	game.add_child(viewport)
	viewport.add_child(world)
	root.add_child(game)
	current_scene = game
	world.add_child(WindField.new())
	var upgrades := RunUpgradeState.new()
	world.add_child(upgrades)
	upgrades.grant_starter(UpgradeCatalog.FAMILY_SHOTGUN)
	var rig := RIG.instantiate() as PlayerRig
	world.add_child(rig)
	var board := rig.get_glider()
	board.freeze = true
	board.set_physics_process(false)
	var gun := rig.get_node("AutoShotgun") as AutoShotgun
	gun.set_physics_process(false)
	# PlayerRig defers its initial teleport and facing until the world is ready.
	await process_frame
	await physics_frame
	var sound := gun.get_node("ShotgunAudio") as AudioStreamPlayer
	var cues: Array[Vector2i] = []
	gun.fired.connect(func(follow: bool, crit: bool):
		cues.append(Vector2i(int(follow), int(crit)))
	)
	_fail_unless(not gun._fire_volley() and not sound.playing, "No sound without a target")
	var targets: Array[SwarmPill] = []
	for distance in [8.0, 11.0]:
		var pill := SwarmPill.new()
		pill._max_health = 200
		world.add_child(pill)
		pill.set_physics_process(false)
		pill.global_position = board.global_position + rig.weapon_facing_xz() * distance
		targets.append(pill)
	var bus := AudioServer.get_bus_index(&"Weapons")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	var slot := AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus, capture)
	upgrades.add_extra_projectile(1)
	_fail_unless(gun._try_start_burst(), "Expected the opening volley")
	_fail_unless(sound.bus == &"Weapons" and sound.playing and cues == [Vector2i.ZERO],
			"The whole cone should play one shot through Weapons")
	for target in targets:
		_fail_unless(target.get_health() == 168, "Each target should take exactly one instant hit")
	var pellets := world.get_node_or_null("ShotgunPellets") as ShotgunPellet
	var wake: SandWake
	for child in world.get_children():
		if child is SandWake:
			wake = child
	_fail_unless(pellets != null and pellets.multimesh.instance_count == 16,
			"All pellets should share one batch inside the world viewport")
	_fail_unless(wake != null and wake.multimesh.visible_instance_count == 25,
			"Expected five delayed sand wakes in one batch")
	_fail_unless(world.find_children("*", "MeshInstance3D", false, false).size() == 3,
			"Expected one muzzle flash and two hit flashes")
	# The mixer runs on wall time even when the scene runs with --fixed-fps.
	OS.delay_msec(180)
	var peak := 0.0
	for sample in capture.get_buffer(capture.get_frames_available()):
		peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	AudioServer.remove_bus_effect(bus, slot)
	_fail_unless(peak > 0.01 and peak < 1.0, "Missing or clipped shotgun audio")
	paused = true
	await process_frame
	_fail_unless(sound.stream_paused, "Pausing should suspend the shotgun")
	paused = false
	# Both effects advance on physics ticks. The first idle frame after the
	# mixer wait can include time spent paused, before either effect advanced.
	for tick in ceili(0.32 * Engine.physics_ticks_per_second):
		await physics_frame
	_fail_unless(not is_instance_valid(pellets) and is_instance_valid(wake),
			"Sand should linger briefly after the pellets")
	upgrades.crit_chance = 1.0
	gun._tick_burst()
	_fail_unless(cues == [Vector2i.ZERO, Vector2i.ONE], "Expected one critical follow-up cue")
	await create_timer(0.7).timeout
	for target in targets:
		_fail_unless(target.get_health() == 104, "Visual pellets must never deal extra damage")
	_fail_unless(world.find_children("*", "MultiMeshInstance3D", false, false).is_empty()
			and world.find_children("*", "MeshInstance3D", false, false).is_empty(),
			"All volley effects should expire")
	board.end_run("test")
	_fail_unless(not sound.playing, "Run end should stop the shotgun")
	current_scene = null
	game.queue_free()
	await process_frame
	OS.delay_msec(200) # Let the real-time mixer release its playback references.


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
