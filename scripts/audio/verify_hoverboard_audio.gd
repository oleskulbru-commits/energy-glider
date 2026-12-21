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


func _initialize() -> void:
	paused = true
	var rig := RIG.instantiate()
	root.add_child(rig)
	var board := rig.get_node("Glider") as GliderPlayer
	var sound := board.get_node("HoverboardAudio")
	var sail := board.get_node("Visual/GliderSkin/SailAnimController") as SailAnimController
	# Keep the real input, animation and audio clocks. Supply repeatable velocities.
	board.freeze = true
	board.set_physics_process(false)
	await process_frame
	await process_frame
	_check(AudioServer.get_bus_index(&"Hoverboard") >= 0, "Missing Hoverboard bus")
	var steering_bus := AudioServer.get_bus_index(&"Steering")
	_check(steering_bus >= 0 and AudioServer.get_bus_send(steering_bus) == &"Hoverboard",
		"Steering should follow the board volume")
	for player: AudioStreamPlayer in sound.get_children():
		var steering := player.name in [&"MastSteer", &"SolarTension"]
		_check(player.bus == (&"Steering" if steering else &"Hoverboard"), "Incorrect bus for %s" % player.name)
		_check(not player.playing, "Voice active under startup menu")
	paused = false
	await create_timer(0.45).timeout
	var hover := sound.get_node("Hover") as AudioStreamPlayer
	var turbine := sound.get_node("Turbine") as AudioStreamPlayer
	var sand := sound.get_node("Sand") as AudioStreamPlayer
	var rush := sound.get_node("TunnelRush") as AudioStreamPlayer
	var voice_count := sound.get_child_count()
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
	_check_sail_mix(deploy, "deploy")
	_check_sail_mix(retract, "retract")
	for player in [hover, turbine, sand, wind, rush, brake, boost, motor, film]:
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
	_check(turbine.pitch_scale > idle_pitch and wind.volume_linear > 0.08, "Acceleration")
	var cruise_sand := sand.volume_linear
	_check(cruise_sand > 0.1, "Sand should rise with speed")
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
	Input.action_press("strafe_left")
	await create_timer(0.4).timeout
	_check(not deploy.playing and sail.get_sail_state() == &"sail_down", "Cancel interrupted deployment")
	_check(sand.volume_linear > cruise_sand, "Carving should raise sand")
	# The rider finishes the entry animation before the strafe starts to lean the mast.
	await create_timer(0.5).timeout
	_check(motor.volume_linear > 0.02 and film.volume_linear < 0.005, "Only mast moves when folded")
	Input.action_release("strafe_left")
	Input.action_press("move_forward")
	await create_timer(0.95).timeout
	_check(sail.get_sail_state() == &"sail_up", "Full sail deployment")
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
	board.velocity = Vector3.ZERO
	await create_timer(0.55).timeout
	_check(brake.volume_linear < 0.001, "Brake should go quiet at rest")
	Input.action_release("brake")

	board.velocity = Vector3.FORWARD * 24.0
	board._detach_from_crest_lip()
	await create_timer(0.45).timeout
	_check(not jump.playing and sand.volume_linear < 0.001 and wind.volume_linear > 0.2,
		"Coasting off a crest should fade sand without firing jump")
	board.velocity = Vector3.DOWN * 0.2
	board._land()
	_check(not landing.playing, "Gentle contact should be silent")
	board.reset_for_respawn()
	board._execute_jump()
	_check(jump.playing, "Deliberate jump should play its cue")
	var takes := {}
	for speed in [2.0, 8.0, 2.0, 8.0]:
		board.velocity = Vector3.DOWN * speed
		board._land()
		var weight := "soft" if speed < 6.0 else "heavy"
		_check(landing.playing and not takes.has(landing.stream) and
			landing.stream.resource_path.contains("land_" + weight), "Landing strength")
		takes[landing.stream] = true

	board.velocity = Vector3.FORWARD * 24.0
	board._wind.advance(1.0, 0.5)
	await create_timer(0.3).timeout
	_check(rush.volume_linear > 0.3 and rush.pitch_scale < wind.pitch_scale, "Deep tunnel rush")
	board._wind.advance(0.0, 0.6)
	await create_timer(0.5).timeout
	_check(rush.volume_linear < 0.001 and board.get_active_wind_bonus() > 0.0, "Rush fades before momentum")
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
	_check(hover.playing and sound.get_child_count() == voice_count, "Reuse voices when piloting resumes")
	rig.queue_free()
	await process_frame
	# The audio thread still runs in real time under --fixed-fps.
	OS.delay_msec(220)
	await process_frame
	if not _failed:
		print("Hoverboard audio OK")
	quit(1 if _failed else 0)
