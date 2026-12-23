extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_eon_audio.gd
const WORLD := preload("res://scenes/game_world.tscn")
const EonAudio := preload("res://scripts/audio/eon_audio.gd")

var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _initialize() -> void:
	await process_frame
	GameSettings.save_path = "user://verify_eon_audio.cfg"
	for field: AudioStreamWAV in EonAudio.FIELDS:
		_check(field.loop_mode == AudioStreamWAV.LOOP_FORWARD and field.loop_begin == 0
				and field.loop_end == 8 * field.mix_rate - 1,
				"Expected the complete eight-second loop for " + field.resource_path)
	for clip: AudioStreamWAV in EonAudio.PICKUPS + [EonAudio.DROP]:
		_check(clip.loop_mode == AudioStreamWAV.LOOP_DISABLED, "Looping event " + clip.resource_path)
	await _run(false)
	await _run(true)
	if not _failed:
		print("E.O.N. audio OK, quiet death screen, recoveries and missed pickups")
	quit(int(_failed))


func _run(miss_recovery: bool) -> void:
	var world := WORLD.instantiate()
	for child in world.get_children():
		if child.name not in [&"EonAudio", &"PlayerRig", &"EonDirector"]:
			child.free()
	var sound := world.get_node("EonAudio") as EonAudio
	var director := world.get_node("EonDirector") as EonDirector
	var board := world.get_node("PlayerRig/Glider") as GliderPlayer
	director.death_overlay_delay_sec = 0.32
	director.death_fade_lead_sec = 0.05
	root.add_child(world)
	board.freeze = true
	board.set_physics_process(false)
	for i in 120:
		if director.startup_complete:
			break
		await process_frame
	_check(director.startup_complete, "E.O.N. startup timed out")
	_check(sound._field.bus == &"SFX" and sound._contact.bus == &"SFX",
			"Wrong E.O.N. audio buses")
	if miss_recovery:
		director.kill_player_for_debug()
		await _check_death_screen(director)
		_check(not sound._contact.playing, "Death before first pickup")
		director.request_try_again()

	for stage in 3:
		var point := director.get_eon_position()
		board.freeze = true
		board.set_physics_process(false)
		board.global_position = point + Vector3.RIGHT * 120.0
		await create_timer(0.28).timeout
		_check(not sound._field.playing, "Distant field should be silent")
		board.global_position = point + Vector3.RIGHT * 60.0
		await create_timer(0.16).timeout
		var far := sound._field.volume_linear
		_check(sound._field.playing and sound._field.stream == EonAudio.FIELDS[stage]
				and sound._field.global_position.is_equal_approx(point), "Wrong field at stage %d" % stage)
		board.global_position = point + Vector3.RIGHT * 12.0
		await create_timer(0.14).timeout
		_check(far > 0.0 and sound._field.volume_linear > far, "Missing proximity response")
		var carried := not (miss_recovery and stage == 1)
		if carried:
			board.global_position = point
			await create_timer(0.31).timeout
			_check(director.is_run_active() and not sound._field.playing and not sound.is_processing(),
					"Field continued after pickup")
			_check(sound._contact.playing and sound._contact.stream == EonAudio.PICKUPS[stage],
					"Wrong pickup at stage %d" % stage)
		director.kill_player_for_debug()
		if carried and stage < 2:
			_check(sound._contact.playing and sound._contact.stream == EonAudio.DROP, "Missing drop")
		else:
			_check(not sound._contact.playing, "Dropped an unheld or depleted core")
		await _check_death_screen(director)
		_check(not sound._field.playing, "Field continued on the death screen")
		director.request_try_again()
		if stage < 2:
			_check(not sound._contact.playing, "Contact cue leaked into retry")
		else:
			_check(director.integrity == 0 and director.awaiting_death_choice
					and not sound.is_processing(), "Depleted core reactivated")
	# The glider's destruction sound can still be playing.
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(world)
	world.queue_free()
	await process_frame
	_check(await audio.wait_for_release(self), "E.O.N. audio survived teardown")


func _check_death_screen(director: EonDirector) -> void:
	# The crash and drop can still be playing on SFX during this shortened delay.
	var bus := AudioServer.get_bus_index(&"UI")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	var slot := AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus, capture)
	await create_timer(director.death_overlay_delay_sec + 0.15).timeout
	var frames := capture.get_buffer(capture.get_frames_available())
	AudioServer.remove_bus_effect(bus, slot)
	_check(director.awaiting_death_choice, "Death screen did not open")
	_check(not frames.is_empty() and capture.get_discarded_frames() == 0, "Incomplete UI capture")
	for frame in frames:
		if not frame.is_zero_approx():
			_check(false, "Opening the death screen played a UI sound")
			break
