extends SceneTree

## godot --headless --path . --script res://scripts/ui/verify_menu_sunset.gd
const Menu := preload("res://scenes/ui/main_menu.tscn")
const Sunset := preload("res://scenes/ui/menu_sunset.tscn")
const RiderWind := preload("res://scripts/player/rider_wind.gd")
const GliderSand := preload("res://scripts/player/glider_sand.gd")
const Density := preload("res://scripts/materials/texel_density.gd")
var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _initialize() -> void:
	_run.call_deferred()


func _check_quality(menu: Control, scene: SubViewport, display: SubViewport) -> void:
	var canvas := display.size_2d_override
	var material := menu.get_node("Background").material as ShaderMaterial
	var sharpen := scene.get_node("TaaSharpen") as CanvasLayer
	var rect := sharpen.get_child(0) as ColorRect
	var lens := scene._lens as ShaderMaterial
	_check(scene.size == Vector2i(3840, 2160) and scene.use_taa,
			"Default menu should start at native 4K with temporal AA")
	_check(sharpen.visible and sharpen.get_child_count() == 1 and rect.material == lens
			and lens.get_shader_parameter("sharpen") and lens.get_shader_parameter("intensity") == 1.0,
			"Subtle must share the menu sharpening pass")
	GameSettings.preferences["taa_sharpen"] = false
	call_group(&"preferences_listener", &"apply_preferences")
	_check(sharpen.visible and not lens.get_shader_parameter("sharpen"),
			"Turning off sharpening should leave the menu lens active")
	GameSettings.preferences["lens_effects"] = GameSettings.LensEffects.OFF
	call_group(&"preferences_listener", &"apply_preferences")
	_check(scene.use_taa and not sharpen.visible, "The menu should support plain TAA")
	_check(not scene._lens.enabled and rect.material != lens, "Off must detach the lens")
	GameSettings.preferences.erase("taa_sharpen")
	for level in [GameSettings.NATIVE_UNFILTERED, 0, 1, 2, GameSettings.NATIVE_TAA]:
		GameSettings.preferences["quality"] = level
		call_group(&"preferences_listener", &"apply_preferences")
		var native: bool = level >= GameSettings.NATIVE_UNFILTERED
		var scale_3d: float = 1.0 if native else [0.6, 0.8, 1.0][level]
		_check(scene.size == (display.size if native else canvas) and is_equal_approx(scene.scaling_3d_scale, scale_3d),
				"Incorrect menu render dimensions at quality %s" % level)
		_check(scene.use_taa == (level != GameSettings.NATIVE_UNFILTERED)
				and scene.msaa_3d == (Viewport.MSAA_DISABLED if native else Viewport.MSAA_8X)
				and scene.screen_space_aa == (Viewport.SCREEN_SPACE_AA_DISABLED if native else Viewport.SCREEN_SPACE_AA_FXAA),
				"Incorrect menu anti-aliasing at quality %s" % level)
		_check(material.get_shader_parameter("dither_sunset") == (not native),
				"Only scaled presets should apply presentation dithering")
		_check(sharpen.visible == (level == GameSettings.NATIVE_TAA),
				"Only Native TAA should sharpen the live menu")
		_check(menu.size == Vector2(canvas), "Changing quality must preserve menu layout")
	GameSettings.preferences["lens_effects"] = GameSettings.LensEffects.CINEMATIC
	call_group(&"preferences_listener", &"apply_preferences")
	_check(rect.material == lens and lens.get_shader_parameter("intensity") > 1.0,
			"Cinematic should immediately update the live menu")
	GameSettings.preferences.erase("lens_effects")
	call_group(&"preferences_listener", &"apply_preferences")
	for size in [Vector2i(1280, 720), Vector2i(2560, 1440), Vector2i(3840, 2160)]:
		display.size = size
		_check(scene.size == size, "Native menu should follow window resize to %s" % size)


