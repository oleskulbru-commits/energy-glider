extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_gameplay_music.gd

var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _advance_combat(music: GameplayMusic, seconds: float) -> void:
	for i in int(seconds / GameplayMusic.COMBAT_TICK_SEC):
		music._tick_combat()


func _initialize() -> void:
	var world := Node.new()
	var music := GameplayMusic.new()
	var eon := EonDirector.new()
	var boss := BossDirector.new()
	var stats := RunDamageStats.new()
	eon.name = "EonDirector"
	boss.name = "BossDirector"
	stats.name = "RunDamageStats"
	world.add_child(music)
	world.add_child(eon)
	world.add_child(boss)
	world.add_child(stats)
	root.add_child(world)
	await process_frame
	var calm := music.get_node("Peaceful") as AudioStreamPlayer
	var danger := music.get_node("Danger") as AudioStreamPlayer
	for player in [calm, danger]:
		var playlist := player.stream as AudioStreamPlaylist
		_check(playlist != null and playlist.loop and playlist.stream_count >= 2,
			"Expected a looping playlist for %s" % player.name)
		var titles := PackedStringArray()
		for i in playlist.stream_count:
			var track := playlist.get_list_stream(i)
			_check(track.get_length() > 0, "Empty music stream")
			titles.append(track.resource_path.get_file())
		if player == danger:
			_check("Crossfire.ogg" in titles and "Subsurface Howls.ogg" in titles, "Missing danger track")
		else:
			_check("Martian Silence.ogg" in titles and "Hollow Towers of Mars.ogg" in titles, "Missing peaceful track")
		_check(not player.playing, "Music started during weapon selection")

	# Hand off during the opening delay, then let the real title song end.
	var intro := AudioStreamPlayer.new()
	intro.stream = preload("res://assets/audio/ui/martian_main_theme.mp3")
	world.add_child(intro)
	var opening := intro.create_tween()
	opening.tween_interval(0.2)
	opening.tween_callback(intro.play)
	music.continue_menu_theme(intro, opening)
	await opening.finished
	_check(intro.playing and not calm.playing, "Early launch lost the pending menu theme")
	intro.seek(intro.stream.get_length() - 0.3)
	await create_timer(1.0).timeout
	_check(not is_instance_valid(intro), "The title song should end and release its player")
	boss._play_theme()
	_check(not boss._theme.playing, "A boss trigger started music before E.O.N. recovery")
	for i in 8:
		stats.record(&"rifle", 20)
	_check(music._combat_timer.is_stopped() and not calm.playing and not danger.playing,
		"Ignore combat before E.O.N. pickup")
	eon._on_eon_collected()
	_check(calm.playing and not danger.playing, "E.O.N. pickup should start the peaceful playlist")
	for i in 4:
		stats.record(&"rifle", 20)
		stats.record_kill(&"rifle")
		_advance_combat(music, 2.5)
	_check(not danger.playing and music._combat_timer.is_stopped(), "Sparse kills should stay peaceful")
	for i in 3:
		stats.record(&"rifle", 20)
		stats.record_kill(&"rifle")
	await create_timer(GameplayMusic.COMBAT_TICK_SEC + 0.05).timeout
	await create_timer(GameplayMusic.CROSSFADE_SEC * 0.5).timeout
	_check(calm.playing and danger.playing and calm.volume_linear > 0.0 and danger.volume_linear > 0.0,
		"Both tracks should be audible as combat ramps up")
	await create_timer(GameplayMusic.CROSSFADE_SEC * 0.5 + 0.1).timeout
	_check(calm.stream_paused and danger.playing and is_equal_approx(danger.volume_db, music.music_volume_db),
		"Only danger music should remain during combat")
	var calm_time := calm.get_playback_position()

	boss._play_theme()
	_advance_combat(music, 30.0)
	_check(music._active == danger, "The combat clock should freeze during the boss theme")
	boss._fade_theme()
	boss._tick_theme_fade(BossDirector.THEME_FADE_SEC * 0.5)
	_check(danger.stream_paused, "Wait for the end of the boss theme fade")
	boss._tick_theme_fade(BossDirector.THEME_FADE_SEC * 0.5)
	_check(danger.playing and not danger.stream_paused and calm.stream_paused, "Resume only the danger playlist")
	_advance_combat(music, GameplayMusic.QUIET_SEC - 1.0)
	_check(music._active == danger, "A lull should not cut off danger music")
	for i in 4:
		stats.record(&"laser", 7)
	_advance_combat(music, 5.0)
	_check(music._active == danger, "Renewed fire should extend the danger cue")
	_advance_combat(music, GameplayMusic.QUIET_SEC)
	await create_timer(GameplayMusic.CROSSFADE_SEC + 0.1).timeout
	_check(music._active == calm and not calm.stream_paused and danger.stream_paused,
		"Return to peace and suspend the danger playlist after sustained quiet")
	_check(calm_time > 0.0 and calm.get_playback_position() > calm_time, "Resume the peaceful track in place")
	for i in 8:
		stats.record(&"laser", 7)
	music._tick_combat()
	_check(music._active == calm, "Do not reverse a newly completed transition immediately")
	_advance_combat(music, GameplayMusic.CALM_HOLD_SEC)
	for i in 8:
		stats.record(&"laser", 7)
	music._tick_combat()
	_check(music._active == danger and not danger.stream_paused, "Sustained hits should resume danger music")
	eon.attempt_started.emit()
	await create_timer(GameplayMusic.CROSSFADE_SEC + 0.1).timeout
	_check(not calm.playing and not danger.playing and music._combat_timer.is_stopped(),
		"Try Again should stop both playlists until recovery")
	eon.eon_collected.emit()
	_check(calm.playing and not danger.playing, "E.O.N. recovery should start a fresh score")
	for i in 8:
		stats.record(&"laser", 7)
	music._tick_combat()
	music.stop_run_music()
	_check(not calm.playing and not danger.playing and music._combat_timer.is_stopped(), "Stop both tracks during a fade")
	world.queue_free()
	await create_timer(0.2).timeout
	if not _failed:
		print("Gameplay music verification passed.")
	quit(int(_failed))
