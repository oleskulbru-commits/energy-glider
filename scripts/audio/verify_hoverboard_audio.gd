extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_hoverboard_audio.gd
const RIG := preload("res://scenes/player/player_rig.tscn")

var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _check_sail_mix(voice: AudioStreamPlayer, direction: String) -> void:
	var mix := voice.stream as AudioStreamSynchronized
	if mix == null or mix.stream_count != 2:
		_check(false, "Expected only synchronized mast and solar sounds for " + direction)
		return
	for i in mix.stream_count:
		var layer := mix.get_sync_stream(i) as AudioStreamWAV
		var filename: String = ["sail_mast_", "sail_solar_"][i] + direction + ".wav"
		_check(layer != null and layer.resource_path.get_file() == filename
			and layer.loop_mode == AudioStreamWAV.LOOP_DISABLED
			and is_equal_approx(layer.get_length(), mix.get_length()),
			"Expected a full-length one-shot for " + filename)


func _check_hover_recovery(board: GliderPlayer, recovery: AudioStreamPlayer, hover: AudioStreamPlayer) -> void:
	var threshold := GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT
	_check(recovery.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED
		and is_equal_approx(recovery.stream.get_length(), 1.2), "Expected one full hover recovery stroke")
	board.landed.emit(threshold - 0.1)
	_check(not recovery.playing, "A soft landing should cancel any previous stroke")
	board.landed.emit(threshold)
	_check(recovery.playing, "A hard landing should engage the hover suspension")
	var light_gain := recovery.volume_db
	board.jumped.emit()
	_check(not recovery.playing, "A buffered jump should interrupt the reset")
	board.velocity = Vector3.ZERO
	await create_timer(0.30).timeout
	var idle := hover.pitch_scale
	board.landed.emit(18.9)
	_check(recovery.playing and recovery.volume_db > light_gain, "Harder drops should load the hover more")
	await create_timer(0.26).timeout
	_check(hover.pitch_scale < idle * 0.9, "Coil should pitch down while absorbing the impact")
	paused = true
	await process_frame
	_check(recovery.stream_paused, "Pausing should suspend the reset with the board")
	paused = false
	await create_timer(0.33).timeout
	_check(hover.pitch_scale > idle * 1.025, "Coil should rebound when the suspension resets")
	board.ground_contact.emit(12.0, 0.0)
	await create_timer(0.08).timeout
	_check(recovery.playing and recovery.get_playback_position() > 0.5, "Hull contact restarted the stroke")
	await create_timer(0.67).timeout
	_check(not recovery.playing and absf(hover.pitch_scale - idle) < 0.01, "Hover should return to steady idle")