func _check_hilltop(scene: SubViewport) -> void:
	var field := scene.get_node("Terrain") as TerrainManager
	var rest: Vector3 = scene._rest_pose.origin
	_check(Vector2(rest.x, rest.z).length() < DuneHeight.HOME_BLEND_RADIUS,
			"Title rider should overlook the dunes from the starter hill")
	_check(is_equal_approx(rest.y, field.sample_height(rest.x, rest.z) + 0.853),
			"Title glider must hover over the graded summit")
	var horizon := field._distant_dunes.material_override as ShaderMaterial
	var tint: Color = horizon.get_shader_parameter("sand_tint")
	_check(tint.is_equal_approx(Color(1.04, 0.845, 0.705)), "Title lost the campaign dune palette")
	var patches := 0
	for tile in field.get_children():
		if not tile is MeshInstance3D or tile == field._distant_dunes:
			continue
		var sand := tile.material_override as ShaderMaterial
		_check(sand != null and sand.shader == preload("res://shaders/test/dunes.gdshader")
				and tint.is_equal_approx(sand.get_shader_parameter("sand_tint")),
				"Title ground must use the same dunes as the horizon")
		patches += 1
	_check(patches > 0, "Missing foreground dunes")
	var visual := scene.get_node("Towers").get_child(0).get_node("OutpostVisual")
	var approach := visual.get_node("Approach") as MeshInstance3D
	_check(approach.visible and approach.visibility_parent.is_empty() and not visual.get_node("Horizon").visible,
			"The title's narrow lens should show the detailed antenna at the first relay")
	_check(field.relay_horizon != null and field.relay_horizon.resource_local_to_scene
			and approach.material_overlay == field.relay_horizon, "Title relay needs its own horizon haze")
	var wind := scene.get_node("WindStreaks") as WindStreaks
	for layer in [wind._material, wind._dust_material, wind._plume_material]:
		_check(layer.get_shader_parameter(&"close_up_texels_per_m") == Density.CHARACTER
				and layer.get_shader_parameter(&"full_resolution_noise") == true,
				"Title sand should use full noise detail on the rider's grid")
	_check(not wind._far_material.get_shader_parameter(&"close_up_texels_per_m"),
			"Wide distant streams should keep the gameplay grid")


