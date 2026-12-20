extends SceneTree

## Verify the actual game scene and menu handoff alongside the playlist tests.
const World := preload("res://scenes/game_world.tscn")
var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _initialize() -> void:
	await process_frame
	var world := World.instantiate()
	# Keep the real menu and audio connections without streaming the terrain.
	for node in world.get_children():
		if node.name not in [&"GameplayMusic", &"EveDialogue", &"EonDirector", &"LevelProgress",
			&"PlayerRig", &"DayNightCycle", &"BossDirector", &"RunUpgradeState", &"RunDamageStats",
			&"WeaponSelectMenu", &"UpgradeTowerMenu", &"PauseMenu"]:
			node.free()
	root.add_child(world)
	# WeaponSelectMenu binds its run state and opens on a deferred call.
	await process_frame
	var music := world.get_node("GameplayMusic") as GameplayMusic
	var calm := music.get_node("Peaceful") as AudioStreamPlayer
	var danger := music.get_node("Danger") as AudioStreamPlayer
	var boss := world.get_node("BossDirector") as BossDirector
	var theme := boss.get_node("SunEaterTheme") as AudioStreamPlayer
	var selection := world.get_node("WeaponSelectMenu") as WeaponSelectMenu
	var pause_menu := world.get_node("PauseMenu") as PauseMenu
	var eon := world.get_node("EonDirector") as EonDirector
	var level := world.get_node("LevelProgress") as LevelProgress
	_check(paused and selection.is_open(), "The weapon selection menu should pause the game")
	_check(not calm.playing and not danger.playing, "Music started before weapon selection")
	selection._on_weapon_pressed(UpgradeCatalog.FAMILY_RIFLE)
	selection._on_start_pressed()
	_check(not paused and calm.playing and not danger.playing, "Weapon selection should start peaceful music")
	for player in [calm, danger, theme]:
		_check(player.bus == &"MusicUnderDialogue", "Music must duck under Eve's voice")
	eon.eon_collected.emit()
	_check(danger.playing, "E.O.N. pickup should start the danger playlist")
	level.level_changed.emit(5)
	_check(danger.playing and music._active == danger, "Changing levels must not replace the danger playlist")

	boss._play_theme()
	pause_menu.open(null)
	pause_menu._process(PauseMenu.FADE_SEC)
	_check(theme.stream_paused and danger.stream_paused, "Pause should suspend both music sources")
	pause_menu.close()
	pause_menu._process(PauseMenu.FADE_SEC)
	_check(not theme.stream_paused and danger.stream_paused, "Resume should leave only the boss audible")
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
	_check(not theme.playing and danger.playing and not danger.stream_paused,
		"The score should return when the boss fade ends in the upgrade menu")
	upgrades._close()
	_check(not paused and not danger.stream_paused, "Leaving the upgrade menu should keep the score playing")
	music.stop_run_music()
	world.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	if not _failed:
		print("Glide music verification passed")
	quit(int(_failed))
