extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_eve_dialogue.gd
const World := preload("res://scenes/game_world.tscn")
const Dialogue := preload("res://scripts/audio/eve_dialogue.gd")
const Playback := preload("res://scripts/audio/eve_playback.gd")
const Crawler := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const P := Playback.Priority
const OPENERS := ["eon_1.wav", "eon_4.wav"]
var failed := false
var voice: Playback


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _hearing(cue: String) -> bool:
	return voice.speech.playing and voice.speech.stream.resource_path.get_file().begins_with(cue + "_")


func _reacting(cue: String) -> bool:
	return voice.reaction.playing and voice.reaction.stream.resource_path.get_file().begins_with(cue + "_")


func _after_gap() -> void:
	voice.speech.stop()
	voice.reaction.stop()
	voice.clock += Playback.GAP + 0.1


func _verify_openers() -> void:
	var seen := {}
	var state := voice.rng.state
	for trial in 32:
		voice.rng.seed = trial
		var first := voice._take(&"eon")
		seen[first.resource_path.get_file()] = true
		_check(voice._take(&"eon") != first, "Retry repeated the opening take")
		voice._remaining.erase(&"eon")
		voice._last.erase(&"eon")
	voice.rng.state = state
	_check(seen.size() == OPENERS.size() and seen.has_all(OPENERS), "Unexpected openers: %s" % seen)


func _verify_crawler_encounter(world: Node, eve: Dialogue, origin: Vector3) -> void:
	var level := eve._level
	level.current_level = 1
	var leaper := LeaperPill.new()
	world.add_child(leaper)
	leaper.global_position = origin + Vector3.RIGHT * 4.0
	eve._enemies()
	_check(voice._pending.is_empty(), "Leaper queued the first crawler line")

	var crawler := Crawler.instantiate() as SwarmPill
	world.add_child(crawler)
	crawler.global_position = origin + Vector3.RIGHT * 12.0
	eve._enemies()
	_check(voice._pending.size() == 1 and voice._pending[0].cue == &"crawler", "Missing crawler introduction")
	crawler.global_position += Vector3.RIGHT * 50.0
	eve._enemies()
	_check(voice._pending.is_empty() and not eve._crawler_seen, "Leaper kept a stale crawler line alive")

	crawler.global_position = origin + Vector3.RIGHT * 12.0
	level.current_level = 7
	eve._enemies()
	_check(voice._pending.is_empty(), "First crawler after a late retry queued an introduction in level 7")

	level.current_level = 1
	eve._enemies()
	_check(voice._pending.size() == 1, "Crawler introduction should wait for the current speech")
	level.current_level = 2
	level.level_changed.emit(2)
	_check(voice._pending.is_empty(), "Queued crawler introduction survived leaving level 1")

	_after_gap()
	level.current_level = 1
	eve._enemies()
	voice._process(0.02)
	_check(_hearing("crawler") and eve._crawler_seen, "First real crawler encounter was lost")
	_after_gap()
	eve._enemies()
	_check(voice._pending.is_empty(), "Crawler introduction repeated in level 1")
	crawler.free()
	leaper.free()


