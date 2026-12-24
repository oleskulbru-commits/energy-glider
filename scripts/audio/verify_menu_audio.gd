extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/audio/verify_menu_audio.gd

var _failed := false
var _events := []


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _expect(expected: Array) -> void:
	_check(_events == expected, "Expected %s, heard %s" % [expected, _events])
	_events.clear()


func _initialize() -> void:
	await process_frame
	GameSettings.save_path = OS.get_temp_dir().path_join("menu_audio_%s.cfg" % OS.get_process_id())
	GameSettings.apply()
	GameSettings.bind("steer_left", [["key", KEY_A]])
	var audio := root.get_node("MenuAudio") as MenuAudioPlayer
	audio.cue_started.connect(func(cue: StringName, bus: StringName):
		_events.append(String(cue) if cue != &"volume" else "volume/" + String(bus))
		if cue != &"volume":
			_check(bus == &"UI", "Menu feedback escaped the UI bus"))
	_check(audio.CLIPS.size() == 13, "Incomplete menu sound set")
	for key in audio.CLIPS:
		var clip := audio.CLIPS[key] as AudioStreamWAV
		_check(clip.stereo and clip.get_length() > 0 and clip.loop_mode == AudioStreamWAV.LOOP_DISABLED,
				"Invalid one-shot " + key)
	_verify_picker()
	await _verify_pause()
	# Let the last one-shots finish before shutting down the audio server.
	await create_timer(0.8).timeout
	DirAccess.remove_absolute(GameSettings.save_path)
	if not _failed:
		print("Menu audio verification passed")
	quit(int(_failed))


func _verify_picker() -> void:
	var picker := preload("res://scenes/ui/weapon_select_menu.tscn").instantiate() as WeaponSelectMenu
	picker.staging = true
	root.add_child(picker)
	picker.open()
	picker._start_button.mouse_entered.emit()
	picker._rifle_button.grab_focus()
	_expect([])
	picker._rifle_button.mouse_entered.emit()
	picker._rifle_button.focus_entered.emit()
	_expect(["focus"])
	for button in picker._buttons:
		button.pressed.emit()
		_expect(["select"])
		button.pressed.emit()
		_expect([])
	picker._god_mode_button.pressed.emit()
	_expect(["open"])
	for check in picker._god_mode_menu._weapon_checks.values():
		check.button_pressed = true
		check.pressed.emit()
		_expect(["select"])
		check.button_pressed = false
		check.pressed.emit()
		_expect(["toggle"])
	picker._god_mode_menu._on_back_pressed()
	_expect(["back"])
	picker._start_button.pressed.emit()
	picker.launch()
	_expect(["equip"])
	picker.free()


func _verify_pause() -> void:
	var menu := preload("res://scenes/ui/pause_menu.tscn").instantiate() as PauseMenu
	root.add_child(menu)
	menu.open(null)
	menu._process(PauseMenu.FADE_SEC)
	_expect(["pause"])
	await create_timer(0.8).timeout
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 1.0
	AudioServer.add_bus_effect(0, tap)
	menu._options_button.pressed.emit()
	await create_timer(0.35).timeout
	var peak := 0.0
	for sample in tap.get_buffer(tap.get_frames_available()):
		peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	_check(paused and peak > 0.001 and peak < 1.0, "Missing or clipped menu audio during pause")
	_expect(["open"])
	var panel := menu._options
	var invert := panel._page.get_child(3).get_child(1) as Button
	invert.button_pressed = true
	_expect([])
	invert.pressed.emit()
	_expect(["toggle"])
	panel._tabs.get_child(3).pressed.emit()
	_expect(["select"])
	for i in 4:
		var slider := panel._page.get_child(i + 1).get_child(1) as HSlider
		slider.drag_started.emit()
		slider.value = 70
		slider.value = 55
		_expect([])
		slider.drag_ended.emit(true)
		_expect(["volume/" + ["Master", "Music", "SFX", "UI"][i]])
	var ui := panel._page.get_child(4).get_child(1) as HSlider
	ui.value = 60
	ui.value = 65
	await create_timer(0.25).timeout
	_expect(["volume/UI"])
	panel._tabs.get_child(2).pressed.emit()
	panel._page.get_child(1).get_child(1).pressed.emit()
	var conflict := InputEventKey.new()
	conflict.physical_keycode = KEY_A
	conflict.pressed = true
	panel._input(conflict)
	var cancel := InputEventKey.new()
	cancel.physical_keycode = KEY_ESCAPE
	cancel.pressed = true
	panel._input(cancel)
	_expect(["select", "select", "invalid", "back"])
	panel.dismiss()
	menu._resume_button.pressed.emit()
	_expect(["close", "resume"])
	menu.free()
