extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/player/verify_critical_health.gd
const RIG := preload("res://scenes/player/player_rig.tscn")
const AudioTeardown := preload("res://scripts/test/audio_teardown.gd")

var _failed := false
var _rig: PlayerRig
var _feedback: PlayerDamageFeedback
var _hud: GliderHUD
var _original := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	GameSettings.preferences["reduced"] = false
	for channel in [&"SFX", &"Music", &"UI", &"Master"]:
		var index := AudioServer.get_bus_index(channel)
		_original[channel] = AudioServer.get_bus_effect_count(index)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(&"SFX"), -6.0)
	AudioServer.set_bus_volume_db(0, -80.0)
	_rig = RIG.instantiate()
	root.add_child(_rig)
	var board := _rig.get_glider()
	board.freeze = true
	board.get_node("HoverboardAudio").set_process(false)
	_hud = _rig.get_node("GliderHUD")
	_feedback = _rig.get_node("PlayerDamageFeedback")
	var health := _rig.get_node("PlayerHealth") as PlayerHealth
	var heart := _feedback._heartbeat
	var smoke := _feedback._smoke
	await process_frame
	_check_clear("Spawn")
	_check(smoke.get_parent() == _feedback._sparks.get_parent() and smoke.local_coords,
		"Smoke and sparks should follow the same animated deck")
	health.take_damage(37)
	_check_clear("13 of 50 HP")
	health.take_damage(1)
	_feedback._process(0.1)
	_check(heart.playing and heart.bus == &"SFX" and smoke.emitting, "Critical health should smoke and beat")
	_check(_desaturation() > 0.0 and _desaturation() < 1.0, "Critical health should fade out color")
	var intro := heart.volume_linear
	var player := heart.get_stream_playback()
	var sample := heart.stream as AudioStreamWAV
	_check(sample.loop_mode == AudioStreamWAV.LOOP_FORWARD
		and is_equal_approx(sample.get_length(), 2.0 * heart.PERIOD), "Heartbeat should loop on two beats")
	_check_mix(true)
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 1.5
	var bus := AudioServer.get_bus_index(&"SFX")
	AudioServer.add_bus_effect(bus, tap)
	await create_timer(0.64).timeout
	var peak := 0.0
	for frame in tap.get_buffer(tap.get_frames_available()):
		peak = maxf(peak, absf(frame.x))
	_check(peak > 0.03 and heart.volume_linear > intro, "Heartbeat should fade in and reach the game mix")
	_check(_hud._laser_hit_hue.visible and _hud._laser_hit_hue.color.a == 0.0
		and _hud._critical_pulse > 0.0, "The warning must outlive the hit flash")
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)
	_check(_desaturation() == 1.0, "Color should stay drained between beats")
	if DisplayServer.get_name() != "headless":
		await _verify_colors()
	var cutoff := heart._filter.cutoff_hz
	var tempo := heart.pitch_scale
	var normal_smoke := smoke.amount_ratio
	health.take_damage(9)
	_feedback._process(0.2)
	_check(heart.get_stream_playback() == player and heart.pitch_scale > tempo and heart._filter.cutoff_hz < cutoff,
		"Lower HP should intensify the same loop and deepen the filter")
	_check_mix(true)
	GameSettings.preferences["reduced"] = true
	_feedback._process(0.2)
	var reduced := _hud._critical_pulse
	await create_timer(0.15).timeout
	_check(reduced > 0.0 and reduced < 0.2 and reduced == _hud._critical_pulse and smoke.amount_ratio < normal_smoke,
		"Reduced effects should keep a steady faint rim and thin the smoke")
	_check(_desaturation() == 1.0, "Pulse strength should not change desaturation")
	GameSettings.preferences["reduced"] = false
	paused = true
	_check_clear("Pause")
	paused = false
	_feedback._process(0.3)
	_check_mix(true)
	health.heal(10)
	_feedback._process(0.1)
	_check(not smoke.emitting and heart.playing and heart.volume_linear < 0.4, "Recovery should release gradually")
	_check(_desaturation() > 0.0 and _desaturation() < 1.0, "Recovery should fade color back in")
	_feedback._process(0.5)
	_check_clear("Recovery")
	health.take_damage(2)
	_feedback._process(0.3)
	health.heal(5)
	paused = true
	_check_clear("Heal on tower entry")
	paused = false
	health.take_damage(6)
	_feedback._process(0.3)
	board.end_run("stopped")
	_check_clear("Run end with HP left")
	board.reset_for_respawn()
	health.reset_full()
	_check_clear("Respawn")
	health.take_damage(45)
	_feedback._process(0.3)
	_check_mix(true)
	var audio := AudioTeardown.new()
	audio.track(_rig)
	_rig.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	_check_mix(false)
	if not _failed:
		print("Critical health feedback verification passed.")
	quit(int(_failed))


func _check_clear(stage: String) -> void:
	_check(not _feedback._smoke.emitting and not _feedback._heartbeat.playing and _hud._critical_pulse == 0.0,
		stage + " should clear the critical health warning")
	_check(_desaturation() == 0.0, stage + " should restore normal color")
	_check_mix(false)


func _desaturation() -> float:
	var value: Variant = _hud._laser_hit_hue.material.get_shader_parameter(&"desaturation")
	return value if value != null else 0.0


func _verify_colors() -> void:
	# Sample the clear center of the actual warning shader, away from the red rim.
	var view := SubViewport.new()
	view.disable_3d = true
	view.size = Vector2i(160, 64)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	root.add_child(view)
	var colors := [Color("ec2325"), Color("c86242"), Color("a76c69"), Color("39cf6b"), Color("3079cd")]
	for i in colors.size():
		var swatch := ColorRect.new()
		swatch.position = Vector2(50 + i * 12, 0)
		swatch.size = Vector2(12, 64)
		swatch.color = colors[i]
		view.add_child(swatch)
	var overlay := ColorRect.new()
	overlay.size = view.size
	overlay.color = _hud._laser_hit_hue.color
	overlay.material = _hud._laser_hit_hue.material
	view.add_child(overlay)
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	for i in colors.size():
		var pixel := image.get_pixel(56 + i * 12, 32)
		if i == 0:
			_check(pixel.r > 0.85 and pixel.g < 0.2 and pixel.b < 0.2, "Red warnings should retain color")
		else:
			_check(pixel.s < 0.02 and pixel.v > 0.15, "Sand, haze, green and sky should turn gray")
	view.free()


func _check_mix(active: bool) -> void:
	for channel: StringName in _original:
		var bus := AudioServer.get_bus_index(channel)
		var expected: int = _original[channel]
		var filtered := active and channel in [&"SFX", &"Music"]
		_check(AudioServer.get_bus_effect_count(bus) == expected + int(filtered), "Wrong effect count on " + channel)
		if filtered:
			_check(AudioServer.get_bus_effect(bus, expected) == _feedback._heartbeat._filter,
				"Missing critical health filter on " + channel)
	_check(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"SFX")) == -6.0, "Changed player volume")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
