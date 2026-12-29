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


func _check_drone_attack(board: GliderPlayer) -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	_mixer._silence()
	var drone := MachineGunDrone.new()
	world.add_child(drone)
	drone.global_position = board.global_position + Vector3.LEFT * 115.0
	drone.configure(null, board)
	drone._steer(1.0 / 60.0)
	_mixer._process(0.12)
	_check(_active(&"drone_lock").size() == 1 and _active(&"drone_engine").size() == 1
		and _active(&"drone_pursuit").is_empty(), "Hovering gun drone should acquire without thrust")
	drone._begin_charge()
	drone._update_weapons(0.05)
	_check(_active(&"gun_spin").size() == 1 and _active(&"gun_burst").is_empty(),
		"Machine gun should spin up before firing")
	drone.velocity = Vector3.RIGHT * 28.0
	_mixer._process(0.2)
	var drive := _active(&"drone_pursuit")
	_check(drive.size() == 1, "Moving drone should engage pursuit sound")
	if not drive.is_empty():
		var pitch: float = drive[0].pitch_scale
		drone.velocity *= -1.0
		_mixer._process(0.2)
		_check(drive[0].pitch_scale < pitch, "Pitch should fall as the drone recedes")
	drone.velocity = Vector3.ZERO
	_mixer._process(0.2)
	_check(_active(&"drone_pursuit").is_empty(), "Pursuit layer continued in hover")
	drone.free()

	_mixer._silence()
	var missile := MissileDrone.new()
	world.add_child(missile)
	missile.global_position = board.global_position + Vector3.LEFT * 31.0
	missile.configure(null, board)
	missile._update_weapons(1.55)
	_check(_active(&"drone_lock").size() == 1, "Missing missile acquisition")

	# Arm a laser inside the missile's acquisition cooldown.
	var attacker := LaserDrone.new()
	world.add_child(attacker)
	attacker.global_position = board.global_position + Vector3.LEFT * (LaserDrone.LOCK_ON_RANGE_M + 1.0)
	attacker.configure(null, board)
	attacker._update_weapons(0.05)
	_check(_active(&"laser_lock").is_empty(), "Laser alert before tracking started")
	attacker.global_position += Vector3.RIGHT
	attacker._update_weapons(0.05)
	var lock := _active(&"laser_lock")
	_check(lock.size() == 1 and lock[0].emitter == attacker and lock[0].volume_db >= -5.0
		and lock[0].panning_strength < 1.0, "Missing clear laser alert at maximum range")
	_check(_active(&"laser_charge").size() == 1, "Missing capacitor charge")
	EnemyAudio.follow(attacker, &"laser_lock")
	_check(_active(&"laser_lock").size() == 1, "Simultaneous locks stacked")
	missile.free()
	attacker.apply_stun(0.2)
	attacker._update_weapons(0.1)
	_check(_active(&"laser_charge").is_empty() and _active(&"laser_lock").is_empty(),
		"Stun should silence charging and tracking")
	_mixer._process(0.5)
	attacker._stun_left = 0.0
	attacker._update_weapons(3.9)
	_check(_active(&"laser_lock").is_empty(), "Stun replayed or advanced the lock alert")
	attacker._update_weapons(0.1)
	var reminder := _active(&"laser_lock")
	_check(reminder.size() == 1 and reminder[0].volume_db < -5.0, "Missing quieter tracking ping")
	var second := LaserDrone.new()
	world.add_child(second)
	second.global_position = board.global_position + Vector3.RIGHT * 90.0
	second.configure(null, board)
	second._update_weapons(0.05)
	lock = _active(&"laser_lock")
	_check(lock.size() == 1 and lock[0].emitter == second and lock[0].volume_db >= -5.0,
		"A reminder masked the next laser acquisition")
	second.reset_garrison_weapons()
	second.free()
	_mixer._process(0.5)
	attacker._update_weapons(4.0)
	_check(_active(&"laser_warning").size() == 1 and _active(&"laser_lock").is_empty(),
		"Final laser alarm should take over from the tracking pings")
	attacker.take_damage(999)
	_check(_active(&"laser_warning").is_empty() and _active(&"laser_abort").size() == 1,
		"Destroyed emitter should end its warning with a charge collapse")
	attacker.free()

	_mixer._silence()
	var laser := LaserDrone.new()
	world.add_child(laser)
	laser.global_position = board.global_position + Vector3.LEFT * 60.0
	laser._fire_blast_at_point(board.global_position)
	_mixer._process(0.05)
	_check(_active(&"laser_fire").size() == 1 and _active(&"laser_travel").size() == 1
		and _active(&"laser_cool").size() == 1, "Missing laser discharge, travel or cooling")
	var pulse := laser._active_blast as DroneLaserBlast
	laser.free()
	var travel := _active(&"laser_travel")
	if not travel.is_empty():
		var pitch: float = travel[0].pitch_scale
		pulse.advance(0.35)
		_mixer._process(0.05)
		_check(travel[0].global_position.is_equal_approx(pulse.global_position)
			and travel[0].pitch_scale > pitch, "Laser travel should track and rise toward the rider")
	pulse.advance(0.55)
	pulse.advance(0.02)
	_check(_active(&"laser_travel").is_empty() and _active(&"laser_impact").size() == 1,
		"Pulse must end with a single impact even if the emitter is gone")

	for distance: float in [5.0, 1.0]:
		_mixer._silence()
		var round := DroneMgRound.new()
		world.add_child(round)
		round.configure(Vector3.RIGHT, null)
		round._rider = board
		var closest := board.global_position + Vector3.UP + Vector3.BACK * distance
		round.global_position = closest + Vector3.RIGHT
		round._check_flyby(closest - Vector3.RIGHT)
		var near := _active(&"gun_flyby")
		_check(near.size() == int(distance < DroneMgRound.FLYBY_RADIUS_M),
			"Only rounds passing close to the rider should snap")
		if not near.is_empty():
			_check(near.front().global_position.is_equal_approx(closest), "Wrong flyby position")
		round._impact()
		_check(_active(&"gun_sand").size() == 1 and _active(&"gun_pass").is_empty(),
			"Bullet impacts should use sand audio, separate from the aircraft")
	_mixer._silence()
	current_scene = null
	world.free()


