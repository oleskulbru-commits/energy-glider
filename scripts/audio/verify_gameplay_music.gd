extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_gameplay_music.gd

var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _initialize() -> void:
	var world := Node.new()
	var music := GameplayMusic.new()
	var eon := EonDirector.new()
	var boss := BossDirector.new()
	eon.name = "EonDirector"
	boss.name = "BossDirector"
	world.add_child(music)
	world.add_child(eon)
	world.add_child(boss)
	root.add_child(world)
	await process_frame
	var calm := music.get_node("Peaceful") as AudioStreamPlayer
	var danger := music.get_node("Danger") as AudioStreamPlayer
	for player in [calm, danger]:
		var playlist := player.stream as AudioStreamPlaylist
		_check(playlist != null and playlist.loop and playlist.stream_count > 0,
			"Expected a looping playlist for %s" % player.name)
		_check(not player.playing, "Music started during weapon selection")

	call_group("gameplay_music", "start_run_music")
	_check(calm.playing and not danger.playing, "Start with peaceful music")
	eon.eon_collected.emit()
	await create_timer(GameplayMusic.CROSSFADE_SEC * 0.5).timeout
	_check(calm.playing and danger.playing and calm.volume_linear > 0.0 and danger.volume_linear > 0.0,
		"Both tracks should be audible during pickup")
	await create_timer(GameplayMusic.CROSSFADE_SEC * 0.5 + 0.1).timeout
	_check(not calm.playing and danger.playing and is_equal_approx(danger.volume_db, music.music_volume_db),
		"Only danger music should remain after pickup")

	boss._play_theme()
	boss._fade_theme()
	boss._tick_theme_fade(BossDirector.THEME_FADE_SEC * 0.5)
	_check(danger.stream_paused, "Wait for the end of the boss theme fade")
	boss._tick_theme_fade(BossDirector.THEME_FADE_SEC * 0.5)
	_check(danger.playing and not danger.stream_paused, "Resume the danger playlist")
	eon.attempt_started.emit()
	await create_timer(GameplayMusic.CROSSFADE_SEC + 0.1).timeout
	_check(calm.playing and not danger.playing, "Try Again should restore peaceful music")
	eon.eon_collected.emit()
	music.stop_run_music()
	_check(not calm.playing and not danger.playing, "Stop both tracks during a fade")
	world.queue_free()
	await create_timer(0.2).timeout
	if not _failed:
		print("Gameplay music verification passed.")
	quit(int(_failed))
