extends SceneTree

const DayNightCycleScript = preload("res://scripts/world/day_night_cycle.gd")
const NightSurvivalScript = preload("res://scripts/world/night_survival.gd")
const ExpeditionStateScript = preload("res://scripts/game/expedition_state.gd")

var _failed := false


func _init() -> void:
	call_deferred("_run_tests")


func _fail_unless(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failed = true


func _run_tests() -> void:
	_verify_phase_lengths()
	_verify_night_gate()
	_verify_kill_threshold()
	_verify_sun_arc()
	_verify_moon_tracks()
	_verify_desert_heat()
	var saved_preferences := GameSettings.preferences
	GameSettings.preferences = saved_preferences.duplicate()
	await _verify_warning_layout()
	for style in GameSettings.SkyStyle.values():
		GameSettings.preferences["sky_style"] = style
		_verify_sky_cycle()
	if DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() == "forward_plus":
		await _verify_cloud_motion()
	GameSettings.preferences = saved_preferences
	if _failed:
		quit(1)
		return
	print("Night survival verification passed.")
	quit(0)


func _verify_phase_lengths() -> void:
	_fail_unless(
		is_equal_approx(DayNightCycleScript.night_starts_at_fraction(180.0, 180.0), 0.5),
		"Equal day/night phases should split the cycle at 0.5"
	)
	_fail_unless(
		is_equal_approx(DayNightCycleScript.night_starts_at_fraction(180.0, 180.0) * 360.0, 180.0),
		"Night should begin after 180 seconds when both phases are 180"
	)


func _verify_night_gate() -> void:
	_fail_unless(
		NightSurvivalScript.NIGHT_WARNING_TEXT
		== "Night has arrived. Get to an upgrade tower or face the darkness.",
		"Night warning copy mismatch"
	)
	_fail_unless(
		is_equal_approx(NightSurvivalScript.UNPROTECTED_KILL_SEC, 30.0),
		"Unprotected night kill should be 30 seconds"
	)


func _verify_warning_layout() -> void:
	var view := SubViewport.new()
	view.disable_3d = true
	view.size = Vector2i(1920, 1080)
	root.add_child(view)
	var night := NightSurvivalScript.new()
	view.add_child(night)
	var hud := preload("res://scenes/ui/glider_hud.tscn").instantiate() as GliderHUD
	view.add_child(hud)
	var panel := hud._night_warning_panel
	night.night_warning.emit()
	for width in [1920, 640, 1280]:
		view.size = Vector2i(width, width * 9 / 16)
		for percent in [100, 140, 90]:
			GameSettings.preferences["hud_size"] = percent
			hud.apply_preferences()
			await process_frame
			await process_frame
			var rect := panel.get_rect()
			_fail_unless(panel.visible and hud._night_warning_label.get_line_count() == 1
				and panel.size.is_equal_approx(panel.get_combined_minimum_size()),
				"Night warning retained empty space at %d px, %d%%" % [width, percent])
			_fail_unless(rect.position.y >= hud.get_node("TopCenter").get_rect().end.y
				and absf(rect.get_center().x - width * 0.5) <= 1.0 and rect.size.x < width,
				"Night warning must fit below the compass at %d px, %d%%" % [width, percent])
	hud._update_night_warning(3.0)
	_fail_unless(not panel.visible, "Night warning did not expire")
	view.free()


func _verify_kill_threshold() -> void:
	_fail_unless(
		not NightSurvivalScript.should_kill_unprotected(29.9),
		"Should not kill before 30 unprotected seconds"
	)
	_fail_unless(
		NightSurvivalScript.should_kill_unprotected(30.0),
		"Should kill at 30 unprotected seconds"
	)
	_fail_unless(
		NightSurvivalScript.should_kill_unprotected(45.0),
		"Should kill after 30 unprotected seconds"
	)


func _verify_sun_arc() -> void:
	var day_phase := 240.0
	var night_phase := 240.0
	var day_fraction := DayNightCycleScript.night_starts_at_fraction(day_phase, night_phase)
	var max_elev := 32.0
	var boot_t := 20.0 / (day_phase + night_phase)

	var boot_pos := DayNightCycleScript.sun_position_for_time(boot_t, day_fraction, max_elev)
	_fail_unless(boot_pos.y > 0.0, "Boot sun should be above the horizon (got y=%.3f)" % boot_pos.y)

	var noon_pos := DayNightCycleScript.sun_position_for_time(day_fraction * 0.5, day_fraction, max_elev)
	_fail_unless(
		absf(rad_to_deg(asin(clampf(noon_pos.y, -1.0, 1.0))) - max_elev) < 0.5,
		"Noon sun elevation should match max (got %.1f deg)" % rad_to_deg(asin(noon_pos.y))
	)
	_fail_unless(noon_pos.z > 0.5, "Noon sun should be in the southern sky (+Z)")

	var dawn_pos := DayNightCycleScript.sun_position_for_time(0.0, day_fraction, max_elev)
	_fail_unless(dawn_pos.x > 0.5, "Dawn sun should rise in the east (+X)")

	var dusk_pos := DayNightCycleScript.sun_position_for_time(
		day_fraction - 0.001,
		day_fraction,
		max_elev
	)
	_fail_unless(dusk_pos.x < -0.5, "Dusk sun should set in the west (-X)")
	var after_dusk := DayNightCycleScript.sun_position_for_time(day_fraction + 0.001, day_fraction, max_elev)
	var before_dawn := DayNightCycleScript.sun_position_for_time(0.999, day_fraction, max_elev)
	_fail_unless(after_dusk.y < 0.0 and after_dusk.distance_to(dusk_pos) < 0.02, "Sun jumped at sunset")
	_fail_unless(before_dawn.y < 0.0 and before_dawn.distance_to(dawn_pos) < 0.02, "Sun jumped at sunrise")


func _verify_desert_heat() -> void:
	var cycle := DayNightCycleScript.new()
	var day := cycle.get_day_fraction()
	var dawn := DayNightCycleScript.DesertHeat.intensity(0.0, cycle.get_heat_factor(), 0.0)
	cycle.time_normalized = day * 0.5
	var noon := DayNightCycleScript.DesertHeat.intensity(0.5, cycle.get_heat_factor(), 0.0)
	var shadow := DayNightCycleScript.DesertHeat.intensity(0.5, cycle.get_heat_factor(), 1.0)
	cycle.time_normalized = day * 0.95
	var sunset := DayNightCycleScript.DesertHeat.intensity(0.95, cycle.get_heat_factor(), 0.0)
	cycle.time_normalized = day
	var night := DayNightCycleScript.DesertHeat.intensity(1.0, cycle.get_heat_factor(), 0.0)
	_fail_unless(dawn > 0.0 and dawn < sunset and sunset < noon and is_equal_approx(noon, 1.0),
			"Heat should peak at noon and linger over the title's sunset")
	_fail_unless(night == 0.0 and shadow == 0.0, "Both dusk and local night should clear heat distortion")
	cycle.free()


func _verify_moon_tracks() -> void:
	var a := DayNightCycleScript.moon_direction(0.476, true)
	var b := DayNightCycleScript.moon_direction(0.476, false)
	_fail_unless(a.is_normalized() and b.is_normalized() and a.y > 0.1 and b.y > 0.1
			and a.x < 0.0 and b.x < 0.0 and a.z > 0.0 and b.z < 0.0,
			"The first sunset should frame two separate moons to the west")
	var next_a := DayNightCycleScript.moon_direction(0.49, true)
	var next_b := DayNightCycleScript.moon_direction(0.49, false)
	_fail_unless(next_a.y > a.y and next_b.y < b.y and a.angle_to(next_a) > b.angle_to(next_b),
			"Phobos rises faster than Deimos sets")


func _verify_sky_cycle() -> void:
	var cycle := DayNightCycleScript.new()
	var world := WorldEnvironment.new()
	world.environment = load("res://assets/environment/game_world_env.tres")
	var sun := DirectionalLight3D.new()
	var camera := Camera3D.new()
	cycle.add_child(world)
	cycle.add_child(sun)
	cycle.add_child(camera)
	cycle.world_environment_path = cycle.get_path_to(world)
	cycle.sun_path = cycle.get_path_to(sun)
	# Unequal durations catch accidental assumptions about a 50/50 split.
	cycle.day_phase_sec = 300.0
	cycle.night_phase_sec = 150.0
	root.add_child(cycle)
	camera.make_current()
	var sky := world.environment.sky.sky_material as ShaderMaterial
	_fail_unless(sky != null and sky.shader != null, "Game environment should bind the selected sky")
	if sky == null:
		cycle.free()
		return
	var boot: Color = sky.get_shader_parameter("horizon_color")
	var day := cycle.get_day_fraction()
	var night := 1.0 - day
	cycle.time_normalized = day * 0.5
	cycle._apply_time_visuals()
	var zenith: Color = sky.get_shader_parameter("zenith_color")
	var terraform := GameSettings.sky_style() == GameSettings.SkyStyle.FAILED_TERRAFORMING
	var has_moons := terraform or GameSettings.sky_style() == GameSettings.SkyStyle.MARS_V2
	if GameSettings.sky_style() != GameSettings.SkyStyle.CLASSIC:
		if terraform:
			_fail_unless(sky.shader == DayNightCycleScript.TERRAFORM_SHADER and zenith.b > zenith.r,
					"Failed Terraforming should have blue upper air at noon")
			_verify_weather(cycle, sky, camera)
		else:
			var shader := DayNightCycleScript.MARS_V2_SHADER if has_moons else DayNightCycleScript.MARS_SHADER
			_fail_unless(sky.shader == shader and zenith.r > zenith.b,
					"Mars should have a warm dusty sky at noon")
		if has_moons:
			var shared := preload("res://shaders/mars_atmosphere.gdshaderinc").code
			_fail_unless(shared.contains("weather : repeat_enable, filter_nearest_mipmap")
					and not shared.contains("filter_linear"), "Moon surfaces must preserve nearest sampling")
			if not terraform:
				_fail_unless(not sky.shader.code.contains("filter_linear"), "Mars V2 should preserve nearest filtering")
			_fail_unless(sky.get_shader_parameter("phobos_direction").is_equal_approx(
					DayNightCycleScript.moon_direction(0.25, true)), "Noon must account for unequal day lengths")
	else:
		_fail_unless(sky.shader == DayNightCycleScript.CLASSIC_SHADER and zenith.is_equal_approx(Color("09589d"))
			and sky.get_shader_parameter("cloud_noise") != null, "Classic should keep its blue noon and cloud volume")
	_fail_unless(sky.get_shader_parameter("weather") != null, "Missing cloud weather map")
	for fraction in [0.14, 0.91]:
		cycle.time_normalized = day * fraction
		cycle._apply_time_visuals()
		_fail_unless(sun.light_color.r > sun.light_color.b + 0.3, "Golden hour should warm the dunes")
		var direction: Vector3 = sky.get_shader_parameter("sun_direction")
		_fail_unless(direction.is_equal_approx(sun.basis.z), "Sun disc should follow the directional light")

	cycle.time_normalized = 0.0
	cycle._apply_time_visuals()
	var dawn: Color = sky.get_shader_parameter("horizon_color")
	cycle.time_normalized = day
	cycle._apply_time_visuals()
	var dusk: Color = sky.get_shader_parameter("horizon_color")
	_fail_unless(dusk.g < dawn.g and dusk.b < dawn.b, "Sunset should be redder than sunrise")

	var twilight := DayNightCycleScript.TWILIGHT_FRACTION * 0.5
	var transmission := exp(-NightVolume.DENSITY * NightVolume.RADIUS_M)
	for fraction in [twilight, 1.0 - twilight]:
		cycle.time_normalized = day + fraction * night
		cycle._apply_time_visuals()
		var blue: Color = sky.get_shader_parameter("horizon_color")
		_fail_unless(cycle.is_night() and blue.b > blue.r and blue.b > 0.65, "Blue hour should be cool and luminous")
		_fail_unless(is_equal_approx(sky.get_shader_parameter("local_night"), 0.5), "Twilight should fade gradually")
		if has_moons:
			_fail_unless(is_equal_approx(sky.get_shader_parameter("twilight"), 1.0),
					"Blue hour should have a cool fill on both ends of the night")
		var gain: float = sky.get_shader_parameter("star_gain")
		_fail_unless(is_equal_approx(gain * lerpf(1.0, transmission, 0.5), 1.0),
			"Twilight haze should preserve the stars' natural fade")

	_fail_unless(get_nodes_in_group("night_volume").is_empty(), "Clock haze must not create a boss volume")
	var volume := NightVolume.new()
	cycle.add_child(volume)
	volume.mark_formed()
	cycle.time_normalized = day * 0.5
	cycle._apply_time_visuals()
	var midnight: Color = sky.get_shader_parameter("horizon_color")
	var fog_density := world.environment.fog_density
	var boss_material := volume.get_node("Mesh").material_override as ShaderMaterial
	_fail_unless(not cycle.is_night(), "Local night should not change the clock")
	_fail_unless(is_equal_approx(sky.get_shader_parameter("star_gain"), 1.0), "Boss-only night should keep its original stars")
	_fail_unless(midnight.is_equal_approx(DayNightCycleScript.MIDNIGHT[DayNightCycleScript.HORIZON]), "Night volume should darken the daytime sky")
	if terraform:
		_fail_unless(not cycle._weather.visible, "A Sun Eater should suppress projected cloud shadows")
	var haze := cycle._night_haze
	_fail_unless(haze != null and not haze.visible, "Daylight should clear the clock haze")
	if haze == null:
		cycle.free()
		return

	var material := haze.material_override as ShaderMaterial
	for fraction in [0.1, 0.5, 0.9]:
		camera.position += Vector3(140.0, 12.0, -8.0)
		cycle.time_normalized = day + fraction * night
		cycle._apply_time_visuals()
		_fail_unless(haze.visible and haze.global_position.is_equal_approx(camera.global_position),
			"Clock haze should stay centered on a moving camera")
		_fail_unless(midnight.is_equal_approx(sky.get_shader_parameter("horizon_color"))
			and is_equal_approx(fog_density, world.environment.fog_density), "Clock night should match the boss sky and fog")
		_fail_unless(sun.basis.z.y > 0.4, "Night fill should stay above the dune crests")
		_fail_unless(is_equal_approx(sky.get_shader_parameter("star_gain") * transmission, 1.0),
			"Clock haze should preserve the original starlight")
		for key in ["radius_m", "density", "night_color", "edge_fade_m", "alpha_mul"]:
			_fail_unless(material.get_shader_parameter(key) == boss_material.get_shader_parameter(key),
				"Clock haze should match the boss's %s" % key)

	volume.global_position = camera.global_position
	cycle._apply_time_visuals()
	_fail_unless(not haze.visible, "Clock haze should not stack with the Sun Eater")
	volume.set_visuals_enabled(false)
	cycle.time_normalized = day
	cycle._apply_time_visuals()
	_fail_unless(haze.visible and midnight.is_equal_approx(sky.get_shader_parameter("horizon_color")),
		"Hiding the boss sphere at dusk should keep the camera inside it dark")
	volume.free()
	cycle.skip_to_dawn()
	_fail_unless(not haze.visible, "Tower wait should clear the haze immediately")
	_fail_unless(is_equal_approx(sky.get_shader_parameter("star_gain"), 1.0), "Dawn should reset star brightness")
	_fail_unless(boot.is_equal_approx(sky.get_shader_parameter("horizon_color")), "Tower wait should restore morning light")
	if has_moons:
		var sol := 1.0 + 0.5 * cycle.time_normalized / day
		_fail_unless(sky.get_shader_parameter("deimos_direction").is_equal_approx(
				DayNightCycleScript.moon_direction(sol, false)), "Tower waits must advance the moons to the next sol")
		cycle.time_normalized = 1.0 - 0.001 / cycle.get_full_cycle_sec()
		cycle._apply_time_visuals()
		var before: Vector3 = sky.get_shader_parameter("phobos_direction")
		cycle._process(0.002)
		var after: Vector3 = sky.get_shader_parameter("phobos_direction")
		_fail_unless(before.distance_to(after) < 0.001, "A natural dawn must not reset Phobos")
	cycle.free()


func _verify_weather(cycle: DayNightCycle, sky: ShaderMaterial, camera: Camera3D) -> void:
	var weather := cycle._weather
	var dunes := TerrainManager.DistantDunes.new(42, StandardMaterial3D.new())
	cycle.add_child(dunes)
	dunes.follow(camera.global_position)
	var sand := dunes.material_override as ShaderMaterial
	var env := cycle._environment.environment
	_fail_unless(is_equal_approx(env.fog_density, 0.00102)
			and sand.get_shader_parameter(&"horizon_color").is_equal_approx(sky.get_shader_parameter(&"horizon_color")),
			"Noon should open up the middle distance and match the far dunes to the sky")
	for flow in [Vector3(4, 0, 0.7), Vector3(4, 2, 0.35), Vector3.ZERO]:
		dunes.set_dust_flow(flow)
		_fail_unless(sky.get_shader_parameter(&"dust_flow") == flow and sand.get_shader_parameter(&"dust_flow") == flow,
				"Air and ground haze must follow the same wind turns, opacity and calm")
	var shadow := weather._shadows[0]
	var map: Vector4 = sky.get_shader_parameter(&"storm_map")
	var original := shadow.position
	_fail_unless(weather.visible and shadow.albedo_mix > 0.0 and shadow.size.x == map.w
			and shadow.cull_mask == TerrainManager.GROUND_LIGHT_MASK, "Noon shadows should fall on the dunes")
	_fail_unless(sky.get_shader_parameter(&"vapor") != null
			and sky.get_shader_parameter(&"coverage") == shadow.texture_albedo, "Use the same clouds for rain and shade")
	_fail_unless(sky.get_shader_parameter(&"cloud_weather") == sky.get_shader_parameter(&"weather"),
			"Clouds and moons should reuse the same noise texture with independent sampling")
	cycle._wind_seconds += 3.0
	cycle._apply_time_visuals()
	var moved: Vector4 = sky.get_shader_parameter(&"storm_map")
	var drift := Vector3(map.x - moved.x, 0.0, map.y - moved.y)
	_fail_unless(drift.length() > 1.0 and (shadow.position - original).distance_to(drift) < 0.002,
			"Wind must move the cloud bank and its footprint together")
	var stationary := shadow.position
	camera.position.x -= map.w
	cycle._apply_time_visuals()
	_fail_unless(shadow.position.is_equal_approx(stationary + camera.position)
			and sky.get_shader_parameter(&"storm_map") == moved, "Tiling must not drag weather with the rider")
	camera.position = Vector3.ZERO
	var time := cycle.time_normalized
	paused = true
	GameSettings.preferences["sky_style"] = GameSettings.SkyStyle.MARS_V2
	cycle.apply_preferences()
	dunes.follow(camera.global_position)
	var drifted := Vector3(-10, 15, 0.6)
	dunes.set_dust_flow(drifted)
	_fail_unless(cycle._mars_v2_sky.get_shader_parameter(&"dust_flow") == drifted,
			"Mars V2 moons must receive the wind over the dunes")
	_fail_unless(not sand.get_shader_parameter(&"terraform") and sky.get_shader_parameter(&"dust_flow") == Vector3.ZERO
			and is_equal_approx(env.fog_density, 0.00130), "Mars V2 should retain its own haze")
	_fail_unless(not weather.visible and cycle._sky_material == cycle._mars_v2_sky,
			"Switching to Mars V2 in pause should immediately clear storm shadows")
	GameSettings.preferences["sky_style"] = GameSettings.SkyStyle.FAILED_TERRAFORMING
	cycle.apply_preferences()
	dunes.follow(camera.global_position)
	_fail_unless(sand.get_shader_parameter(&"terraform") and sky.get_shader_parameter(&"dust_flow") == drifted,
			"Switching back while paused should pick up the current ground wind immediately")
	dunes.free()
	_fail_unless(weather.visible and cycle._weather == weather and shadow.position == stationary
			and cycle.time_normalized == time, "Switching back should resume the paused weather in place")
	paused = false


func _verify_cloud_motion() -> void:
	# Fixed noon lighting isolates the animated sky from the terrain and sun cycle.
	GameSettings.preferences["sky_style"] = GameSettings.SkyStyle.FAILED_TERRAFORMING
	GameSettings.preferences["taa_sharpen"] = true
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(1280, 720)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var quality := preload("res://scripts/rendering/viewport_quality.gd").new(view)
	var cycle := DayNightCycleScript.new()
	var world := WorldEnvironment.new()
	world.environment = load("res://assets/environment/game_world_env.tres")
	cycle.add_child(world)
	cycle.world_environment_path = cycle.get_path_to(world)
	var camera := Camera3D.new()
	camera.fov = 74.0
	camera.rotation = Vector3(0.45, PI * 0.5, 0.0)
	cycle.add_child(camera)
	view.add_child(cycle)
	cycle.set_process(false)
	cycle.time_normalized = cycle.get_day_fraction() * 0.5
	var sky := cycle._sky_material as ShaderMaterial
	var vapor := sky.get_shader_parameter(&"vapor") as NoiseTexture3D
	var cover := sky.get_shader_parameter(&"coverage") as NoiseTexture2D
	var ice := sky.get_shader_parameter(&"cloud_weather") as NoiseTexture2D
	for tick in 600:
		if cover.get_image() and ice.get_image() and not vapor.get_data().is_empty():
			break
		await process_frame
	_fail_unless(cover.get_image() and ice.get_image() and not vapor.get_data().is_empty(), "Sky noise failed to load")
	for motion: String in ["still", "ride", "turn", "unfiltered"]:
		var taa := motion != "unfiltered"
		GameSettings.preferences["quality"] = GameSettings.NATIVE_TAA if taa else GameSettings.NATIVE_UNFILTERED
		quality.apply()
		var older: Image
		var previous: Image
		var flashes := 0
		var shimmer := 0
		var samples := 0
		# Settle the history, then move with the same TAA and sharpening as
		# gameplay. A slow pan exposes alternating jumps in the thin ice bands.
		for i in range(-24, 24):
			var t := maxf(i, 0.0) / 60.0
			cycle._wind_seconds = t
			camera.position = Vector3(0.0 if motion == "still" else -26.0 * t, 12.0, 0.0)
			camera.rotation.y = PI * 0.5 + (0.07 * t if motion == "turn" else 0.0)
			cycle._apply_time_visuals()
			await RenderingServer.frame_post_draw
			if i < 0:
				continue
			var frame := view.get_texture().get_image()
			if older:
				# A steady brightness ramp cancels across three frames.
				for y in range(2, 540, 8):
					for x in range(2, 1280, 8):
						var ends := older.get_pixel(x, y).g8 + frame.get_pixel(x, y).g8
						var change := absi(ends - 2 * previous.get_pixel(x, y).g8)
						if change > 3:
							shimmer += 1
						if change > 10:
							flashes += 1
						samples += 1
			older = previous
			previous = frame
		print("Clouds ", motion, "  shimmer ", shimmer, "  flashes ", flashes, " / ", samples)
		# A frozen sky would also score well. Check the shader received the
		# latest camera position and direction before the frame was drawn.
		var rays: Projection = sky.get_shader_parameter(&"cloud_view")
		if taa:
			var pose := Projection(camera.get_camera_transform())
			_fail_unless(rays.w.is_equal_approx(pose.w) and rays.z.is_equal_approx(pose.z),
					"Clouds lost the camera during " + motion)
		else:
			_fail_unless(rays == Projection.ZERO, "Cloud projection stayed active after disabling TAA")
		if motion == "turn":
			# Moving edges naturally produce more contrast than a straight ride.
			_fail_unless(shimmer < samples * 0.03 and flashes < samples * 0.002, "Cloud jitter in turns")
		else:
			_fail_unless(shimmer < samples * 0.002 and flashes < samples * 0.0006, "Unstable clouds " + motion)
	view.free()
