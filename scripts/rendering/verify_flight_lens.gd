extends SceneTree

## godot --headless --script res://scripts/rendering/verify_flight_lens.gd
const Main := preload("res://scenes/main.tscn")
const Review := preload("res://scripts/test/biome_transitions_test.gd")
const Lens := preload("res://scripts/rendering/flight_lens.gd")
const Blur := preload("res://scripts/rendering/flight_blur.gd")
const Teardown := preload("res://scripts/test/audio_teardown.gd")
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	GameSettings.preferences.clear()
	var main := Main.instantiate()
	# Suppress the normal New Game seed write and use a repeatable route.
	var terrain := main.get_node("SubViewport/GameWorld/TerrainManager")
	var authored := {}
	for key in ["biomes", "home_hangar", "relay_horizon", "sand_material", "track_node_path"]:
		authored[key] = terrain.get(key)
	terrain.set_script(Review.ReviewTerrain)
	for key in authored:
		terrain.set(key, authored[key])
	terrain.world_seed = 1337
	main.get_node("SubViewport/GameWorld/WeaponSelectMenu").open_on_ready = false
	root.add_child(main)
	current_scene = main
	paused = true
	var view := main.get_node("SubViewport") as SubViewport
	var lens := view.get_node("FlightLens") as Lens
	var director := view.get_node("GameWorld/EonDirector") as EonDirector
	director.preview_run = true
	var deadline := Time.get_ticks_msec() + 30000
	while not director.startup_complete or lens._ground.spawn_progress() < 1.0:
		if Time.get_ticks_msec() >= deadline:
			_check(false, "Campaign startup timed out")
			break
		await process_frame
		OS.delay_msec(4)

	var layer := view.get_node("TaaSharpen") as CanvasLayer
	var rect := layer.get_child(0) as ColorRect
	_check(layer.visible and layer.layer < 0 and layer.get_child_count() == 1
			and rect.material == lens._material and lens._material.get_shader_parameter("sharpen"),
			"Subtle must share the native sharpening pass below the HUD")
	var mask := Lens.LensMaterial.MASK.get_image()
	var clear := 0
	for x in range(0, mask.get_width(), 16):
		for y in range(0, mask.get_height(), 16):
			var c := mask.get_pixel(x, y)
			if c.r + c.g + c.b < 0.01:
				clear += 1
	_check(clear > 1000, "Lens coverage channels must leave clear glass between marks")

	var camera := view.get_camera_3d()
	var board := lens._board
	for edge in lens._ground.crossings:
		var source := Lens.DEPOSITS[edge.source]
		var target := Lens.DEPOSITS[edge.target]
		_check(lens._deposits_at(edge.x + edge.RADIUS).is_equal_approx(source)
				and lens._deposits_at(edge.x).is_equal_approx(source.lerp(target, 0.5))
				and lens._deposits_at(edge.x - edge.RADIUS).is_equal_approx(target),
				"Discontinuous lens exposure at %.0f m" % edge.x)
	_check(board.landed.is_connected(lens._landed) and director.eon_collected.is_connected(lens._collected)
			and lens._pool.ignited.is_connected(lens._explosion), "Missing flight event connection")
	var menu := view.get_node("GameWorld/UpgradeTowerMenu") as UpgradeTowerMenu
	_check(menu.visit_confirmed.is_connected(lens._visit), "Missing wait-until-dawn event")
	lens._landed(12.0)
	_check(lens._impact > 0.0 and lens._film.x > 0.0, "A hard landing should leave a trace")
	lens._local = Lens.DEPOSITS[Lens.Biome.SALT_FLATS]
	lens._deposit(0.3)
	_check(lens._film.x > 0.0 and lens._film.z > 0.0, "Salt should blend with existing dirt")
	lens._wet = 0.7
	var before := lens._film
	lens._visit([], false, false)
	_check(lens._film == before and lens._wet > 0.0, "An ordinary tower visit cleaned the glass")

	var point := camera.global_position - camera.global_basis.z * 8.0
	lens._pool.ignited.emit(point, Color.GOLD, 18.0)
	lens._pool.ignited.emit(point + Vector3.RIGHT, Color.BLUE, 1.0)
	_check(lens._flash_point == point and lens._soot > 0.0, "A weaker explosion stole the main impulse")
	lens._collected()
	lens._process(0.1)
	_check(lens._material.get_shader_parameter("pickup"), "EON should take priority over explosions")
	GameSettings.preferences.shake = false
	main.apply_preferences()
	lens._process(0.1)
	var motion: Vector4 = lens._material.get_shader_parameter("motion")
	_check(motion.w == 0.0, "Shake disabled should suppress lens distortion")
	GameSettings.preferences.lens_effects = GameSettings.LensEffects.OFF
	main.apply_preferences()
	_check(not lens.is_processing() and not lens._pool.ignited.is_connected(lens._explosion)
			and layer.visible and rect.material != lens._material, "Off should restore sharpening alone")
	GameSettings.preferences.taa_sharpen = false
	main.apply_preferences()
	_check(not layer.visible, "Off left an unused screen copy")
	await _check_motion_blur(main, layer, rect)
	lens._visit([], false, true)
	_check(lens._film == Vector4.ZERO and lens._soot == 0.0 and lens._wet == 0.0,
			"Waiting until dawn must clean all deposits, even while the lens is off")
	GameSettings.preferences.lens_effects = GameSettings.LensEffects.CINEMATIC
	main.apply_preferences()
	_check(layer.visible and rect.material == lens._material and not lens._material.get_shader_parameter("sharpen")
			and lens._material.get_shader_parameter("intensity") > 1.0, "Cinematic without sharpening")
	paused = false
	_check(await Teardown.new().unload_scene(self), "Campaign audio teardown")
	await process_frame
	print("Flight lens verification ", "failed" if _failed else "passed")
	quit(1 if _failed else 0)


func _check_motion_blur(main: Node, layer: CanvasLayer, rect: ColorRect) -> void:
	var blur := main.get_node("SubViewport/FlightBlur") as Blur
	var camera := blur._camera
	var original := camera.compositor
	_check(not blur.is_processing() and not blur._field, "Off allocated a motion field")
	GameSettings.preferences.motion_blur = true
	main.apply_preferences()
	if RenderingServer.get_rendering_device():
		for i in 4:
			await RenderingServer.frame_post_draw
		_check(blur._texture and camera.compositor != original and blur._field.needs_motion_vectors,
				"Camera did not publish a stable velocity field")
		_check(layer.visible and rect.material == blur._pass and not blur._pass.get_shader_parameter("sharpen"),
				"Blur alone should leave the lens and sharpening off")
		var field := blur._field
		GameSettings.preferences.lens_effects = GameSettings.LensEffects.SUBTLE
		main.apply_preferences()
		_check(blur._field == field and layer.get_child_count() == 1 and rect.material == blur._pass
				and blur._pass.get_shader_parameter("flight_velocity") == blur._texture,
				"Changing lenses should reuse the same pre-HUD pass and velocity field")
		GameSettings.preferences.lens_effects = GameSettings.LensEffects.OFF
	else:
		_check(not layer.visible and not blur._field, "Headless rendering tried to enable motion blur")
	GameSettings.preferences.reduced = true
	main.apply_preferences()
	_check(not layer.visible and not blur._field and camera.compositor == original,
			"Reduced motion should detach the field and release the screen copy")
	GameSettings.preferences.erase("motion_blur")
	GameSettings.preferences.erase("reduced")
