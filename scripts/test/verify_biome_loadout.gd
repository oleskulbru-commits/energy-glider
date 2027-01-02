extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_biome_loadout.gd
## Exercise the shared eight-tower menu without the combat tests' automatic rifle pick.
const COURSE := preload("res://scenes/test/canyons_combat_test.tscn")
const Run := preload("res://scripts/test/biome_combat_run.gd")

var trial: Run
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _wait_for_course() -> bool:
	for tick in 6000:
		await process_frame
		if trial.startup_complete and not trial._loading:
			return true
		OS.delay_msec(3)
	_check(false, "Timed out loading the test course")
	return false


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	root.push_input(event)


func _run() -> void:
	var scene := COURSE.instantiate()
	root.add_child(scene)
	current_scene = scene
	trial = scene.get_node("SubViewport/Course/EonDirector")
	if await _wait_for_course():
		await _exercise_loadout()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Biome loadout verification passed.")
	quit(int(failed))


func _exercise_loadout() -> void:
	var picker := trial.loadout
	var god := picker._god_mode_menu
	var pause := trial.get_node("../PauseMenu") as PauseMenu
	var rig := trial.get_node("../PlayerRig") as PlayerRig
	var health := rig.get_node("PlayerHealth") as PlayerHealth
	var state := trial.upgrades
	_check(paused and picker.is_open() and not rig.is_look_input_enabled(), "Loadout must own input at startup")
	_check(state.owned_weapon_count() == 0 and picker._start_button.disabled, "Unexpected starter weapon")
	_check(picker._god_mode_button.is_visible_in_tree(), "Missing God Mode")
	_press(KEY_L)
	_check(state.owned_weapon_count() == 0, "Test shortcut bypassed the picker")
	picker._god_mode_button.pressed.emit()
	_check(god.is_visible_in_tree() and god._start_button.disabled, "God Mode needs a weapon")
	_press(KEY_ESCAPE)
	_check(paused and picker._main_panel.is_visible_in_tree() and not pause.is_open(), "Back should show loadout")
	picker._god_mode_button.pressed.emit()
	god._weapon_checks[&"laser"].button_pressed = true
	god._weapon_checks[&"shotgun"].button_pressed = true
	god._upgrade_rows_by_family[&"projectile"].spin.value = 2
	god._upgrade_rows_by_family[&"health"].spin.value = 15
	god._start_button.pressed.emit()
	_check(not paused and not picker.is_open() and rig.is_look_input_enabled(), "God Mode did not release input")
	for key in [KEY_2, KEY_R]:
		_press(key)
		if not await _wait_for_course():
			return
		_check(not paused and not picker.is_open() and trial.progress.current_level == 2, "Checkpoint reopened loadout")
		_check(state.has_laser and state.has_shotgun and state.owned_weapon_count() == 2, "Checkpoint lost weapons")
		_check(state.extra_projectiles == 2 and health.current == PlayerHealth.BASE_HEALTH + 15, "Lost custom stats")

	health.take_damage(health.current)
	await create_timer(trial.death_overlay_delay_sec + 0.1).timeout
	_check(trial.awaiting_death_choice, "Expected a death before Try Again")
	trial.request_try_again()
	if not await _wait_for_course():
		return
	_check(not paused and not picker.is_open() and state.has_laser and state.has_shotgun
			and state.extra_projectiles == 2 and health.current == PlayerHealth.BASE_HEALTH + 15,
			"Try Again did not restore the custom build")

	pause.open(rig)
	pause._restart.pressed.emit()
	pause._restart.pressed.emit()
	if not await _wait_for_course():
		return
	_check(paused and picker.is_open() and not pause.visible, "Restart should return to loadout alone")
	_check(state.owned_weapon_count() == 0 and state.extra_projectiles == 0 and health.get_max() == PlayerHealth.BASE_HEALTH,
			"Restart carried over a previous build")
	picker._tesla_button.pressed.emit()
	picker._start_button.pressed.emit()
	_check(not paused and rig.is_look_input_enabled() and state.has_tesla and state.owned_weapon_count() == 1,
			"Normal start did not grant just the chosen weapon")
	_press(KEY_L)
	_check(state.has_tesla and state.owned_weapon_count() == 4, "Add weapons did not fill the remaining slots")
