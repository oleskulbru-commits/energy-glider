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
	_check_render_quality(options)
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
	# Menu feedback outlives the panel. Let the mixer release it before quitting.
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	var feedback := root.get_node("MenuAudio")
	audio.track(feedback)
	for voice: AudioStreamPlayer in feedback.get_children():
		voice.stop()
	_check(await audio.wait_for_release(self), "Menu audio survived teardown")
	if not failed:
		print("Options verification passed")
	quit(1 if failed else 0)


func _check_render_quality(options: Options) -> void:
	# Simulate a 4K display with the game's 1080p design canvas, even headless.
	var display := SubViewport.new()
	display.size = Vector2i(3840, 2160)
	display.size_2d_override = Vector2i(1920, 1080)
	display.size_2d_override_stretch = true
	display.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(display)
	var game := preload("res://scripts/rendering/pixel_viewport.gd").new()
	game.pixel_scale = 0
	game.staged_behind_menu = true
	var presentation := ShaderMaterial.new()
	game.material = presentation
	var view := SubViewport.new()
	view.name = "SubViewport"
	view.msaa_3d = Viewport.MSAA_2X
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	view.use_taa = true
	game.add_child(view)
	display.add_child(game)
	var canvas_size := display.size_2d_override
	options.show_tab("Graphics")
	var quality := options._page.get_child(5).get_child(1) as OptionButton
	_check(quality.selected == Settings.NATIVE_TAA, "Graphics must default to Native TAA")
	_check(view.size == display.size and view.scaling_3d_scale == 1.0
			and view.get_visible_rect().size == Vector2(canvas_size), "Default must render at 4K and keep HUD coordinates")
	_check(game.material == null and view.use_taa and view.msaa_3d == Viewport.MSAA_DISABLED
			and view.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "Default must use only temporal AA")

	quality.item_selected.emit(2)
	_check(view.size == canvas_size, "Standard quality must keep the existing render size")
	quality.item_selected.emit(Settings.NATIVE_UNFILTERED)
	Settings.load_preferences()
	_check(Settings.preferences.get("quality") == Settings.NATIVE_UNFILTERED, "Unfiltered selection must persist")
	_check(view.size == display.size and view.scaling_3d_scale == 1.0, "Native must render all 3840 × 2160 pixels")
	_check(view.get_visible_rect().size == Vector2(canvas_size), "Native mode must preserve HUD coordinates")
	_check(game.material == null and not view.use_taa and view.msaa_3d == Viewport.MSAA_DISABLED
			and view.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "Unfiltered must bypass dithering and AA")
	quality.item_selected.emit(Settings.NATIVE_TAA)
	_check(view.size == display.size and view.scaling_3d_scale == 1.0
			and view.get_visible_rect().size == Vector2(canvas_size), "TAA must retain native resolution and HUD layout")
	_check(game.material == null and view.use_taa and view.msaa_3d == Viewport.MSAA_DISABLED
			and view.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "Native TAA must use only temporal AA")
	Settings.load_preferences()
	_check(Settings.preferences.get("quality") == Settings.NATIVE_TAA, "Native TAA selection must persist")
	quality.item_selected.emit(Settings.NATIVE_UNFILTERED)
	_check(not view.use_taa and view.size == display.size, "Switching back to Unfiltered must disable TAA")
	quality.item_selected.emit(Settings.NATIVE_TAA)
	display.size = Vector2i(2560, 1440)
	_check(view.size == display.size and game.scale.is_equal_approx(Vector2.ONE * 0.75),
			"Native mode must follow window resizes")
	quality.item_selected.emit(1)
	_check(view.size == canvas_size and game.scale == Vector2.ONE and is_equal_approx(view.scaling_3d_scale, 0.8),
			"Switching to Balanced must restore the scaled viewport")
	_check(game.material == presentation and view.use_taa and view.msaa_3d == Viewport.MSAA_2X
			and view.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA, "Restore the scene's original filters")
	display.free()