func _initialize() -> void:
	paused = true
	var rig := RIG.instantiate()
	root.add_child(rig)
	var board := rig.get_node("Glider") as GliderPlayer
	var sound := board.get_node("HoverboardAudio")
	var sail := board.get_node("Visual/GliderSkin/SailAnimController") as SailAnimController
	var clock := DayNightCycle.new()
	clock.start_offset_sec = 120.0
	root.add_child(clock)
	clock.set_process(false)
	# Keep the real input, animation and audio clocks. Supply repeatable velocities.
	board.freeze = true
	await process_frame
	await process_frame
	# Godot enables script physics callbacks when the rig enters the tree.
	# Disable them after startup so steering can't change the test speed.
	board.set_physics_process(false)
	_check(AudioServer.get_bus_index(&"Hoverboard") >= 0, "Missing Hoverboard bus")
	var steering_bus := AudioServer.get_bus_index(&"Steering")
	_check(steering_bus >= 0 and AudioServer.get_bus_send(steering_bus) == &"Hoverboard",
		"Steering should follow the board volume")
	for player: AudioStreamPlayer in sound.get_children():
		var steering := player.name in [&"MastSteer", &"SolarTension", &"Carve"]
		_check(player.bus == (&"Steering" if steering else &"Hoverboard"), "Incorrect bus for %s" % player.name)
		_check(not player.playing, "Voice active under startup menu")
	var voices := sound.get_child_count()
	paused = false
	await create_timer(0.45).timeout
	var hover := sound.get_node("Hover") as AudioStreamPlayer
	var turbine := sound.get_node("Turbine") as AudioStreamPlayer
	var sand := sound.get_node("Sand") as AudioStreamPlayer
	var wind := sound.get_node("Wind") as AudioStreamPlayer
	var brake := sound.get_node("Brake") as AudioStreamPlayer
	var boost := sound.get_node("Boost") as AudioStreamPlayer
	var motor := sound.get_node("MastSteer") as AudioStreamPlayer
	var film := sound.get_node("SolarTension") as AudioStreamPlayer
	var cue := sound.get_node("BoostCue") as AudioStreamPlayer
	var deploy := sound.get_node("Deploy") as AudioStreamPlayer
	var retract := sound.get_node("Retract") as AudioStreamPlayer
	var jump := sound.get_node("Jump") as AudioStreamPlayer
	var landing := sound.get_node("Landing") as AudioStreamPlayer
	var recovery := sound.get_node("HoverRecovery") as AudioStreamPlayer
	var carve := sound.get_node("Carve") as AudioStreamPlayer
	var load_motor := sound.get_node("EngineLoad") as AudioStreamPlayer
	var glide := sound.get_node("Glide") as AudioStreamPlayer
	var scrape := sound.get_node("Scrape") as AudioStreamPlayer
	var power := sound.get_node("Power") as AudioStreamPlayer
	var lights := sound.get_node("Headlights") as AudioStreamPlayer
	var destruction := sound.get_node("Destruction") as AudioStreamPlayer
	var thrust := sound.get_node("Thruster") as AudioStreamPlayer
	for layer in [carve, load_motor, glide, scrape, thrust]:
		_check(not layer.playing and layer.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD,
			"Expected a dormant motion loop on %s" % layer.name)
	_check(not power.playing and not lights.playing, "Spurious engine or headlight cue at startup")
	_check_sail_mix(deploy, "deploy")
	_check_sail_mix(retract, "retract")
	for player in [hover, turbine, sand, wind, brake, boost, motor, film]:
		_check(player.playing and player.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD,
			"Expected a continuous loop on %s" % player.name)
	_check(hover.volume_linear > 0.2 and sand.volume_linear < 0.001, "Idle mix")
	_check(motor.volume_linear < 0.001 and film.volume_linear < 0.001, "Idle sway should be silent")
	_check(not deploy.playing and not retract.playing, "Spurious sail cue on spawn")
	var idle_pitch := turbine.pitch_scale
	board.velocity = Vector3.FORWARD * 24.0
	Input.action_press("move_forward")
	await create_timer(0.25).timeout
	_check(sail.get_sail_state() == &"deploy_forward" and deploy.playing, "Sail opening")
	var cruise_wind := wind.volume_linear
	_check(turbine.pitch_scale > idle_pitch and cruise_wind > 0.04, "Acceleration")
	_check(load_motor.playing and load_motor.volume_linear > 0.1, "Motor load should rise on acceleration")
	_check(thrust.volume_linear > 0.25, "Forward thrust should fire the jet")
	var cruise_sand := sand.volume_linear
	_check(cruise_sand > 0.05, "Sand should rise with speed")
	_check(cruise_sand + cruise_wind < 0.5 * hover.volume_linear,
		"Wind and sand should sit below the electric hum at cruise")
	paused = true
	await process_frame
	_check(deploy.stream_paused and hover.stream_paused, "Pause should suspend the board")
	paused = false
	Input.action_release("move_forward")
	await process_frame
	_check(sail.get_sail_state() == &"deploy_reverse" and retract.playing, "Partial retraction")
	_check(retract.get_playback_position() > 0.2 and
		absf(retract.get_playback_position() - sail.get_motion_elapsed()) < 0.1,
		"Reversed sail audio should join at the current mast position")
	Input.action_press("steer_left")
	# The physics loop is disabled in this test. Supply a matching turn rate.
	board._yaw_velocity = GliderPlayer.SAIL_TURN_RATE
	await create_timer(0.4).timeout
	_check(not deploy.playing and sail.get_sail_state() == &"sail_down", "Cancel interrupted deployment")
	_check(sand.volume_linear > cruise_sand, "Carving should raise sand")
	_check(not thrust.playing, "Coasting at speed should cut the jet")
	_check(carve.playing and carve.volume_linear > 0.05, "Carving should throw sand to the side")
	# The rider finishes the entry animation before the turn starts to lean the mast.
	await create_timer(0.5).timeout
	_check(motor.volume_linear > 0.02 and film.volume_linear < 0.005, "Only mast moves when folded")
	Input.action_release("steer_left")
	board._yaw_velocity = 0.0
	Input.action_press("move_forward")
	await create_timer(0.95).timeout
	_check(sail.get_sail_state() == &"sail_up", "Full sail deployment")
	_check(thrust.volume_linear > 0.25, "Steady speed should sustain forward thrust")
	var cruise_hover := hover.volume_linear
	_check(absf(thrust.pitch_scale - hover.pitch_scale) < 0.01, "Jet should track the coil pitch")
	var pan := AudioServer.get_bus_effect(steering_bus, 0) as AudioEffectPanner
	Input.action_press("steer_left")
	await create_timer(0.25).timeout
	_check(motor.volume_linear > 0.08 and pan.pan < -0.05, "Mast should drive into a left turn")
	await create_timer(1.45).timeout
	_check(motor.volume_linear < 0.01 and film.volume_linear > 0.1, "Hold tension after the motor settles")
	Input.action_release("steer_left")
	Input.action_press("steer_right")
	await create_timer(0.19).timeout
	_check(motor.volume_linear > 0.2, "A fast reversal should drive the motor again")
	await create_timer(0.6).timeout
	_check(pan.pan > 0.1, "Steering stereo image should follow the mast to the right")
	Input.action_release("steer_right")
	await create_timer(0.36).timeout
	_check(motor.volume_linear > 0.025, "Mast should move back to centre after release")
	board.set_boost_unlocked(false)
	Input.action_press("boost")
	await create_timer(0.05).timeout
	_check(not cue.playing and boost.volume_linear < 0.001, "Locked boost should be silent")
	board.set_boost_unlocked(true)
	await create_timer(0.35).timeout
	_check(boost.volume_linear > 0.4 and cue.stream.resource_path.ends_with("boost_engage.wav"),
		"Boost ignition")
	_check(retract.playing and sail.get_sail_state() == &"deploy_reverse", "Boost stows sail")
	_check(thrust.volume_linear > 0.42, "Boost should increase jet pressure")
	_check(hover.volume_linear > cruise_hover and absf(boost.pitch_scale - hover.pitch_scale) < 0.01,
		"Boost should strengthen the coil and follow its pitch")
	_check(motor.volume_linear < 0.005 and film.volume_linear < 0.005, "Boost should silence lean sounds")
	Input.action_release("boost")
	await create_timer(0.05).timeout
	_check(cue.stream.resource_path.ends_with("boost_release.wav"), "Boost vent")
	_check(deploy.playing and deploy.get_playback_position() > 0.1 and
		absf(deploy.get_playback_position() - sail.get_motion_elapsed()) < 0.1,
		"Redeploy from the middle of the stroke")
	Input.action_release("move_forward")
	Input.action_press("brake")
	await create_timer(0.4).timeout
	_check(brake.volume_linear > 0.4 and boost.volume_linear < 0.01, "Reverse thrust")
	_check(sound.get_node("BrakeBite").playing, "Brake valve should engage on moving brake input")
	board.velocity = Vector3.ZERO
	await create_timer(0.55).timeout
	_check(brake.volume_linear < 0.001, "Brake should go quiet at rest")
	_check(not load_motor.playing and turbine.pitch_scale < idle_pitch + 0.04, "Engine should spin down")
	Input.action_release("brake")

	board.velocity = Vector3.FORWARD * 24.0
	board._detach_from_crest_lip()
	await create_timer(0.45).timeout
	_check(not jump.playing and sand.volume_linear < 0.001 and wind.volume_linear > cruise_wind,
		"Coasting off a crest should fade sand without firing jump")
	_check(wind.volume_linear + glide.volume_linear < hover.volume_linear,
		"The hover layer should stay present even with both air layers active")
	_check(glide.playing and glide.volume_linear > 0.1 and not scrape.playing,
		"Gliding should add air without ground friction")
	board.velocity = Vector3.DOWN * 0.2
	board._land()
	_check(not landing.playing, "Gentle contact should be silent")
	board.reset_for_respawn()
	board._execute_jump()
	_check(jump.playing, "Deliberate jump should play its cue")
	var takes := {}
	for speed in [2.0, 8.0, 2.0, 8.0, 2.0, 8.0, 2.0, 8.0]:
		board.velocity = Vector3.DOWN * speed
		board._land()
		var weight := "soft" if speed < 6.0 else "heavy"
		_check(landing.playing and not takes.has(landing.stream) and
			landing.stream.resource_path.contains("land_" + weight), "Landing strength")
		_check(recovery.playing == (weight == "heavy"), "Recovery should accompany only hard touchdowns")
		takes[landing.stream] = true
	var last_landing := landing.stream
	board.ground_contact.emit(4.0, 17.0)
	await create_timer(0.06).timeout
	_check(scrape.playing and scrape.volume_linear > 0.05 and landing.stream == last_landing,
		"Sliding on touchdown should scrape without another impact")
	await create_timer(0.5).timeout
	_check(not scrape.playing, "Scraping should end when contact ends")
	board.ground_contact.emit(4.0, 0.0)
	await create_timer(0.06).timeout
	_check(landing.stream != last_landing and not scrape.playing, "Ground impact without sliding")
	await _check_hover_recovery(board, recovery, hover)

	clock.time_normalized = 0.75
	await create_timer(0.20).timeout
	_check(lights.playing and lights.stream.resource_path.ends_with("light_on.wav"), "Night relay")
	await create_timer(0.55).timeout
	_check(not lights.playing, "Headlights should stay quiet through the night")
	clock.time_normalized = 0.25
	await create_timer(0.2).timeout
	_check(lights.playing and lights.stream.resource_path.ends_with("light_off.wav"), "Dawn relay")

	board._charge = 0.19
	Input.action_press("boost")
	await create_timer(0.1).timeout
	board._update_charge(0.15)
	await create_timer(0.1).timeout
	_check(power.playing and power.stream.resource_path.ends_with("power_loss.wav"), "Low charge warning")
	board.landed.emit(12.0)
	_check(recovery.playing, "A charged board should still catch the rider")
	board._update_charge(1.0)
	await create_timer(0.5).timeout
	_check(power.playing and power.stream.resource_path.ends_with("shutdown.wav") and not cue.playing,
		"Overheat should replace the usual boost vent with shutdown")
	_check(hover.volume_linear < 0.001 and boost.volume_linear < 0.001, "No thrust while overheated")
	_check(not thrust.playing, "Overheat should cut the jet")
	_check(not recovery.playing, "Overheat should cancel the powered reset")
	board.landed.emit(12.0)
	_check(landing.playing and not recovery.playing, "Unpowered landings should keep only the physical impact")
	Input.action_release("boost")
	board._update_charge(0.5)
	await create_timer(0.1).timeout
	_check(hover.volume_linear < 0.001, "Charge alone cannot restart an overheated motor")
	board._update_overheat(GliderPlayer.THRUSTER_OVERHEAT_DURATION)
	await create_timer(0.2).timeout
	_check(power.playing and power.stream.resource_path.ends_with("restart.wav") and hover.volume_linear > 0.1,
		"Restoring propulsion should restart the engine")

	board.landed.emit(12.0)
	board.end_run("test")
	for player: AudioStreamPlayer in sound.get_children():
		_check(not player.playing, "Voice leaked after end of run")
	board.reset_for_respawn()
	await create_timer(0.25).timeout
	_check(hover.playing and not cue.playing and not landing.playing, "Clean respawn")
	board.set_piloted(false)
	await create_timer(0.05).timeout
	_check(not hover.playing, "Unpiloted board should be silent")
	board.set_piloted(true)
	await create_timer(0.05).timeout
	_check(hover.playing and sound.get_child_count() == voices, "Reuse voices when piloting resumes")
	board.end_run("death")
	await create_timer(0.09).timeout
	for player: AudioStreamPlayer in sound.get_children():
		_check(player.playing == (player == destruction), "Only destruction may play on death")
	board.reset_for_respawn()
	await create_timer(0.12).timeout
	_check(not destruction.playing and hover.playing, "Respawn should cut a lingering crash")
	clock.queue_free()
	rig.queue_free()
	await process_frame
	# The audio thread still runs in real time under --fixed-fps.
	OS.delay_msec(220)
	await process_frame
	if not _failed:
		print("Hoverboard audio OK")
	quit(1 if _failed else 0)
