extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_tower_audio.gd
const WORLD := preload("res://scenes/game_world.tscn")
const TowerAudio := preload("res://scripts/audio/tower_audio.gd")

var _failed := false
var _heard: Array[StringName] = []


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _initialize() -> void:
	await process_frame
	GameSettings.save_path = "user://verify_tower_audio.cfg"
	GameSettings.preferences["reduced"] = true
	var world := WORLD.instantiate()
	for child in world.get_children():
		if child.name not in [&"TowerAudio", &"PlayerRig", &"EonDirector", &"RunUpgradeState",
				&"UpgradeTowerMenu", &"TowerVisitController", &"BonusTowerGarrison",
				&"LevelProgress", &"DayNightCycle"]:
			child.free()
	root.add_child(world)
	var sound := world.get_node("TowerAudio") as TowerAudio
	var board := world.get_node("PlayerRig/Glider") as GliderPlayer
	var hud := world.get_node("PlayerRig/GliderHUD") as GliderHUD
	var state := world.get_node("RunUpgradeState") as RunUpgradeState
	var menu := world.get_node("UpgradeTowerMenu") as UpgradeTowerMenu
	var garrison := world.get_node("BonusTowerGarrison") as BonusTowerGarrison
	var director := world.get_node("EonDirector") as EonDirector
	var level := world.get_node("LevelProgress") as LevelProgress
	var visits := world.get_node("TowerVisitController") as TowerVisitController
	garrison.set_process(false)
	director.set_process(false)
	level.set_physics_process(false)
	visits.set_process(false)
	hud.set_process(false)
	board.freeze = true
	board.set_physics_process(false)
	sound.cue_started.connect(func(cue: StringName): _heard.append(cue))
	for i in 5:
		await process_frame
	director._run_bootstrapped = true
	state.grant_starter(UpgradeCatalog.FAMILY_RIFLE)
	_check(sound._ui.bus == &"UI" and sound._world.bus == &"SFX", "Tower mix buses")
	_check(sound.ENERGY.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Relay loop import")
	for clip: AudioStreamWAV in sound.CLIPS.values():
		_check(clip.loop_mode == AudioStreamWAV.LOOP_DISABLED and clip.get_length() > 0.1,
				"Invalid one-shot " + clip.resource_path)

	var tower := UpgradeTower.new()
	tower.tower_index = 1
	world.add_child(tower)
	tower.global_position = board.global_position + Vector3.LEFT * 80.0
	sound._process(0.12)
	sound._process(0.12)
	_check(sound._hum.playing and _heard.count(&"approach") == 1, "Approach should sound once")
	var first := sound._hum.volume_linear
	tower.global_position = board.global_position
	sound._process(0.12)
	_check(sound._hum.volume_linear > first, "Relay should get louder near the tower")
	state._offers[1] = UpgradeCatalog.default_offers()
	state._reroll_tower = 1
	state.rerolls_left = 1
	var bus := AudioServer.get_bus_index(&"UI")
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 4.0
	AudioServer.add_bus_effect(bus, tap)
	visits._process(0.0)
	_check(paused and menu.is_open() and _heard.has(&"activate"), "Missing 20 m visit")
	await create_timer(0.52).timeout
	_check(_heard.has(&"connect") and _heard.has(&"open"), "Opening sequence stopped during pause")
	_check(not sound._ui.stream_paused and not sound._world.stream_paused, "Visit players paused")
	menu._on_card_pressed(-1)
	menu._on_keep_pressed()
	_check(not _heard.has(&"confirm") and not _heard.has(&"select"), "Invalid card or incomplete purchase sounded")
	menu._on_reroll()
	menu._on_reroll()
	_check(_heard.count(&"reroll") == 1, "Reroll cue should require a successful spend")
	menu._on_card_pressed(0)
	menu._on_card_pressed(0)
	menu._on_card_pressed(1)
	_check(_heard.count(&"select") == 1 and _heard.count(&"select_b") == 1, "Card change variations")
	menu._on_keep_pressed()
	_check(not paused and _heard.has(&"confirm"), "Confirmation did not unpause")
	await create_timer(1.09).timeout
	_check(_heard.has(&"common") and _heard.has(&"complete"), "Missing card reward or completion")
	var peak := 0.0
	for frame in tap.get_buffer(tap.get_frames_available()):
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)
	_check(tap.get_discarded_frames() == 0 and peak > 0.005 and peak < 1.0,
			"Missing or clipped UI mix, peak %.3f" % peak)
	tower.global_position += Vector3.LEFT * 400.0
	await create_timer(1.45).timeout
	_check(not sound._hum.playing, "Hum should stop away from the tower")

	var planned := BonusTowerPlanner.plan(42)
	level.current_level = planned[0].level
	hud._try_show_bonus_radar(level.current_level)
	hud._update_bonus_radar(GliderHUD.BONUS_RADAR_PING_SEC)
	_check(_heard.has(&"discovery") and sound._radar.stream == sound.CLIPS[&"scan"], "Missing radar ping or scan")
	hud._clear_bonus_radar()
	_check(not sound._radar.playing, "Canceled scan continued")
	for failed in [true, false]:
		hud._begin_bonus_radar_scan()
		hud._bonus_radar_failed = failed
		hud._update_bonus_radar(GliderHUD.BONUS_RADAR_SCAN_SEC)
		_check(_heard.back() == (&"failed" if failed else &"located"), "Wrong scan result")
	hud._clear_bonus_radar()
	tower.is_bonus = true
	tower.tower_index = BonusTowerPlanner.index_for_level(level.current_level)
	tower.global_position = board.global_position + Vector3.RIGHT * 63.0
	var shield := BonusTowerShield.ensure_on(tower)
	sound._process(0.12)
	sound._process(0.12)
	_check(_heard.count(&"shield_on") == 1, "Shield proximity spam")
	garrison._camps[tower.tower_index] = {"spawned": true, "cleared": false, "units": []}
	garrison._tick_tower(tower, board.global_position)
	garrison._tick_tower(tower, board.global_position)
	_check(not shield.is_shield_active() and _heard.count(&"shield_break") == 1, "Shield collapse")
	await create_timer(1.0).timeout
	_check(_heard.count(&"garrison") == 1, "Missing clear cue")
	state._offers[tower.tower_index] = PackedStringArray([String(UpgradeCatalog.ID_UNLOCK_TESLA)])
	tower.global_position = board.global_position
	visits._process(0.0)
	menu._on_card_pressed(0)
	menu._on_keep_pressed()
	await create_timer(1.18).timeout
	_check(state.has_tesla and _heard.has(&"weapon") and _heard.has(&"bonus"), "Bonus weapon reward")

	board.set_boost_unlocked(true)
	board.set_boost_unlocked(false)
	board.set_boost_unlocked(true)
	board.set_boost_unlocked(true)
	_check(_heard.count(&"boost") == 1, "Boost should sound only when granted")
	for rarity in [&"uncommon", &"rare", &"epic", &"legendary"]:
		var picks: Array[StringName] = [
			UpgradeCatalog.make_id(UpgradeCatalog.FAMILY_DAMAGE, rarity),
			UpgradeCatalog.make_id(UpgradeCatalog.FAMILY_DAMAGE, &"common"),
		]
		menu.visit_confirmed.emit(picks, false, rarity == &"legendary")
		await create_timer(0.28).timeout
		_check(_heard.back() == rarity, "Missing highest rarity " + rarity)
	await create_timer(1.23).timeout
	_check(_heard.has(&"dawn"), "Missing dawn transition")
	menu.visit_opened.emit(tower, &"")
	director.attempt_started.emit()
	var count := _heard.size()
	await create_timer(0.55).timeout
	_check(_heard.size() == count and not sound._ui.playing and not sound._world.playing, "Old cues leaked into retry")
	for key in sound.CLIPS:
		_check(_heard.has(key), "Unused tower cue " + key)
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(sound._hum)
	paused = false
	world.queue_free()
	await process_frame
	_check(await audio.wait_for_release(self), "Tower hum survived teardown")
	if not _failed:
		print("Tower audio OK, %d cues, UI peak %.1f dBFS" % [TowerAudio.CLIPS.size() + 1, linear_to_db(peak)])
	quit(int(_failed))
