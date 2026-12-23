extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_master_mix.gd

var _tone := AudioStreamWAV.new()
var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _play(bus: StringName, db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = _tone
	player.bus = bus
	player.volume_db = db
	root.add_child(player)
	player.play()
	return player


func _tap(bus: StringName, slot := -1) -> AudioEffectCapture:
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 2.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), capture, slot)
	return capture


func _peak_db(capture: AudioEffectCapture, tail_only := false) -> float:
	var frames := capture.get_buffer(capture.get_frames_available())
	var tail := int(AudioServer.get_mix_rate() * 0.1)
	_check(frames.size() >= tail and capture.get_discarded_frames() == 0, "Incomplete mix capture")
	var peak := 0.0
	for i in range(maxi(0, frames.size() - tail) if tail_only else 0, frames.size()):
		peak = maxf(peak, maxf(absf(frames[i].x), absf(frames[i].y)))
	return linear_to_db(peak)


func _initialize() -> void:
	await process_frame
	# Ignore saved slider values. Capture before the Master fader and silence the output.
	AudioServer.set_bus_layout(preload("res://default_bus_layout.tres"))
	AudioServer.set_bus_volume_db(0, -80.0)
	_tone.mix_rate = 44100
	_tone.format = AudioStreamWAV.FORMAT_16_BITS
	_tone.loop_end = 4410
	_tone.loop_mode = AudioStreamWAV.LOOP_FORWARD
	var data := PackedByteArray()
	data.resize(_tone.loop_end * 2)
	for i in _tone.loop_end:
		data.encode_s16(i * 2, roundi(32767.0 * 0.7 * sin(TAU * 440.0 * i / _tone.mix_rate)))
	_tone.data = data

	var input := _tap(&"Master", 0)
	var output := _tap(&"Master")
	var overload := _play(&"SFX", 9.0)
	await create_timer(0.35).timeout
	overload.stop()
	await create_timer(0.25).timeout
	_check(_peak_db(input) > 5.0, "Test did not overload the master")
	_check(absf(_peak_db(output) + 1.5) < 0.1, "Master limiter missed its peak ceiling")

	var weapons := _tap(&"Weapons")
	var fire := _play(&"Weapons", -12.0)
	await create_timer(0.55).timeout
	var dry := _peak_db(weapons, true)
	_check(absf(_peak_db(output, true) - _peak_db(input, true)) < 0.3,
		"Limiter failed to recover after overload")
	var voice := _play(&"Dialogue", -6.0)
	await create_timer(0.45).timeout
	var ducked := _peak_db(weapons, true)
	_check(ducked > dry - 12.0 and ducked < dry - 2.0, "Gunfire should dip under dialogue")
	voice.stop()
	await create_timer(1.0).timeout
	_check(absf(_peak_db(weapons, true) - dry) < 1.0, "Gunfire did not recover after speech")
	fire.stop()
	if not _failed:
		print("Master mix verification passed")
	quit(int(_failed))
