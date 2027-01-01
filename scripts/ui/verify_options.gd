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
	await _check_render_quality(options)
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

	var sharpen := options._page.get_child(7).get_child(1) as Button
	var pass_layer := view.get_node("TaaSharpen") as CanvasLayer
	_check(sharpen.button_pressed and pass_layer.visible and pass_layer.layer < 0,
			"Light sharpening must be on by default and draw below all HUD controls")
	_check(pass_layer.get_child(0).mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"The sharpening pass must not intercept pointer input")
	sharpen.button_pressed = false
	Settings.load_preferences()
	_check(not Settings.preferences.get("taa_sharpen", true) and not pass_layer.visible and view.use_taa,
			"Turning off sharpening should persist and keep native TAA")
	sharpen.button_pressed = true
	_check(pass_layer.visible, "Re-enabling sharpening should work without a resize")
	if DisplayServer.get_name() != "headless":
		await _check_sharpen_pixels(view)

	var blur := options._page.get_child(8).get_child(1) as Button
	_check(not blur.button_pressed and blur.text == "OFF", "Motion blur must be opt-in")
	for on in [true, false]:
		blur.button_pressed = on
		Settings.load_preferences()
		_check(Settings.preferences.motion_blur == on and Settings.render_quality() == Settings.NATIVE_TAA
				and Settings.lens_effects() == Settings.LensEffects.SUBTLE, "Independent motion blur setting")
	var sky := options._page.get_child(9).get_child(1) as OptionButton
	var lens := options._page.get_child(10).get_child(1) as OptionButton
	_check(lens.text == "Subtle" and Settings.lens_effects() == Settings.LensEffects.SUBTLE,
			"Lens effects must default to Subtle")
	for mode in [Settings.LensEffects.OFF, Settings.LensEffects.CINEMATIC, Settings.LensEffects.SUBTLE]:
		lens.item_selected.emit(mode)
		Settings.load_preferences()
		_check(Settings.lens_effects() == mode, "Lens setting did not persist")
		_check(pass_layer.visible and Settings.render_quality() == Settings.NATIVE_TAA,
				"Lens selection changed the sharpening or render quality preference")
	_check(sky.text == "Failed Terraforming" and Settings.sky_style() == Settings.SkyStyle.FAILED_TERRAFORMING,
			"New players should see Failed Terraforming")
	# Check the saved IDs separately from their order in the picker.
	for index in [2, 1, 0, 3]:
		var id: int = [3, 2, 0, 1][index]
		var title: String = ["Mars V1", "Classic", "Mars V2", "Failed Terraforming"][id]
		_check(sky.get_item_text(index) == title, "Unexpected sky label at index %d" % index)
		sky.item_selected.emit(index)
		Settings.load_preferences()
		_check(Settings.sky_style() == id, title + " sky selection must persist")
	_check(Settings.render_quality() == Settings.NATIVE_TAA, "Sky selection should leave AA alone")
	quality.item_selected.emit(2)
	_check(view.size == canvas_size, "Standard quality must keep the existing render size")
	_check(not pass_layer.visible and not sharpen.get_parent().visible, "Scaled presets must bypass sharpening")
	quality.item_selected.emit(Settings.NATIVE_UNFILTERED)
	Settings.load_preferences()
	_check(Settings.preferences.get("quality") == Settings.NATIVE_UNFILTERED, "Unfiltered selection must persist")
	_check(view.size == display.size and view.scaling_3d_scale == 1.0, "Native must render all 3840 × 2160 pixels")
	_check(view.get_visible_rect().size == Vector2(canvas_size), "Native mode must preserve HUD coordinates")
	_check(game.material == null and not view.use_taa and not pass_layer.visible and view.msaa_3d == Viewport.MSAA_DISABLED
			and view.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "Unfiltered must bypass dithering and AA")
	quality.item_selected.emit(Settings.NATIVE_TAA)
	_check(view.size == display.size and view.scaling_3d_scale == 1.0
			and view.get_visible_rect().size == Vector2(canvas_size), "TAA must retain native resolution and HUD layout")
	_check(game.material == null and view.use_taa and view.msaa_3d == Viewport.MSAA_DISABLED
			and view.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "Native TAA must use only temporal AA")
	Settings.load_preferences()
	_check(Settings.preferences.get("quality") == Settings.NATIVE_TAA, "Native TAA selection must persist")
	_check(pass_layer.visible and sharpen.get_parent().visible and Settings.preferences.get("taa_sharpen"),
			"Native TAA should restore the saved sharpening preference")
	_check(Settings.sky_style() == Settings.SkyStyle.CLASSIC, "Quality changes must retain the chosen sky")
	quality.item_selected.emit(Settings.NATIVE_UNFILTERED)
	_check(not view.use_taa and not pass_layer.visible and view.size == display.size,
			"Switching back to Unfiltered must disable TAA and sharpening")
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


func _check_sharpen_pixels(view: SubViewport) -> void:
	# Render the same edge before the pass and on the HUD. At 2x canvas scale
	# a one-pixel correction must still stop at the immediately adjacent pixels.
	var backdrop := CanvasLayer.new()
	backdrop.layer = -110
	view.add_child(backdrop)
	for row in 2:
		for side in 2:
			var patch := ColorRect.new()
			patch.color = Color("808080") if side == 0 else Color("efefef")
			patch.position = Vector2(side * 32, row * 16)
			patch.size = Vector2(32, 16)
			(backdrop if row == 0 else view).add_child(patch)
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	for row in 2:
		var expected := [128, 122, 245, 239] if row == 0 else [128, 128, 239, 239]
		for i in 4:
			var value := image.get_pixel(62 + i, 16 + row * 32).r8
			_check(absi(value - expected[i]) <= 1, "Incorrect edge at row %d, sample %d: %d" % [row, i, value])
