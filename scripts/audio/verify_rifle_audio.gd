extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_rifle_audio.gd
const RIG := preload("res://scenes/player/player_rig.tscn")

var _failed := false
var _bullets := 0
var _shots: Array[float] = []
var _phases: Array[AutoRifle.ShotPhase] = []
var _bounces: Array[bool] = []


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _wait_for_shot(count: int) -> void:
	for i in 90:
		await physics_frame
		if _shots.size() >= count:
			return
	_check(false, "Missing rifle shot %d" % count)


func _on_fired(bullet: RifleBullet, speed_mps: float, rifle: AutoRifle) -> void:
	_shots.append(speed_mps)
	_phases.append(rifle.current_shot_phase())
	_check(_shots.size() == _bullets, "Expected one firing cue per new projectile")
	bullet.impacted.connect(func(_point: Vector3, _crit: bool, bounced: bool):
		_bounces.append(bounced)
	)


func _check_progression(
	upgrades: RunUpgradeState, rifle: AutoRifle, sound: AudioStreamPlayer, capture: AudioEffectCapture
) -> void:
	# A damage/attack-speed card changes rifle level without changing projectile speed.
	var card := UpgradeCatalog.encode_weapon_offer(
		UpgradeCatalog.make_id(UpgradeCatalog.FAMILY_RIFLE, UpgradeCatalog.RARITY_COMMON),
		UpgradeCatalog.make_id(UpgradeCatalog.FAMILY_DAMAGE, UpgradeCatalog.RARITY_COMMON),
		UpgradeCatalog.make_id(UpgradeCatalog.FAMILY_ATTACK_SPEED, UpgradeCatalog.RARITY_COMMON)
	)
	var reference := PackedVector2Array()
	var previous := 0.0
	var rate := AudioServer.get_mix_rate()
	for level in range(1, 7):
		if level > 1:
			upgrades._offers[level] = PackedStringArray([card])
			upgrades.pick_offer(level, 0)
		_check(rifle.get_weapon_level() == level, "Rifle upgrade did not apply")
		# Compare the same take at every level, with no target or hit sounds.
		sound.set("_shot", 0)
		capture.clear_buffer()
		var bullet := RifleBullet.new()
		rifle.fired.emit(bullet, RifleBullet.SPEED_MPS)
		bullet.free()
		await create_timer(0.76).timeout
		var frames := capture.get_buffer(capture.get_frames_available())
		var start := 0
		while start < frames.size() and frames[start] == Vector2.ZERO:
			start += 1
		var end := start + int(rate * 0.12)
		if end > frames.size():
			_check(false, "Missing rifle audio at level %d" % level)
			return
		var take := frames.slice(start, end)
		if level == 1:
			reference = take
			continue
		# Remove the small loudness adjustment before isolating the added layer.
		var trim := db_to_linear(-0.1 * mini(level - 1, 4))
		var early := 0.0
		var energy := 0.0
		for i in take.size():
			var difference := (take[i] - reference[i] * trim).length_squared()
			if i < rate * 0.013:
				early += difference
			energy += difference
		_check(early < 0.0001, "The coil should leave the initial crack intact")
		if level <= 5:
			_check(energy > previous + 0.001, "Coil did not grow at level %d" % level)
		else:
			_check(is_equal_approx(energy, previous), "Legendary coil should stay capped")
		previous = energy


func _initialize() -> void:
	await process_frame
	var upgrades := RunUpgradeState.new()
	root.add_child(upgrades)
	upgrades.grant_starter(UpgradeCatalog.FAMILY_RIFLE)
	upgrades.attack_speed_reduction = AutoRifle.CDR_CAP
	upgrades.bounce_count = 1
	var rig := RIG.instantiate() as PlayerRig
	root.add_child(rig)
	var board := rig.get_glider()
	board.freeze = true
	board.set_physics_process(false)
	var rifle := rig.get_node("AutoRifle") as AutoRifle
	var sound := rifle.get_node_or_null("RifleAudio") as AudioStreamPlayer
	var bus := AudioServer.get_bus_index(&"Weapons")
	if bus < 0 or sound == null or sound.bus != &"Weapons" or not sound.stream is AudioStreamPolyphonic:
		push_error("Rifle needs a polyphonic player on the Weapons bus")
		quit(1)
		return
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	var slot := AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus, capture)
	node_added.connect(func(node: Node):
		if node is RifleBullet:
			_bullets += 1
	)
	rifle.fired.connect(_on_fired.bind(rifle))
	await create_timer(0.1).timeout
	_check(_shots.is_empty() and not sound.playing, "Rifle fired without a target")

	# Two stationary targets survive the whole test. Either can be the first lock.
	for distance in [12.0, 16.0]:
		var pill := SwarmPill.new()
		rig.add_child(pill)
		pill.apply_difficulty(20.0)
		pill.set_physics_process(false)
		pill.global_position = board.global_position + rig.weapon_facing_xz() * distance
	await _wait_for_shot(1)
	_check(sound.playing and _shots == [RifleBullet.SPEED_MPS], "Single shot did not start audio")
	# Give the real-time mixer two buffers without advancing the bullet to impact.
	OS.delay_msec(240)
	var peak := 0.0
	for sample in capture.get_buffer(capture.get_frames_available()):
		peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	_check(_bounces.is_empty() and peak > 0.001, "Missing muzzle audio before impact")
	await create_timer(0.38, true, true).timeout
	_check(_bounces == [true, false] and _shots.size() == 1, "Bounce should add a hit without refiring")

	upgrades.bounce_count = 0
	upgrades.add_extra_projectile(2)
	upgrades.projectile_speed_bonus = AutoRifle.SPEED_CAP
	await _wait_for_shot(2)
	paused = true
	await create_timer(0.2).timeout
	_check(sound.stream_paused and _shots.size() == 2, "Pause should suspend the burst and its sounds")
	paused = false
	await _wait_for_shot(4)
	_check(_shots.slice(1) == [108.0, 108.0, 108.0], "Expected three upgraded projectiles")
	_check(_phases == [AutoRifle.ShotPhase.SINGLE, AutoRifle.ShotPhase.FIRST,
		AutoRifle.ShotPhase.MIDDLE, AutoRifle.ShotPhase.LAST], "Incorrect burst sound sequence")
	await _wait_for_shot(5)
	for pill in get_nodes_in_group("swarm_pill"):
		pill.remove_from_group("swarm_pill")
	await create_timer(0.35, true, true).timeout
	_check(_shots.size() == 5 and _bullets == 5, "Empty burst slots must stay silent")
	board.end_run("test")
	_check(not sound.playing, "Rifle audio should stop at run end")
	rifle.fired.disconnect(_on_fired.bind(rifle))
	upgrades.reset_run()
	upgrades.grant_starter(UpgradeCatalog.FAMILY_RIFLE)
	board.reset_for_respawn()
	await create_timer(0.2).timeout
	await _check_progression(upgrades, rifle, sound, capture)
	AudioServer.remove_bus_effect(bus, slot)
	rig.queue_free()
	upgrades.queue_free()
	await process_frame
	OS.delay_msec(200)
	if not _failed:
		print("Rifle audio OK")
	quit(1 if _failed else 0)
