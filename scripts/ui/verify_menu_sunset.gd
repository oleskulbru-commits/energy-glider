extends SceneTree

## godot --headless --path . --script res://scripts/ui/verify_menu_sunset.gd
const Menu := preload("res://scenes/ui/main_menu.tscn")
const Sunset := preload("res://scenes/ui/menu_sunset.tscn")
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
	_check(scene.size == Vector2i(3840, 2160) and scene.use_taa,
			"Default menu should start at native 4K with temporal AA")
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
		_check(menu.size == Vector2(canvas), "Changing quality must preserve menu layout")
	for size in [Vector2i(1280, 720), Vector2i(2560, 1440), Vector2i(3840, 2160)]:
		display.size = size
		_check(scene.size == size, "Native menu should follow window resize to %s" % size)


func _run() -> void:
	# Record real run heights on both sides of tower boundaries. The title
	# must match these samples even after a different run has been staged.
	LevelRun.ensure(1337)
	var dunes := DuneHeight.new(1337)
	var heights := {}
	for x in [-524.4, -896, -1000, -1460, -2000, -3500]:
		heights[x] = dunes.sample_height(x, -30)
	LevelRun.ensure(736)
	var original_speed := Engine.time_scale
	var saved := GameSettings.preferences.duplicate()
	GameSettings.preferences.erase("quality")
	var display := SubViewport.new()
	display.size = Vector2i(3840, 2160)
	display.size_2d_override = Vector2i(1920, 1080)
	display.size_2d_override_stretch = true
	display.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(display)
	var menu := Menu.instantiate()
	display.add_child(menu)
	var scene := Sunset.instantiate() as SubViewport
	# Headless builds skip the automatic visual load.
	menu._sunset_requested = true
	menu._attach_sunset(scene)
	for frame in 300:
		if scene.has_frame:
			break
		await create_timer(0.01).timeout
	_check(scene.has_frame, "The desert must finish generating")
	_check_quality(menu, scene, display)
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
	var wind_start := clock._wind_seconds
	var camera_pose := camera.transform
	for i in 30:
		scene._process(1.0 / 60.0)
	_check(is_equal_approx(playback.get_current_play_position() - animation_start, 0.25),
			"The menu rider's idle must play at half speed")
	_check(is_equal_approx(sail.get_current_play_position() - sail_start, 0.5),
			"The deployed sail must keep playing in real time")
	_check(is_equal_approx(clock._wind_seconds - wind_start, 0.5), "Clouds must move in real time")
	var min_yaw := rider.rotation.y
	var max_yaw := min_yaw
	var pivot := rider.get_node("Model/GliderRoot/SailPivot") as Node3D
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
	for voice: AudioStreamPlayer in menu.get_node("MarsAmbience").get_children():
		_check(voice.playing and not voice.stream_paused, "Reduced motion must keep the desert audible")
		audio.track(voice)
	menu._starting_game = true
	menu._update_sunset(0.1, false)
	_check(not scene.is_processing(), "Loadout must suspend the background")
	menu._starting_game = false
	menu._update_sunset(0.1, false)
	_check(scene.is_processing(), "Back must resume the sunset")
	menu.free()
	display.free()
	GameSettings.preferences = saved
	_check(not is_instance_valid(scene), "The menu must own and release its viewport")
	_check(Engine.time_scale == original_speed and not paused, "Menu must not change the gameplay clock")
	_check(await audio.wait_for_release(self), "Menu ambience survived teardown")
	if not _failed:
		print("Menu sunset verification passed")
	quit(int(_failed))
