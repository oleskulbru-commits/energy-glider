extends SceneTree

const Options := preload("res://scripts/ui/options_panel.gd")
const Settings := preload("res://scripts/game/game_settings.gd")
var failed := false


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _run() -> void:
	var previous := Settings.save_path
	Settings.save_path = OS.get_temp_dir().path_join("options_test_%s.cfg" % OS.get_process_id())
	Settings.load_preferences()
	var options := Options.new()
	root.add_child(options)
	options.open()
	for tab in Options.TABS:
		options.show_tab(tab)
		await process_frame
		_check(options._page.get_child_count() > 1, tab + " is missing its controls")
	options.show_tab("Gameplay")
	var slider := options._page.get_child(1).get_child(1) as HSlider
	slider.value = 137
	var camera := options._page.get_child(4).get_child(1) as Button
	var reticle := options._page.get_child(6).get_child(1) as Button
	_check(not reticle.button_pressed, "Reticle should start off")
	camera.button_pressed = true
	_check(reticle.button_pressed and Settings.always_show_reticle(), "Camera aim should enable markers")
	camera.button_pressed = false
	_check(Settings.always_show_reticle(), "Markers can stay on without camera aim")
	camera.button_pressed = true
	reticle.button_pressed = false
	options.show_tab("Controls")
	options._capture_next("boost")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_H
	key.pressed = true
	options._input(key)
	_check(InputMap.event_is_action(key,"boost"),"Boost remap failed")
	options.show_tab("Accessibility")
	options._save_option(false,"shake")
	options._volume(43,"Master")
	Settings.load_preferences()
	_check(Settings.preferences.get("sensitivity") == 137,"Sensitivity did not persist")
	_check(Settings.preferences.get("camera_aim") and not Settings.always_show_reticle(), "Independent reticle override did not persist")
	_check(Settings.preferences.get("shake") == false,"Shake did not persist")
	_check(is_equal_approx(Settings.volume("Master"),0.43),"Master did not persist")
	_check(InputMap.event_is_action(key,"boost"),"Boost binding did not persist")
	options._reset_controls()
	_check(not InputMap.event_is_action(key,"boost"),"Control reset failed")
	options.dismiss()
	options.open(true)
	options.dismiss()
	options.open()
	_check(options._tabs.get_child_count() == 8,"Archive leaked into Options")
	options.free()
	var pause := preload("res://scenes/ui/pause_menu.tscn").instantiate() as PauseMenu
	root.add_child(pause)
	pause.open(null)
	pause._process(1.0)
	pause._open_options()
	pause._options._volume(33,"Master")
	pause._options.dismiss()
	pause.close()
	pause._process(1.0)
	_check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(0)),0.33),"Resume lost Master change")
	pause.free()
	DirAccess.remove_absolute(Settings.save_path)
	Settings.save_path = previous
	if not failed:
		print("Options verification passed")
	quit(1 if failed else 0)