func _check_orbit(menu: Control, scene: SubViewport) -> void:
	var camera := scene.get_camera_3d()
	var opening_fov := camera.fov
	var lens_mm := 20.25 / (2.0 * tan(deg_to_rad(opening_fov * 0.5)))
	_check(is_equal_approx(lens_mm, 85.0), "Eve's portrait needs the 85 mm lens")
	var rig := scene.get_node(scene.SKELETON) as Skeleton3D
	var head := rig.get_bone_global_pose(rig.find_bone("mixamorig_Head"))
	var eye_height := rig.to_global(head.origin).y + 0.07
	_check(is_zero_approx(camera.rotation.x) and absf(camera.global_position.y - eye_height) < 0.015,
			"Open level with Eve's goggles, with no upward or downward tilt")
	var portrait := (rig.get_node("Head") as MeshInstance3D).mesh
	var source := preload("res://resources/meshes/glider_skin/head.res")
	var skin := portrait.surface_get_material(0) as StandardMaterial3D
	var baked := portrait.surface_get_arrays(0)
	var original := source.surface_get_arrays(0)
	_check(portrait == preload("res://resources/meshes/glider_skin/menu_head.res")
			and portrait.surface_get_array_len(0) == source.surface_get_array_len(0),
			"Use the shared head with the original wind mask indexing")
	for channel in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
		_check(baked[channel] == original[channel], "Keep Eve's skin binds, UVs and topology")
	var landmarks = baked[Mesh.ARRAY_CUSTOM0]
	_check(landmarks is PackedFloat32Array and landmarks.size() == portrait.surface_get_array_len(0) * 3,
			"Bake the portrait's bind-pose coordinates for every vertex")
	_check(scene._motion.hair.shader == RiderWind.HEAD_SHADER
			and scene._motion.hair.get_shader_parameter(&"wind_mask") == RiderWind.HAIR
			and scene._motion.jacket.shader == RiderWind.SHADER,
			"Limit the portrait shading to Eve's head and preserve her wind mask")
	_check(skin.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST
			and skin.get_meta(&"coverage_samples", 1) == 8
			and scene._motion.hair.get_shader_parameter(&"base_map") == skin.albedo_texture,
			"Keep the portrait's nearest-filtered face colours when applying rider wind")
	var wisps := rig.get_node("mixamorig_Head/LooseHair") as MeshInstance3D
	_check(wisps.mesh == RiderWind.WISPS and wisps.material_override == scene._motion._strands
			and scene._motion._strands.shader == RiderWind.WISP_SHADER,
			"Use the rider's wind and stepped shading on the fine menu strands")
	var frame := rig.get_node("mixamorig_Head/Goggles") as MeshInstance3D
	_check(frame.get_active_material(0).get_shader_parameter(&"portrait_finish") == true,
			"Keep the portrait finish on the goggle frame")
	var board := scene.get_node("Rider/Model/GliderRoot/GliderBoard") as MeshInstance3D
	var mast := scene.get_node("Rider/Model/GliderRoot/SailPivot/MastBase") as MeshInstance3D
	_check(frame.get_active_material(0).shader == GliderSand.FRAME
			and board.get_active_material(0).shader == GliderSand.SKIN
			and mast.get_active_material(0).shader == GliderSand.MAST
			and scene._motion.jacket.get_shader_parameter(&"sleeve_ink") == GliderSand.SLEEVE,
			"Use the gameplay gear and shoulder markings in the title orbit")
	var glass := frame.get_node("Lenses") as MeshInstance3D
	var coating := glass.get_active_material(0) as ShaderMaterial
	var reflection := scene.get_node("Reflection") as SubViewport
	_check(coating != null and coating.resource_local_to_scene
			and coating.shader == preload("res://shaders/menu_goggles.gdshader")
			and glass.material_overlay == null and coating.next_pass == null
			and coating.get_shader_parameter(&"strength") > 0.0
			and coating.get_shader_parameter(&"landscape") == reflection.get_texture()
			and reflection.find_world_3d() == scene.find_world_3d()
			and reflection.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"Show only the captured sunset on the portrait glass, with no second reflection")
	_check(scene._key.visible and scene._bounce.visible and scene._bounce.get_parent() == frame
			and (scene._key.light_cull_mask & glass.layers) == 0,
			"Portrait light must follow the cheek and leave the glass free of glare")
	_check(absf(frame.global_basis.x.normalized().y) < sin(deg_to_rad(1.5)),
			"Eve should hold the goggles level in the close-up")
	for part: MeshInstance3D in [frame, glass]:
		var points: PackedVector3Array = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var positions := {}
		for point in points:
			positions[point] = true
		for point in points:
			if not positions.has(Vector3(-point.x, point.y, point.z)):
				_check(false, "%s must mirror across the bridge" % part.name)
				break
	_check(not menu._buttons_box.visible and not menu._brand.visible and not menu._vestiges.visible,
			"The wide menu must stay hidden while waiting for input")
	var accept := InputEventJoypadButton.new()
	accept.button_index = JOY_BUTTON_A
	accept.pressed = true
	menu.get_viewport().push_input(accept)
	menu._update_sunset(0.5, false)
	menu._update_intro(menu.ORBIT_SECONDS * 0.5, false)
	_check(camera.fov > opening_fov and camera.fov < 34.0 and not menu._buttons_box.visible,
			"A must start a continuous pullback before revealing the menu")
	_check(not scene._key.visible and not scene._bounce.visible and glass.get_active_material(0) == coating
			and is_zero_approx(coating.get_shader_parameter(&"strength")),
			"Fade the sunset without flashing the riding mirror during the orbit")
	menu._update_intro(menu.ORBIT_SECONDS * 0.5, false)
	_check(glass.material_overlay == null and reflection.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"The wide shot should have no extra lens pass or reflection render")
	_check(menu._intro == null and menu._play_button.has_focus() and not menu._starting_game,
			"Ending the orbit should focus Play without launching it")
	_check(camera.fov == 34.0 and camera.attributes == scene._wide_attributes
			and camera.position.is_equal_approx(scene._wide_position),
			"Restore the original wide camera, including its depth of field")


