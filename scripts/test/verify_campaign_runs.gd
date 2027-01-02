extends SceneTree

## Drive the actual Play, Try Again, New Game and pause-menu restart paths.
const Menu := preload("res://scenes/ui/main_menu.tscn")
const Terrain := preload("res://scripts/terrain/campaign_terrain.gd")
const AudioTeardown := preload("res://scripts/test/audio_teardown.gd")
var failed := false
var terrain: Terrain
var director: EonDirector
var rig: PlayerRig
var hud: GliderHUD


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _saved_seed() -> int:
	var cfg := ConfigFile.new()
	cfg.load(TerrainManager.RUN_SESSION_PATH)
	return int(cfg.get_value("terrain", "world_seed", -1))


func _select(picker: WeaponSelectMenu) -> void:
	picker._rifle_button.pressed.emit()
	picker._start_button.pressed.emit()


func _play() -> void:
	var menu := current_scene
	menu._play_button.pressed.emit()
	_select(menu._picker)


func _check_departure() -> void:
	# Starting straight ahead and nudging the board across z = 0 must both
	# be possible without submitting another row of terrain jobs.
	var start := rig.get_glider().global_position
	for side in [-1.0, 1.0]:
		var center := terrain._world_to_chunk(start + Vector3(0, 0, side))
		var radius := TerrainManager.LOAD_RADIUS
		for x in range(-radius, radius + 1):
			for z in range(-radius, radius + 1):
				var key := center + Vector2i(x, z)
				var chunk := terrain.chunk_at(key)
				_check(chunk != null and not chunk.get_meta("collision_pending", true),
					"Missing launch terrain or collision at " + str(key))
	_check(terrain._pending_chunks.is_empty() and terrain._collision_pending.is_empty(),
		"Terrain work spilled into the first playable frame")
	var erosion: Texture2D
	for region in terrain.regions:
		if erosion == null:
			erosion = region._surface.get_shader_parameter("weathering")
		_check(erosion != null and region._surface.get_shader_parameter("weathering") == erosion,
			region.name + " did not reuse the campaign weathering map")


func _wait_for_run(action: String, previous: int) -> bool:
	var limit := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < limit:
		await process_frame
		OS.delay_msec(3)
		if current_scene == null:
			continue
		var world := current_scene.get_node_or_null("SubViewport/GameWorld")
		if not world:
			continue
		terrain = world.get_node("TerrainManager")
		director = world.get_node("EonDirector")
		if not director.startup_complete or terrain.spawn_progress() < 1.0:
			continue
		var picker := world.get_node_or_null("WeaponSelectMenu") as WeaponSelectMenu
		if not picker or picker.staging:
			continue
		if picker.is_open():
			_select(picker)
		if paused:
			continue
		rig = world.get_node("PlayerRig")
		hud = rig.get_node("GliderHUD")
		var value := terrain.world_seed
		_check(value != previous, action + " reused the previous seed")
		_check(value == LevelRun.world_seed() and value == terrain.plan.world_seed and value == _saved_seed(),
			action + " disagrees with the world plan, active run or saved seed")
		if previous >= 0 and terrain.biomes.randomize_layout:
			_check(terrain.biomes.layout_changed(previous, value), action + " repeated the layout")
		_check(director.retry_count == 0, action + " kept the retry counter")
		print(action, " ", value)
		return true
	_check(false, action + " timed out")
	return false


func _exercise() -> void:
	var previous := _saved_seed()
	change_scene_to_packed(Menu)
	await scene_changed
	_play()
	if not await _wait_for_run("Play", previous):
		return
	_check_departure()

	var first := terrain.world_seed
	var plan := terrain.plan
	var chunk := terrain.chunk_at(terrain._world_to_chunk(rig.get_glider().global_position))
	director.death_overlay_delay_sec = 0.0
	director._on_eon_collected()
	rig.get_glider().end_run("death")
	_check(director.awaiting_death_choice and director.can_try_again(), "Missing retry choice")
	hud._try_again_button.pressed.emit()
	await process_frame
	_check(director.retry_count == 1 and not rig.get_glider().is_run_ended(), "Try Again did not respawn")
	_check(terrain.plan == plan and is_instance_valid(chunk) and chunk.is_inside_tree(), "Try Again rebuilt the world")
	_check(terrain.world_seed == first and LevelRun.world_seed() == first and _saved_seed() == first,
		"Try Again changed the seed")
	print("Try Again ", first)

	var picker := current_scene.get_node("SubViewport/GameWorld/WeaponSelectMenu") as WeaponSelectMenu
	if picker.is_open():
		_select(picker)
	rig.get_glider().end_run("death")
	hud._restart_button.pressed.emit()
	if not await _wait_for_run("New Game", first):
		return

	var second := terrain.world_seed
	var pause := PauseMenu.find_menu(self)
	pause.open(rig)
	pause._restart.pressed.emit()
	_check(_saved_seed() == second, "Restart confirmation already changed the seed")
	pause._restart.pressed.emit()
	if not await _wait_for_run("Restart Run", second):
		return

	var third := terrain.world_seed
	director.request_main_menu()
	await scene_changed
	_play()
	if await _wait_for_run("Play after returning to menu", third):
		_check_departure()


func _run() -> void:
	await _exercise()
	paused = false
	_check(await AudioTeardown.new().unload_scene(self), "Audio survived campaign teardown")
	print("Campaign run verification ", "failed" if failed else "passed")
	quit(int(failed))