func _check_drone_wreckage(at: Vector3) -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var ground := StaticBody3D.new()
	world.add_child(ground)
	var previous := {}
	for i in 3:
		_mixer._silence()
		var drone := CombatDrone.new()
		world.add_child(drone)
		drone.global_position = at + Vector3.UP * 8.0
		drone.take_damage(999, Vector3.RIGHT)
		var falling := _active(&"drone_fall")
		_check(falling.size() == 1 and _active(&"drone_debris_hit").is_empty(),
			"Expected a single falling turbine and no premature ground impacts")
		if falling.is_empty():
			continue
		var shard := falling[0].emitter as RigidBody3D
		_check(shard != null, "Falling sound should follow a piece of wreckage")
		if shard == null:
			continue
		shard.global_position = at + Vector3.RIGHT * 9.0
		shard.linear_velocity = Vector3.DOWN * 8.0
		shard.body_entered.emit(ground)
		_check(_active(&"drone_fall").is_empty(), "Falling turbine continued on the ground")
		for cue: StringName in [&"drone_death", &"drone_fall", &"drone_debris_hit"]:
			var voices := falling if cue == &"drone_fall" else _active(cue)
			_check(voices.size() == 1, "Expected one %s sound" % cue)
			if voices.is_empty():
				continue
			var voice: EnemyAudio.Voice = voices.front()
			_check(EnemyAudio.DRONE_CLIPS[cue].has(voice.stream) and voice.stream != previous.get(cue),
				"Wrong or repeated recording for %s" % cue)
			previous[cue] = voice.stream
			if cue == &"drone_debris_hit":
				_check(not voice.attached and voice.global_position.is_equal_approx(shard.global_position),
					"Landing should play at the actual impact point")
	_mixer._silence()
	current_scene = null
	world.free()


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
	_check(flight.size() == 1, "Missing leaper air rush")
	if not flight.is_empty():
		var pitch: float = flight[0].pitch_scale
		var gain: float = flight[0].volume_linear
		leaper.global_position = from - right * 15.0
		await create_timer(0.12).timeout
		_check(flight[0].global_position.is_equal_approx(leaper.global_position)
			and flight[0].volume_linear > gain and flight[0].pitch_scale < pitch
			and pitch - flight[0].pitch_scale < 0.15,
			"Leaper approach should get louder with a subtle drop in pitch")
	leaper.queue_free()
	await create_timer(0.12).timeout
	_check(_active(&"leaper_charge").is_empty() and _active(&"leaper_fly").is_empty(),
		"Warning continued after death")

	var missile := DroneRocket.new()
	viewport.add_child(missile)
	missile.set_physics_process(false)
	missile.global_position = from + right * 20.0
	EnemyAudio.follow(missile, &"rocket_incoming")
	await create_timer(0.1).timeout
	_check(_active(&"rocket_incoming").size() == 1, "Missing drone missile whistle")
	missile._begin_pass_through()
	missile.global_position = from - right * 5.0
	await create_timer(0.1).timeout
	var flyby := _active(&"rocket_flyby")
	_check(flyby.size() == 1 and flyby[0].global_position.is_equal_approx(missile.global_position)
			and _active(&"rocket_incoming").is_empty() and _active(&"rocket_impact").is_empty(),
			"A drone miss should fly past the listener without exploding")
	missile.queue_free()
	await create_timer(0.12).timeout
	_check(_active(&"rocket_flyby").is_empty(), "Flyby continued after missile removal")
	_check_drone_attack(board)
	_check_drone_wreckage(from)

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
