extends SceneTree

## Verify the actual game scene and menu handoff alongside the playlist tests.
const World := preload("res://scenes/game_world.tscn")
const MainMenu := preload("res://scenes/ui/main_menu.tscn")
var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _initialize() -> void:
	await process_frame
	GameSettings.save_path = OS.get_temp_dir().path_join("glide_music_%s.cfg" % OS.get_process_id())
	var world := World.instantiate()
	# Keep the real menu and audio connections without streaming the terrain.
	for node in world.get_children():
		if node.name not in [&"GameplayMusic", &"EveDialogue", &"EonDirector", &"LevelProgress",
			&"PlayerRig", &"DayNightCycle", &"TerrainManager", &"WindField", &"BossDirector",
			&"RunUpgradeState", &"RunDamageStats",
			&"UpgradeTowerMenu", &"PauseMenu", &"EonAudio", &"TowerAudio", &"BonusTowerGarrison", &"WindStreaks"]:
			node.free()
	world.get_node("TerrainManager").stream_chunks = false
	# Keep the audio's surface sampler without requesting spawn chunks.
	world.get_node("PlayerRig").terrain_manager_path = NodePath()
	world.get_node("EonDirector").terrain_manager_path = NodePath()
	root.add_child(world)
	var music := world.get_node("GameplayMusic") as GameplayMusic
	var song := music.get_node("RunMusic") as AudioStreamPlayer
	var playlist := song.stream as AudioStreamPlaylist
	_check(playlist.loop and playlist.stream_count == 1
			and playlist.get_list_stream(0).resource_path == "res://assets/audio/music/danger/Subsurface Howls.ogg",
			"Gameplay should loop only Subsurface Howls")
	_check(music._combat_timer == null and not music.has_node("Danger"), "Skip adaptive music during fixed playback")
	var boss := world.get_node("BossDirector") as BossDirector
	var theme := boss.get_node("SunEaterTheme") as AudioStreamPlayer
	var pause_menu := world.get_node("PauseMenu") as PauseMenu
	var eon := world.get_node("EonDirector") as EonDirector
	var level := world.get_node("LevelProgress") as LevelProgress
	# Supply the staged world so Play can skip the expensive terrain load.
	var menu := MainMenu.instantiate()
	root.add_child(menu)
	var selection := menu._picker as WeaponSelectMenu
	var intro := menu.get_node("MenuTheme") as AudioStreamPlayer
	var menu_track := intro.stream as AudioStreamMP3
	_check(menu_track != null and menu_track.resource_path == "res://assets/audio/ui/martian_main_theme.mp3"
			and not menu_track.loop and intro.bus == &"Music", "Play Martian Main Theme once on the menu music bus")
	var ambience := menu.get_node("MarsAmbience")
	var wind := ambience.get_node("Wind") as AudioStreamPlayer
	var sand := ambience.get_node("Sand") as AudioStreamPlayer
	var opening_db := wind.volume_db
	var wind_playback := wind.get_stream_playback()
	var sand_playback := sand.get_stream_playback()
	_check(not intro.playing, "Keep the opening delay before the menu theme")
	for voice: AudioStreamPlayer in [wind, sand]:
		_check(voice.playing and not voice.stream_paused and voice.volume_linear > 0.0
				and voice.bus == &"Ambience", "Desert loop missing at menu open: " + voice.name)
	menu._world = world
	menu._bar = ProgressBar.new()
	selection._root.add_child(menu._bar)
	selection.bind_world()
	menu._on_play_pressed()
	_check(paused and selection.is_open(), "The weapon selection menu should pause the game")
	_check(not song.playing, "Music started before weapon selection")
	menu._theme_fade_tween.custom_step(menu.MENU_THEME_DELAY + menu.MENU_THEME_FADE_TIME + 0.1)
	await create_timer(0.2).timeout
	_check(intro.playing and not intro.stream_paused, "An early Play click must not cancel the menu theme")
	_check(not wind.stream_paused and not sand.stream_paused, "Desert sounds must continue in loadout")
	_check(wind.volume_db < opening_db and sand.volume_db < opening_db,
			"The desert should recede as the menu music fades in")
	var position := intro.get_playback_position()
	selection._go_back()
	await create_timer(0.1).timeout
	menu._on_play_pressed()
	await create_timer(menu.MENU_THEME_FADE_TIME + 0.1).timeout
	_check(intro.playing and intro.get_playback_position() > position + 0.5,
		"Loadout and Back should keep the song moving")
	selection._on_weapon_pressed(UpgradeCatalog.FAMILY_RIFLE)
	selection._on_start_pressed()
	_check(intro.playing and not song.playing, "Keep the menu theme while the world loads")
	var menu_playback := intro.get_stream_playback()
	position = intro.get_playback_position()
	menu._loaded = true
	menu._finish_launch()
	await create_timer(0.6).timeout
	_check(not paused and not song.playing, "Weapon selection started the gameplay score")
	_check(intro.get_stream_playback() == menu_playback and intro.get_playback_position() > position
			and intro.bus == &"MusicUnderDialogue", "Launch restarted or interrupted the menu song")
	_check(world.get_node("MarsAmbience") == ambience and ambience.is_processing()
			and wind.get_stream_playback() == wind_playback and sand.get_stream_playback() == sand_playback,
			"Launch must carry both playing loops into the world without restarting")
	_check(absf(wind.volume_db) < 1.0 and absf(sand.volume_db) < 1.0, "Gameplay must resume mixing the desert")
	await create_timer(GameplayMusic.CROSSFADE_SEC).timeout
	_check(intro.playing and is_equal_approx(intro.volume_linear, 1.0) and not song.playing,
			"Keep playing only the title song while approaching the E.O.N.")
	eon._on_eon_collected()
	var playback := song.get_stream_playback()
	await create_timer(GameplayMusic.CROSSFADE_SEC * 0.5).timeout
	_check(intro.playing and intro.volume_linear > 0.0 and intro.volume_linear < 1.0
			and song.playing and song.volume_linear > 0.0, "E.O.N. pickup should crossfade the two songs")
	await create_timer(GameplayMusic.CROSSFADE_SEC * 0.5 + 0.15).timeout
	_check(not is_instance_valid(intro), "Release the menu audio player after the pickup fade")
	for player in [song, theme]:
		_check(player.bus == &"MusicUnderDialogue", "Music must duck under Eve's voice")
	var audio := world.get_node("PlayerRig/EnemyAudio") as EnemyAudio
	var health := world.get_node("PlayerRig/PlayerHealth") as PlayerHealth
	audio.cue_started.emit(&"laser_warning", Vector3.ZERO)
	health.take_damage(5)
	await create_timer(GameplayMusic.COMBAT_TICK_SEC + 0.05).timeout
	level.level_changed.emit(5)
	_check(song.playing and not song.stream_paused and song.get_stream_playback() == playback,
		"E.O.N. pickup, combat and level changes should keep the same song playing")

	boss._play_theme()
	_check(theme.playing and song.stream_paused, "The boss theme should take over during the fight")
	pause_menu.open(null)
	pause_menu._process(PauseMenu.FADE_SEC)
	_check(theme.stream_paused and song.stream_paused, "Pause should suspend both music sources")
	pause_menu.close()
	pause_menu._process(PauseMenu.FADE_SEC)
	_check(not theme.stream_paused and song.stream_paused, "Resume should leave only the boss audible")
	boss._fade_theme()
	var upgrades := world.get_node("UpgradeTowerMenu") as UpgradeTowerMenu
	var tower := UpgradeTower.new()
	tower.tower_index = 8
	world.add_child(tower)
	var state := world.get_node("RunUpgradeState") as RunUpgradeState
	state.ensure_tower(tower.tower_index)
	upgrades.open_for(tower, state, world.get_node("PlayerRig") as PlayerRig)
	_check(paused and not theme.stream_paused, "The theme should fade through the upgrade menu")
	boss._tick_theme_fade(BossDirector.THEME_FADE_SEC)
	_check(not theme.playing and song.playing and not song.stream_paused and song.get_stream_playback() == playback,
		"Subsurface Howls should resume in place when the boss fade ends in the upgrade menu")
	upgrades._close()
	_check(not paused and not song.stream_paused, "Leaving the upgrade menu should keep the score playing")
	eon._soft_retry()
	_check(not song.playing and not theme.playing, "Retry must wait for E.O.N. recovery")
	eon._on_eon_collected()
	_check(song.playing, "Recovery should restart the gameplay song")
	music.stop_run_music()
	_check(not song.playing, "Ending the run should stop the song")
	world.queue_free()
	await process_frame
	await create_timer(0.8).timeout
	if FileAccess.file_exists(GameSettings.save_path):
		DirAccess.remove_absolute(GameSettings.save_path)
	if not _failed:
		print("Glide music verification passed")
	quit(int(_failed))
