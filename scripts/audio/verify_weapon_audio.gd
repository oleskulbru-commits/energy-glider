extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_weapon_audio.gd
const RIG := preload("res://scenes/player/player_rig.tscn")
const WeaponAudio := preload("res://scripts/audio/weapon_audio.gd")

var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _verify_beam_mix(board: GliderPlayer, sound: WeaponAudio, bus: int) -> void:
	# The other guns are silent after respawn. Measure after ignition and hit tails.
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.5
	var slot := AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus, capture)
	var rate := AudioServer.get_mix_rate()
	await create_timer(0.75, false, true).timeout
	# Under --fixed-fps the audio thread can lag behind the physics clock.
	if capture.get_frames_available() < rate * 0.65:
		OS.delay_msec(700)
	var frames := capture.get_buffer(capture.get_frames_available()).slice(-int(rate * 0.2))
	AudioServer.remove_bus_effect(bus, slot)
	var energy := 0.0
	for frame in frames:
		energy += frame.length_squared()
	var rms := sqrt(energy / maxf(1.0, 2.0 * frames.size()))
	var level_db := linear_to_db(rms) + AudioServer.get_bus_volume_db(bus)
	_check(level_db > -27.0 and level_db < -21.0, "Sustained laser outside mix range at %.1f dBFS" % level_db)

	var cruise_db := sound._beam.volume_db
	board.set_boost_unlocked(true)
	Input.action_press(&"boost")
	await create_timer(0.2, false, true).timeout
	_check(sound._beam.volume_db > cruise_db + 2.0, "Laser lost under boost")
	Input.action_release(&"boost")
	await create_timer(0.2, false, true).timeout
	_check(absf(sound._beam.volume_db - cruise_db) < 0.1, "Laser stayed loud after boost")


func _verify_aim(rig: PlayerRig, sound: WeaponAudio) -> void:
	var hud := rig.get_node("GliderHUD") as GliderHUD
	hud.set_process(false)
	var camera := rig.get_follow_camera()
	var a := Node3D.new()
	var b := Node3D.new()
	camera.add_child(a)
	camera.add_child(b)
	a.position = Vector3(-2, 0, -12)
	b.position = Vector3(2, 0, -12)
	for aiming in [false, true]:
		hud._bracket_for(a, aiming).tracked = true
		hud._update_aim_lock_reticles(true, aiming, 0.2)
	_check(not sound.playing, "Automatic fire and always-on camera aim should stay silent")
	hud._update_aim_lock_reticles(false, false, 0.2)

	await process_frame
	Input.action_press(&"aim")
	hud._update_aim_lock_reticles(true, true, 0.2)
	_check(sound._takes.get(&"aim_engage", 0) == 1, "Aiming into empty space should engage the sight")
	a.position.z = 12
	hud._bracket_for(a, true).tracked = true
	hud._update_aim_lock_reticles(true, true, 0.2)
	_check(not sound._takes.has(&"aim_lock"), "No confirmation behind the camera")
	hud._update_aim_lock_reticles(true, true, 0.2)
	a.position.z = -12
	for step in 2:
		hud._bracket_for(a, true).tracked = true
		hud._bracket_for(b, true).tracked = true
		hud._update_aim_lock_reticles(true, true, 0.07)
		_check(sound._takes.get(&"aim_lock", 0) == step, "One confirmation when both brackets settle")
	await create_timer(0.28, false, true).timeout
	hud._update_aim_lock_reticles(true, true, 0.12)
	hud._bracket_for(b, true).tracked = true
	hud._update_aim_lock_reticles(true, true, 0.14)
	_check(sound._takes.get(&"aim_lock", 0) == 1, "Rapid handoffs must not chatter")
	hud._update_aim_lock_reticles(true, true, 0.4)
	hud._bracket_for(a, true).tracked = true
	hud._update_aim_lock_reticles(true, true, 0.14)
	_check(sound._takes.get(&"aim_lock", 0) == 2, "Confirm a fresh lock after a clear gap")
	Input.action_release(&"aim")
	hud._update_aim_lock_reticles(false, false, 0.2)
	_check(sound._takes.get(&"aim_release", 0) == 1, "Lowering the sight should play once")
	a.free()
	b.free()
	hud.set_process(true)
	await create_timer(0.22).timeout