func _run() -> void:
	# Record real run heights on both sides of tower boundaries. The title
	# must match these samples even after a different run has been staged.
	LevelRun.ensure(1337)
	var dunes := DuneHeight.new(1337)
	dunes.prepare_home_pad()
	var heights := {}
	for x in [-20, -44, -80, -524.4, -896, -1000, -1460, -2000, -3500]:
		heights[x] = dunes.sample_height(x, -30)
	LevelRun.ensure(736)
	var original_speed := Engine.time_scale
	var saved := GameSettings.preferences.duplicate()
	GameSettings.preferences.erase("quality")
	GameSettings.preferences.erase("taa_sharpen")
	GameSettings.preferences.erase("lens_effects")
	GameSettings.preferences["sky_style"] = GameSettings.SkyStyle.MARS_V2
	GameSettings.preferences["reduced"] = true
	var display := SubViewport.new()
	display.size = Vector2i(3840, 2160)
	display.size_2d_override = Vector2i(1920, 1080)
	display.size_2d_override_stretch = true
	display.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(display)
	var menu := Menu.instantiate()
	display.add_child(menu)
	var background := menu.get_node("Background") as TextureRect
	# Headless runs normally skip the presentation. Exercise both paths here.
	if not menu._intro:
		menu._show_intro()
		menu.apply_preferences()
	_check(background.texture.resource_path.ends_with("/portrait_mars_v2.webp"),
			"Use the portrait matching the selected sky on the very first frame")
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	display.push_input(space)
	menu._update_intro(0.0, true)
	_check(background.texture.resource_path.ends_with("/sunset_mars_v2.webp"),
			"Space should immediately reveal the saved wide shot with reduced motion")
	GameSettings.preferences.erase("sky_style")
	call_group(&"preferences_listener", &"apply_preferences")
	_check(background.texture.resource_path.ends_with("/sunset.webp"),
			"Reduced motion must follow the default sky without a live viewport")
	GameSettings.preferences.erase("reduced")
	menu._show_intro()
	var scene := Sunset.instantiate() as SubViewport
	# Headless builds skip the automatic visual load.
	menu._sunset_requested = true
	menu._attach_sunset(scene)
	for frame in 300:
		if scene.has_frame:
			break
		await create_timer(0.01).timeout
	_check(scene.has_frame, "The desert must finish generating")
	var portrait_light: Vector4 = scene._lens.get_shader_parameter("key_light")
	_check(is_zero_approx(portrait_light.z), "Sun flare leaked into the opening portrait")
	_check_orbit(menu, scene)
	# The simulated orbit ran between frames. Let the live sunset sample the wide camera.
	await process_frame
	_check(not ResourceLoader.has_cached("res://scenes/world/home_tower.tscn"),
			"Title towers should not preload the campaign hangar")
	_check_quality(menu, scene, display)
	_check_hilltop(scene)
	_check(LevelRun.world_seed() == 736, "The menu must not reseed a staged run")
	for x in heights:
		_check(is_equal_approx(scene.get_node("Terrain").sample_height(x, -30), heights[x]),
				"Title terrain diverged from the game at %s m" % x)
	for group in [&"terrain_manager", &"wind_field", &"day_night_cycle", &"upgrade_tower",
			&"tower_structure", &"glider", &"eon_director"]:
		_check(get_nodes_in_group(group).is_empty(), "Title leaked into gameplay group " + str(group))
	var tree := scene.get_node("Rider/AnimationTree") as AnimationTree
	_check(tree.get("parameters/body/playback").get_current_node() == &"grounded", "Rider must idle")
	_check(tree.get("parameters/sail/playback").get_current_node() == &"sail_up", "Sail must stay open")
	var camera := scene.get_camera_3d()
	var skeleton := scene.get_node(scene.SKELETON) as Skeleton3D
	var neck := skeleton.find_bone("mixamorig_Neck")
	for resolution in [Vector2i(1920,1080), Vector2i(2520,1080), Vector2i(1440,1080)]:
		scene.size = resolution
		await process_frame
		var body := skeleton.to_global(skeleton.get_bone_global_pose(neck).origin)
		var screen := camera.unproject_position(body) / Vector2(resolution)
		_check(absf(screen.x - 2.0 / 3.0) < 0.01, "Rider moved off the right third")
		var tower := scene.get_node("Towers").get_child(0) as Node3D
		var tower_x := camera.unproject_position(tower.global_position).x
		var sun_dir: Vector3 = scene.get_node("Sun").global_basis.z
		var sun_x := camera.unproject_position(camera.global_position + sun_dir * 1000.0).x
		_check(tower_x < sun_x and sun_x - tower_x < resolution.y * 0.035, "Sun must peek past the tower")
		var flare: Vector4 = scene._lens.get_shader_parameter("key_light")
		_check(flare.z > 0.0 and absf(flare.x * resolution.x - sun_x) < 1.0,
				"Menu flare drifted off the sun at %s" % resolution)
	var rider := scene.get_node("Rider") as Node3D
	var board := rider.get_node("Model/GliderRoot/GliderBoard") as Node3D
	for path in [GliderFootIk.LEG_IK_LEFT, GliderFootIk.LEG_IK_RIGHT]:
		_check(not rider.get_node(path).active, "The title must not pull either leg into the riding stance")
	# In board space the deck is at y = 0.044. With the boots flat, the
	# ankle joints sit 0.065 above it and the toe joints just 0.006 above it.
	var foot_heights := {
		skeleton.find_bone("mixamorig_LeftFoot"): 0.109,
		skeleton.find_bone("mixamorig_RightFoot"): 0.109,
		skeleton.find_bone("mixamorig_LeftToeBase"): 0.050,
		skeleton.find_bone("mixamorig_RightToeBase"): 0.050,
	}
	var max_foot_error := 0.0
	var playback := tree.get("parameters/body/playback") as AnimationNodeStateMachinePlayback
	var animation_start := playback.get_current_play_position()
	var sail := tree.get("parameters/sail/playback") as AnimationNodeStateMachinePlayback
	var sail_start := sail.get_current_play_position()
	var clock := scene.get_node("DayNightCycle") as DayNightCycle
	var sky := (scene.get_node("WorldEnvironment") as WorldEnvironment).environment.sky
	var distant := scene.get_node("Terrain/DistantDunes") as MeshInstance3D
	var relay := (scene.get_node("Terrain") as TerrainManager).relay_horizon
	var mars := sky.sky_material as ShaderMaterial
	var time := clock.time_normalized
	_check(mars.shader == DayNightCycle.TERRAFORM_SHADER, "Live title should start with Failed Terraforming")
	var shaders := [DayNightCycle.MARS_SHADER, DayNightCycle.CLASSIC_SHADER, DayNightCycle.MARS_V2_SHADER,
			DayNightCycle.TERRAFORM_SHADER]
	for style in GameSettings.SkyStyle.values():
		GameSettings.preferences["sky_style"] = style
		call_group(&"preferences_listener", &"apply_preferences")
		_check(background.texture.resource_path == menu.SUNSET_STILLS[style],
				"The menu still must follow the selected sky")
		var active := sky.sky_material as ShaderMaterial
		_check(active.shader == shaders[style] and clock.time_normalized == time, "Sky switch should keep the sunset time")
		scene._advance(0.0)
		_check(distant.material_override.get_shader_parameter("horizon_color").is_equal_approx(
				active.get_shader_parameter("horizon_color")), "Title dunes must follow the selected sky")
		var scatter := DayNightCycle.dust_sun(clock._environment.environment)
		var has_moons: bool = style in [GameSettings.SkyStyle.MARS_V2, GameSettings.SkyStyle.FAILED_TERRAFORMING]
		_check((scatter.w > 0.0) == has_moons,
				"Mars V2 and Failed Terraforming scatter blue light through the sand")
		if has_moons:
			var flow: Vector3 = distant.material_override.get_shader_parameter(&"dust_flow")
			_check(flow.z > 0.0 and active.get_shader_parameter(&"dust_flow") == flow,
					"Both title moons should follow the menu's wind when switching skies")
		_check(clock._weather.visible == (style == GameSettings.SkyStyle.FAILED_TERRAFORMING),
				"Cloud shadows should only be active on Failed Terraforming")
		_check(distant.material_override.get_shader_parameter(&"dust_sun") == scatter,
				"Distant haze retained the wrong sunset")
		for key in [&"dust_sun", &"horizon_color", &"fog_density"]:
			_check(relay != null and relay.get_shader_parameter(key) == distant.material_override.get_shader_parameter(key),
					"Title relay and dune atmosphere disagree on %s" % key)
		var wind := scene.get_node("WindStreaks") as WindStreaks
		for layer in [wind._material, wind._dust_material, wind._far_material, wind._plume_material]:
			_check(layer.get_shader_parameter(&"dust_sun") == scatter, "Sand lighting diverged from the sunset")
	_check(sky.sky_material == mars, "Switching back should reuse the original material")
	var wind_start := clock._wind_seconds
	var motion: RiderWind = scene._motion
	var start_phase := motion._phase
	var camera_pose := camera.transform
	for i in 30:
		scene._process(1.0 / 60.0)
	_check(is_equal_approx(playback.get_current_play_position() - animation_start, 0.25),
			"The menu rider's idle must play at half speed")
	_check(is_equal_approx(sail.get_current_play_position() - sail_start, 0.5),
			"The deployed sail must keep playing in real time")
	_check(is_equal_approx(clock._wind_seconds - wind_start, 0.5), "Clouds must move in real time")
	var airflow: Vector3 = motion.jacket.get_shader_parameter("airflow")
	_check(airflow.dot(scene._wind.get_wind_at(rider.global_position)) > 0.0
			and motion.hair.get_shader_parameter("airflow") == airflow and motion._phase > start_phase,
			"Idle hair and jacket must use the title's own wind field")
	var min_yaw := rider.rotation.y
	var max_yaw := min_yaw
	var pivot := rider.get_node("Model/GliderRoot/SailPivot") as Node3D
	var panel := pivot.get_node("MastBase/SailDeployRig/Skeleton3D/Solar Panel") as MeshInstance3D
	var film := panel.get_active_material(0) as ShaderMaterial
	var billow: Vector3 = film.get_shader_parameter(&"sail_wind")
	_check(panel.mesh == scene._sail_motion.OPEN and billow.x * airflow.dot(panel.global_basis.z) > 0.0,
			"The menu sail must fill in the same wind as the rider's jacket")
	_check(absf(billow.x) > 0.02 and billow.y > 0.015,
			"The idle breeze should visibly fill and ripple the sail from the title camera")
	var previous := pivot.quaternion
	var largest_step := 0.0
	# Sample inside the first 1/30 s of each loop, where the mast used to snap.
	for i in 600:
		scene._process(1.0 / 60.0)
		largest_step = maxf(largest_step, previous.angle_to(pivot.quaternion))
		previous = pivot.quaternion
		min_yaw = minf(min_yaw, rider.rotation.y)
		max_yaw = maxf(max_yaw, rider.rotation.y)
		var to_board := board.global_transform.affine_inverse() * skeleton.global_transform
		for joint in foot_heights:
			var point := to_board * skeleton.get_bone_global_pose(joint).origin
			max_foot_error = maxf(max_foot_error, absf(point.y - foot_heights[joint]))
		var body := skeleton.to_global(skeleton.get_bone_global_pose(neck).origin)
		var screen := camera.unproject_position(body) / Vector2(scene.size)
		_check(absf(screen.x - 2.0 / 3.0) < 0.01, "Idle turn moved the rider off the right third")
	_check(max_foot_error < 0.004, "Boots lost contact with the deck during idle (error %s)" % max_foot_error)
	_check(largest_step < deg_to_rad(2.0), "Mast snapped when the rider's idle looped")
	_check(max_yaw - min_yaw > deg_to_rad(15.0), "The glider must visibly turn as it hovers")
	_check(camera.transform.is_equal_approx(camera_pose), "Idle motion must leave the camera fixed")
	menu._update_sunset(0.1, true)
	_check(not scene.is_processing() and menu._sunset_mix == 0.0, "Reduced motion needs a still")
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(root.get_node("MenuAudio"))
	for voice: AudioStreamPlayer in menu.get_node("MarsAmbience").get_children():
		_check(voice.playing and not voice.stream_paused, "Reduced motion must keep the desert audible")
		audio.track(voice)
	menu._starting_game = true
	menu._update_sunset(0.1, false)
	_check(not scene.is_processing(), "Loadout must suspend the background")
	var held := motion._phase
	var held_sail: Vector3 = film.get_shader_parameter(&"sail_wind")
	_check(held_sail.z > billow.z, "The deployed sail stopped rippling during the menu idle")
	await process_frame
	_check(held == motion._phase and held_sail == film.get_shader_parameter(&"sail_wind"),
			"Wind advanced while the title was suspended")
	menu._starting_game = false
	menu._update_sunset(0.1, false)
	_check(scene.is_processing(), "Back must resume the sunset")
	menu.free()
	display.free()
	GameSettings.preferences = saved
	_check(not is_instance_valid(scene), "The menu must own and release its viewport")
	_check(Engine.time_scale == original_speed and not paused, "Menu must not change the gameplay clock")
	_check(await audio.wait_for_release(self), "Menu audio survived teardown")
	if not _failed:
		print("Menu sunset verification passed")
	quit(int(_failed))