func _initialize() -> void:
	await process_frame
	# Keep the real scene bindings and menus but don't build the desert for this test.
	var world := World.instantiate()
	for node in world.get_children():
		if node.name not in [&"EveDialogue", &"PlayerRig", &"DayNightCycle", &"LevelProgress",
			&"EonDirector", &"BossDirector", &"RunDamageStats", &"RunUpgradeState", &"UpgradeTowerMenu"]:
			node.free()
	root.add_child(world)
	var eve := world.get_node("EveDialogue") as Dialogue
	var rig := world.get_node("PlayerRig") as PlayerRig
	var board := rig.get_glider()
	board.freeze = true
	board.set_physics_process(false)
	var eon := world.get_node("EonDirector") as EonDirector
	eon.set_process(false)
	var sun := world.get_node("DayNightCycle") as DayNightCycle
	sun.set_process(false)
	var menu := world.get_node("UpgradeTowerMenu") as UpgradeTowerMenu
	var hp := rig.get_node("PlayerHealth") as PlayerHealth
	var boss := world.get_node("BossDirector") as BossDirector
	boss.set_process(false)
	var level := world.get_node("LevelProgress") as LevelProgress
	level.set_physics_process(false)
	voice = eve.voice
	voice.rng.seed = 521
	var bus := AudioServer.get_bus_index(&"Dialogue")
	var music := AudioServer.get_bus_index(&"MusicUnderDialogue")
	_check(bus >= 0 and music >= 0, "Missing voice or music bus")
	var count := 0
	for cue in voice._pools:
		var seen := {}
		for clip: AudioStreamWAV in voice._pools[cue]:
			count += 1
			_check(clip.loop_mode == AudioStreamWAV.LOOP_DISABLED and clip.get_length() > 0.18
				and clip.format == AudioStreamWAV.FORMAT_16_BITS, "Bad voice asset: " + clip.resource_path)
			var take := voice._take(cue) if cue not in Playback.FIRST else clip
			_check(not seen.has(take), "Repeated take: " + cue)
			seen[take] = true
	_check(count == 101, "Expected 101 Eve assets")
	_verify_openers()
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 0.5
	AudioServer.add_bus_effect(bus, capture)
	await create_timer(0.12).timeout
	_check(not voice.speech.playing, "Spoke before pickup")
	eon.eon_collected.emit()
	await create_timer(0.32).timeout
	var opener := voice.speech.stream
	_check(_hearing("eon") and opener.resource_path.get_file() in OPENERS, "Wrong opening")
	var peak := 0.0
	for sample in capture.get_buffer(capture.get_frames_available()):
		peak = maxf(peak, sample.abs().x)
	_check(peak > 0.001 and peak < 1.0, "Expected audible dialogue without clipping")
	_check(AudioServer.get_bus_volume_db(music) < -5.0, "Music not lowered")
	hp.take_damage(2)
	_check(_hearing("eon") and _reacting("light"), "Damage during the opening must still be audible")
	_check(voice.reaction.volume_db < 0.0, "Groan should be quieter under dialogue")
	var first := voice.reaction.stream
	hp.take_damage(2)
	_check(voice.reaction.stream == first, "Same-frame hit erased the first cry before it could play")
	eon.eon_collected.emit()
	_check(voice._pending.is_empty(), "Pickup retriggered")
	eve._check_power()
	_check(voice._pending.is_empty(), "Empty starting reserve triggered a warning")
	var visitor := CombatDrone.new()
	world.add_child(visitor)
	visitor.global_position = board.global_position + Vector3.RIGHT * 80
	eve._enemies()
	_check(voice._pending.size() == 1, "Drone should wait during opening")
	visitor.free()
	eve._enemies()
	_check(voice._pending.is_empty() and not eve._drone_seen, "Stale drone callout")
	paused = true
	var clock := voice.clock
	await create_timer(0.10).timeout
	_check(voice.clock == clock and voice.speech.stream_paused and voice.reaction.stream_paused, "Pause leaked")
	paused = false
	await create_timer(0.33).timeout
	_check(_hearing("eon") and _reacting("light") and voice.reaction.stream != first,
		"Each same-frame hit should get its own take under dialogue")
	voice.speech.stop()
	voice.request(&"speed", P.TRAVEL)
	_check(not voice.speech.playing, "Ignored 20-second gap")
	voice.reaction.stop()
	await create_timer(1.0).timeout
	hp.take_damage(0)
	hp.invulnerable = true
	hp.take_damage(2)
	hp.invulnerable = false
	_check(not voice.reaction.playing, "Blocked damage triggered a groan")
	voice.react(&"effort")
	_check(_reacting("effort"), "Missing exertion before hit")
	hp.take_damage(2)
	_check(_reacting("light") and voice.reaction.stream != first, "Hit should override exertion and vary")
	capture.clear_buffer()
	await create_timer(0.32).timeout
	peak = 0.0
	for sample in capture.get_buffer(capture.get_frames_available()):
		peak = maxf(peak, sample.abs().x)
	_check(peak > 0.001 and peak < 1.0, "Missing or clipped damage groan")
	hp.take_damage(8)
	_check(_reacting("heavy"), "A rapid heavy hit should interrupt the light groan's tail")
	hp.apply_laser_burn()
	for tick in 2:
		var previous := voice.reaction.stream
		var before := hp.get_current()
		await create_timer(PlayerHealth.LASER_BURN_TICK_SEC + 0.05).timeout
		_check(hp.get_current() == before - PlayerHealth.LASER_BURN_DAMAGE and
			_reacting("light") and voice.reaction.stream != previous, "Silent burn tick %d" % (tick + 1))
	AudioServer.remove_bus_effect(bus, 0)
	hp.reset_full()
	_after_gap()
	voice.request(&"speed", P.TRAVEL)
	_check(_hearing("speed"), "Failed to play traversal")
	hp.take_damage(40)
	voice._process(0.02)
	_check(_reacting("heavy") and not _hearing("critical"), "Critical hit should start with a heavy groan")
	await create_timer(1.05).timeout
	_check(_hearing("critical") and not voice.reaction.playing, "Critical health did not interrupt")
	sun.time_normalized = sun.get_day_fraction()
	sun.dusk.emit()
	voice._process(0.02)
	_check(_hearing("night"), "Dusk should win even at level 1")
	sun.skip_to_dawn()
	hp.reset_full()
	_after_gap()
	voice.request(&"air", P.TRAVEL)
	_check(not voice.speech.playing, "Traversal cooldown ignored")
	board.set("_charge", 0.08)
	eve._check_power()
	voice._process(0.02)
	_check(_hearing("empty"), "Missing power warning")
	board.set("_charge", 1.0)
	eve._check_power()
	_after_gap()
	sun.time_normalized = sun.get_day_fraction() + 0.05
	board.set("_battery", GliderPlayer.BATTERY_MAX * 0.25)
	eve._check_power()
	board.set("_battery", GliderPlayer.BATTERY_MAX * 0.19)
	eve._check_power()
	voice._process(0.7)
	_check(_hearing("low"), "Missing reserve warning")
	board.set("_battery", GliderPlayer.BATTERY_MAX * 0.09)
	eve._check_power()
	voice._process(0.1)
	_check(_hearing("low"), "Ignored 30-second power cooldown")
	sun.skip_to_dawn()
	_after_gap()

	var tower := UpgradeTower.new()
	tower.tower_index = 1
	world.add_child(tower)
	var state := world.get_node("RunUpgradeState") as RunUpgradeState
	state.grant_starter(UpgradeCatalog.FAMILY_RIFLE)
	state.ensure_tower(1)
	menu.open_for(tower, state, rig)
	menu._on_card_pressed(0)
	menu._process(0.4)
	menu._process(1.0)
	menu._on_keep_pressed()
	menu._process(UpgradeTowerMenu.KEEP_FLASH_SECONDS + 0.01)
	voice._process(0.02)
	_check(not paused and _hearing("tower_1"), "Tower did not speak on leaving menu")
	_after_gap()
	menu.visit_finished.emit(1, false, &"")
	voice._process(0.02)
	_check(not voice.speech.playing, "Repeated a tower")
	for i in range(2, 8):
		level.current_level = i
		menu.visit_finished.emit(i, false, &"")
		if i == 4:
			_check(voice._pending.is_empty(), "Drone line before drones")
			var drone := CombatDrone.new()
			world.add_child(drone)
			drone.global_position = board.global_position + Vector3.RIGHT * 50
			level.current_level = 5
			eve._enemies()
			drone.free()
		voice._process(0.02)
		_check(_hearing("tower_%d" % i), "Missing tower %d" % i)
		_after_gap()

	var foe := SunEater.new()
	foe.tower_index = 8
	boss.boss_spawned.emit(foe)
	voice._process(0.01)
	_check(not voice.speech.playing, "Reveal while still underground")
	voice._process(1.8)
	_check(_hearing("reveal"), "Missing first encounter")
	voice.speech.stop()
	foe.died.emit()
	voice._process(0.55)
	_check(_hearing("victory"), "Missing kill reaction")
	foe.free()
	hp.take_damage(2)
	hp.take_damage(2)
	hp.take_damage(hp.get_current())
	_check(_reacting("fatal") and not voice.speech.playing and voice._hits.is_empty(),
		"A lethal hit should clear earlier hits and play exactly one fatal cry")
	eon.retry_count = 1
	board.reset_for_respawn()
	eon.attempt_started.emit()
	_check(_hearing("retry") and not voice.reaction.playing and not eve._active and voice._pending.is_empty(),
		"Retry leaked cues")
	_after_gap()
	eon.eon_collected.emit()
	voice._process(0.1)
	_check(_hearing("eon") and voice.speech.stream != opener, "Repeated opener")
	_after_gap()
	sun.time_normalized = sun.get_day_fraction() - 40.0 / sun.get_full_cycle_sec()
	eve._daylight()
	voice._process(0.1)
	_check(_hearing("sunset"), "Missing sunset line after retry")
	_verify_crawler_encounter(world, eve, board.global_position)
	world.queue_free()
	await create_timer(0.24).timeout
	_check(is_zero_approx(AudioServer.get_bus_volume_db(music)), "Left score attenuated")
	if not failed:
		print("Eve dialogue OK: %d assets, peak %.3f" % [count, peak])
	quit(int(failed))