func _initialize() -> void:
	await process_frame
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	world.add_child(WindField.new())
	var state := RunUpgradeState.new()
	world.add_child(state)
	state.grant_starter(UpgradeCatalog.FAMILY_LASER)
	state.grant_weapon(UpgradeCatalog.FAMILY_SHOTGUN)
	state.grant_weapon(UpgradeCatalog.FAMILY_TESLA)
	state.grant_weapon(UpgradeCatalog.FAMILY_ROCKET)
	state.bounce_count = 2
	state.crit_chance = 1.0
	var rig := RIG.instantiate() as PlayerRig
	world.add_child(rig)
	var board := rig.get_glider()
	board.freeze = true
	board.set_physics_process(false)
	var sound := rig.get_node("WeaponAudio") as WeaponAudio
	var laser := rig.get_node("AutoLaser") as AutoLaser
	var shotgun := rig.get_node("AutoShotgun") as AutoShotgun
	var tesla := rig.get_node("AutoTesla") as AutoTesla
	var rocket := rig.get_node("AutoRocket") as AutoRocket
	for gun in [laser, shotgun, tesla, rocket]:
		gun.set_physics_process(false)
	await process_frame
	await physics_frame
	for loop in [sound._beam, sound._motor]:
		_check(loop.bus == &"Weapons" and not loop.playing, "Loop routed incorrectly or playing at rest")
		_check(loop.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Loop metadata missing")
	var motor := sound._motor.stream as AudioStreamWAV
	_check(not motor.stereo and motor.loop_begin > 0 and motor.loop_begin < motor.loop_end,
			"Spatial rocket loop should play its initial air rush only once")
	var beam := sound._beam.stream as AudioStreamWAV
	_check(beam.stereo and beam.loop_begin > 0 and beam.loop_begin < beam.loop_end,
			"The sustained beam should loop past its initial rise")
	_check(not laser._spawn_beam() and not tesla._fire_one() and not rocket._fire_one()
			and not shotgun._fire_volley() and not sound.playing, "Firing without a target")
	await _verify_aim(rig, sound)

	var targets: Array[SwarmPill] = []
	for i in 4:
		var pill := SwarmPill.new()
		pill._max_health = 4000
		world.add_child(pill)
		pill.set_physics_process(false)
		pill.global_position = board.global_position + rig.weapon_facing_xz() * (8.0 + i)
		targets.append(pill)

	var bus := AudioServer.get_bus_index(&"Weapons")
	var slot := AudioServer.get_bus_effect_count(bus)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 2.0
	AudioServer.add_bus_effect(bus, capture)
	for i in 2:
		_check(laser._spawn_beam() and tesla._fire_one() and rocket._fire_one()
				and shotgun._fire_volley(), "Missing shot in simultaneous volley")
	for missile in sound._missiles:
		missile.set_physics_process(false)
	_check(sound.playing and sound.bus == &"Weapons", "Weapon layers failed to start")
	for cue in [&"ignite", &"sear", &"bounce", &"crit", &"action", &"pellets", &"strike", &"link", &"launch"]:
		_check(sound._takes.get(cue, 0) == 1, "Expected one %s for the whole volley" % cue)
	await create_timer(0.24, false, true).timeout
	_check(sound._beam.playing and sound._motor.playing, "Missing continuous fire or propulsion")
	var base_pitch := sound._beam.pitch_scale
	_check(is_equal_approx(base_pitch, 1.0), "Base laser should retain its recorded pitch")
	# The audio thread uses wall time, even under --fixed-fps.
	if capture.get_frames_available() < AudioServer.get_mix_rate() * 0.14:
		OS.delay_msec(180)
	paused = true
	await process_frame
	_check(sound.stream_paused and sound._beam.stream_paused and sound._motor.stream_paused,
			"Pause must suspend one-shots and both loops")
	paused = false
	var peak := 0.0
	for frame in capture.get_buffer(capture.get_frames_available()):
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	peak *= db_to_linear(AudioServer.get_bus_volume_db(bus))
	AudioServer.remove_bus_effect(bus, slot)
	_check(peak > 0.01 and peak < 1.0, "Missing or clipped four-weapon mix")

	# A missile can expire silently. Its sibling should remain audible until impact.
	_check(sound._missiles.size() == 2, "Coalescing audio lost a missile")
	if sound._missiles.size() == 2:
		var near_pitch := sound._motor.pitch_scale
		var near_volume := sound._motor.volume_db
		sound._missiles[1].global_position = board.global_position + Vector3.FORWARD * 50.0
		var expired := sound._missiles[0]
		expired._life = 0.0
		expired._physics_process(0.016)
		await create_timer(0.24, false, true).timeout
		_check(sound._motor.playing and not sound._takes.has(&"detonate"), "False detonation on expiry")
		_check(sound._motor.global_position.is_equal_approx(sound._missiles[0].global_position),
				"Exhaust should follow the surviving missile")
		_check(sound._motor.pitch_scale < near_pitch and sound._motor.volume_db < near_volume,
				"Motor should drop in pitch and volume as the last rocket flies away")
		sound._missiles[0]._on_body_entered(targets[0])
		_check(sound._takes.get(&"detonate", 0) == 1, "Missed real detonation")

	for pill in targets:
		pill.remove_from_group(&"swarm_pill")
	laser._tick_beams(0.016)
	await create_timer(0.27, false, true).timeout
	_check(not sound._beam.playing and not sound._motor.playing, "Stuck loop with no contact")
	_check(sound._takes.get(&"release", 0) == 1, "Expected one release for the whole volley")

	# With the beam off, exercise the separate muzzle players and the shared accent.
	var rifle_audio := rig.get_node("AutoRifle/RifleAudio")
	var accents: int = sound._takes.get(&"crit", 0)
	rifle_audio.play()
	rifle_audio._on_impact(board.global_position, false, false)
	rifle_audio._on_impact(board.global_position, true, true)
	_check(rifle_audio._hit == 1 and rifle_audio._bounce_frame == Engine.get_physics_frames(),
			"A stacked hit should still ricochet without doubling its impact")
	_check(sound._takes.get(&"crit", 0) == accents + 1, "Rifle critical hit was masked")
	shotgun.fired.emit(true, true)
	_check(sound._takes.get(&"crit", 0) == accents + 1, "Simultaneous shotgun crit doubled the accent")
	await create_timer(0.13, false, true).timeout
	shotgun.fired.emit(false, true)
	_check(sound._takes.get(&"crit", 0) == accents + 2, "Later shotgun critical hit was masked")

	state._laser_level = 5
	targets[0].add_to_group(&"swarm_pill")
	laser._tick_beams(0.016)
	await physics_frame
	await physics_frame
	_check(sound._beam.playing, "Upgraded beam failed to reacquire")
	_check(sound._beam.pitch_scale > base_pitch, "Upgrades should raise the laser pitch")
	rocket._fire_one()
	await physics_frame
	board.end_run("test")
	_check(not sound.playing and not sound._motor.playing and not sound._beam.playing,
			"Run end should immediately stop all weapon layers")
	laser._abort()
	board.reset_for_respawn()
	laser._spawn_beam()
	await physics_frame
	await physics_frame
	_check(sound._beam.playing, "No laser sound after respawn")
	await _verify_beam_mix(board, sound, bus)
	current_scene = null
	world.queue_free()
	await process_frame
	OS.delay_msec(150)
	if not _failed:
		print("Weapon audio OK, simultaneous peak %.1f dBFS" % linear_to_db(peak))
	quit(int(_failed))
