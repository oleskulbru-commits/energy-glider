extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_enemy_audio.gd
const RIG := preload("res://scenes/player/player_rig.tscn")
const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
var _failed := false
var _mixer: EnemyAudio


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _active(cue: StringName) -> Array:
	return _mixer._voices.filter(func(v): return v.cue == cue and not v.fading)


func _check_swarm_clips(crawler: SwarmPill, other: SwarmPill) -> void:
	for cue: StringName in EnemyAudio.SWARM_CLIPS:
		var takes: Array = EnemyAudio.SWARM_CLIPS[cue]
		var loop := EnemyAudio.LOOP_CAPS.has(cue)
		var mode := AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
		for clip: AudioStreamWAV in takes:
			_check(clip.loop_mode == mode and not clip.stereo and clip.mix_rate == 48000
				and clip.format == AudioStreamWAV.FORMAT_16_BITS and clip.get_length() > 0,
				"Bad swarm import for %s" % cue)
		if loop:
			continue
		var previous: AudioStream
		for i in 4:
			_mixer._silence()
			EnemyAudio.play(crawler, cue, crawler.global_position)
			var active := _active(cue)
			_check(active.size() == 1, "Missing crawler sound %s" % cue)
			if active.is_empty():
				continue
			var v: EnemyAudio.Voice = active.front()
			_check(takes.has(v.stream) and (takes.size() == 1 or previous != v.stream),
				"Wrong or immediately repeated swarm sound %s" % cue)
			_check(not v.attached and v.emitter == null, "Crawler one-shot was attached")
			previous = v.stream
		_mixer._silence()
		EnemyAudio.play(other, cue, other.global_position)
		var shared := _active(cue)
		_check(shared.size() == 1 and shared[0].stream == _mixer._clips[cue]
			and shared[0].attenuation_filter_db == shared[0].default_filter_db,
			"Swarm sound leaked to another insect")
	_mixer._silence()


func _initialize() -> void:
	# Reproduce the gameplay viewport and its camera, without loading terrain.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 360)
	root.add_child(viewport)
	var rig := RIG.instantiate() as PlayerRig
	viewport.add_child(rig)
	await process_frame
	await process_frame
	var board := rig.get_glider()
	board.freeze = true
	board.set_physics_process(false)
	_mixer = rig.get_node("EnemyAudio")
	var bus := AudioServer.get_bus_index(&"Enemies")
	if bus < 0 or _mixer == null or not viewport.audio_listener_enable_3d:
		push_error("Missing enemy audio bus, listener or mixer")
		quit(1)
		return
	for cue in EnemyAudio.CUES:
		var clip := _mixer._clips[cue]
		var mode := AudioStreamWAV.LOOP_FORWARD if EnemyAudio.LOOP_CAPS.has(cue) else AudioStreamWAV.LOOP_DISABLED
		_check(clip != null and clip.loop_mode == mode and not clip.stereo and clip.get_length() > 0,
			"Missing or incorrectly imported enemy clip %s" % cue)
	_check(is_equal_approx(_mixer._clips[&"laser_charge"].get_length(), LaserDroneTelegraph.SHRINK_SEC)
		and is_equal_approx(_mixer._clips[&"laser_warning"].get_length(), LaserDroneTelegraph.BLINK_SEC),
		"Laser warnings do not match the reticle")

	var capture := AudioEffectCapture.new()
	var slot := AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus, capture)
	var from := board.global_position
	var right := viewport.get_camera_3d().global_basis.x
	var leaper := Node3D.new()
	viewport.add_child(leaper)
	leaper.global_position = from + right * 225.0
	EnemyAudio.follow(leaper, &"leaper_charge")
	await create_timer(0.27).timeout
	var levels := Vector2.ZERO
	for frame in capture.get_buffer(capture.get_frames_available()):
		levels += frame.abs()
	_check(levels.y > 0.001 and levels.y > levels.x, "Distant leaper should be audible on the right")
	AudioServer.remove_bus_effect(bus, slot)
	EnemyAudio.stop(leaper, &"leaper_charge")
	leaper.global_position = from + right * 130.0
	EnemyAudio.follow(leaper, &"leaper_fly")
	await create_timer(0.12).timeout
	var flight := _active(&"leaper_fly")
	_check(flight.size() == 1, "Missing flight whistle")
	if not flight.is_empty():
		var pitch: float = flight[0].pitch_scale
		var gain: float = flight[0].volume_linear
		leaper.global_position = from - right * 15.0
		await create_timer(0.12).timeout
		_check(flight[0].global_position.is_equal_approx(leaper.global_position)
			and flight[0].pitch_scale < pitch and flight[0].volume_linear > gain,
			"Flight sound should track the approach")
	leaper.queue_free()
	await create_timer(0.12).timeout
	_check(_active(&"leaper_charge").is_empty() and _active(&"leaper_fly").is_empty(),
		"Warning continued after death")

	var bugs: Array[SwarmPill] = []
	for i in 24:
		var bug: SwarmPill = CRAWLER.instantiate() if i == 0 else SwarmPill.new()
		viewport.add_child(bug)
		bug.set_physics_process(false)
		bug.global_position = from + right * (i + 1)
		EnemyAudio.follow(bug, &"crawler_scuttle")
		bugs.append(bug)
	_check_swarm_clips(bugs[0], bugs[1])
	await create_timer(0.18).timeout
	_check(not _active(&"crawler_scuttle").any(func(v): return v.emitter == bugs[0]),
		"Idle crawler should be silent")
	bugs[0].velocity = Vector3.LEFT * 6.0
	await create_timer(0.18).timeout
	var voices := _active(&"crawler_scuttle")
	_check(voices.size() == 3, "Crowd exceeded its three scuttle voices")
	for voice in voices:
		_check(bugs.find(voice.emitter) in [0, 1, 2] and voice.playing, "Expected nearest insects")
		var expected := _mixer._clips[&"crawler_scuttle"]
		if voice.emitter == bugs[0]:
			expected = EnemyAudio.SWARM_CLIPS[&"crawler_scuttle"][0]
		_check(voice.stream == expected, "Wrong scuttle recording for this insect")
	bugs[0].apply_stun(1.0)
	await create_timer(0.18).timeout
	_check(_active(&"crawler_scuttle").any(func(v): return v.emitter == bugs[3]),
		"Next insect should take the stunned insect's place")
	paused = true
	await process_frame
	for voice in _active(&"crawler_scuttle"):
		_check(voice.stream_paused, "Enemy movement continued during pause")
	paused = false

	EnemyAudio.play(board, &"bug_hit", from + right * 300.0)
	_check(_active(&"bug_hit").is_empty(), "Distant impact acquired a voice")
	for i in 40:
		EnemyAudio.play(bugs[0], &"rocket_impact", from)
	EnemyAudio.play(bugs[0], &"bug_death", from)
	bugs[0].queue_free()
	await create_timer(0.1).timeout
	_check(_active(&"bug_death").any(func(v): return v.playing and EnemyAudio.SWARM_CLIPS[&"bug_death"].has(v.stream)),
		"Crawler death cut off on despawn")
	_check(_active(&"rocket_impact").size() == 1, "Expected one detached impact for a simultaneous volley")
	board.end_run("test")
	_check(_mixer._voices.all(func(v): return not v.playing), "Enemy audio leaked past run end")
	viewport.queue_free()
	await create_timer(0.21).timeout
	if not _failed:
		print("Enemy audio OK")
	quit(int(_failed))
