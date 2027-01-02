extends RefCounted

## Small three-tower courses for the terrain regression scripts. Build only
## the systems each check needs, without another set of playable F6 scenes.
const Course := preload("res://scripts/test/badlands_test.gd")
const Glider := preload("res://scenes/player/glider.tscn")
const Tower := preload("res://scenes/world/upgrade_tower.tscn")


static func _add(parent: Node, child_name: String, child: Node) -> Node:
	child.name = child_name
	parent.add_child(child)
	return child


static func _build(course: Course, terrain: Course.CourseTerrain, board: Script) -> SubViewportContainer:
	var screen := preload("res://scripts/rendering/pixel_viewport.gd").new()
	screen.pixel_scale = 0
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/pixel_present.gdshader")
	material.set_shader_parameter(&"present_dither_strength", 0.12)
	screen.material = material
	var view := _add(screen, "SubViewport", SubViewport.new()) as SubViewport
	view.size = Vector2i(1920, 1080)
	view.msaa_3d = Viewport.MSAA_8X
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	view.use_taa = true
	view.use_occlusion_culling = true
	view.scaling_3d_mode = Viewport.SCALING_3D_MODE_NEAREST
	_add(view, "Course", course)
	course.process_mode = Node.PROCESS_MODE_PAUSABLE
	var world := _add(course, "WorldEnvironment", WorldEnvironment.new()) as WorldEnvironment
	world.environment = preload("res://assets/environment/game_world_env.tres")
	var sun := _add(course, "Sun", DirectionalLight3D.new()) as DirectionalLight3D
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.85
	sun.directional_shadow_max_distance = 360.0
	var day := _add(course, "DayNightCycle", DayNightCycle.new()) as DayNightCycle
	day.sun_path = ^"../Sun"
	day.world_environment_path = ^"../WorldEnvironment"
	day.start_offset_sec = 68.0
	_add(course, "TerrainManager", terrain)
	terrain.world_seed = 7241
	terrain.sand_material = preload("res://assets/materials/sand.tres")
	terrain.track_node_path = ^"../PlayerRig/Glider"
	var sites := [Vector3(-250, 0, -48), Vector3(-1250, 0, 46), Vector3(-2250, 0, -46)]
	for i in sites.size():
		var tower := Tower.instantiate() as UpgradeTower
		tower.tower_index = i + 1
		tower.position = sites[i]
		_add(course, ["DuneTower", "BasinTower", "ReturnTower"][i], tower)
	var rig := _add(course, "PlayerRig", PlayerRig.new()) as PlayerRig
	rig.position = Vector3(40, 20, 0)
	rig.terrain_manager_path = ^"../TerrainManager"
	var glider := Glider.instantiate() as GliderPlayer
	glider.set_script(board)
	glider.collision_mask = 17
	glider.terrain_manager_path = ^"../../TerrainManager"
	_add(rig, "Glider", glider)
	_add(rig, "GliderInput", GliderInput.new())
	var hud := _add(course, "HUD", CanvasLayer.new())
	var info := _add(hud, "Info", PanelContainer.new())
	var rows := _add(info, "Rows", VBoxContainer.new())
	_add(rows, "Title", Label.new())
	_add(rows, "Hint", Label.new())
	_add(_add(hud, "Loading", ColorRect.new()), "Label", Label.new())
	_add(course, "MarsAmbience", preload("res://scripts/audio/mars_ambience.gd").new())
	return screen


static func badlands(generated := false) -> SubViewportContainer:
	var course := preload("res://scripts/test/procedural_badlands_test.gd").new() if generated else Course.new()
	var terrain := preload("res://scripts/test/procedural_badlands_terrain.gd").new() if generated else Course.CourseTerrain.new()
	terrain.extra_plateaus = not generated
	terrain.width_scale = 0.75
	course.rebuild = badlands.bind(generated)
	var screen := _build(course, terrain, Course.CliffGlider)
	if generated:
		course.get_node("PlayerRig/Glider").flat_center_width = 0.0
	return screen


static func canyons() -> SubViewportContainer:
	const Canyon := preload("res://scripts/test/canyons_test.gd")
	var course := Canyon.new()
	course.rebuild = canyons
	var screen := _build(course, Canyon.CanyonTerrain.new(), Course.CliffGlider)
	var day := course.get_node("DayNightCycle") as DayNightCycle
	day.start_offset_sec = 100.0
	day.sun_max_elevation_deg = 67.5
	var rig := course.get_node("PlayerRig")
	rig.get_node("Glider").flat_center_width = 0.0
	var health := _add(rig, "PlayerHealth", PlayerHealth.new()) as PlayerHealth
	health.glider_path = ^"../Glider"
	_add(rig, "PlayerDamageFeedback", PlayerDamageFeedback.new())
	_add(rig, "EnemyAudio", EnemyAudio.new())
	var rifle := _add(rig, "AutoRifle", AutoRifle.new())
	var audio := preload("res://scripts/audio/rifle_audio.gd").new()
	audio.stream = AudioStreamPolyphonic.new()
	audio.volume_db = -10.0
	audio.bus = &"Weapons"
	_add(rifle, "RifleAudio", audio)
	_add(course, "RunUpgradeState", RunUpgradeState.new())
	_add(course, "Encounters", Canyon.Encounters.new())
	_add(course, "SunShafts", preload("res://scripts/test/canyons_sun_shafts.gd").new())
	return screen


static func salt_flats() -> SubViewportContainer:
	const Salt := preload("res://scripts/test/salt_flats_test.gd")
	var course := Salt.new()
	var screen := _build(course, Salt.Basin.new(), preload("res://scripts/test/salt_flats_glider.gd"))
	var day := course.get_node("DayNightCycle") as DayNightCycle
	day.heat_wind_path = ^"../WindField"
	day.sun_max_elevation_deg = 51.0
	var wind := _add(course, "WindField", WindField.new()) as WindField
	wind.wind_direction = Vector2(0.88, 0.47)
	wind.wind_strength = 7.4
	wind.rotation_rate = 0.006
	var dust := _add(course, "WindStreaks", WindStreaks.new()) as WindStreaks
	dust.track_node_path = ^"../PlayerRig/Glider"
	dust.crest_plume_opacity = 0.0
	dust.distant_haze_opacity = 0.4
	dust.sand_opacity = 0.54
	_add(course, "SaltWhirl", preload("res://scripts/test/salt_whirl.gd").new())
	_add(course, "SaltFronts", preload("res://scripts/test/salt_fronts.gd").new())
	_add(course, "SaltSkimmer", preload("res://scripts/test/salt_skimmer.gd").new())
	return screen


static func fractured(generated := false) -> SubViewportContainer:
	const Original := preload("res://scripts/test/fractured_wasteland_test.gd")
	const Generated := preload("res://scripts/test/procedural_fractured_test.gd")
	var course := Generated.new() if generated else Original.new()
	var terrain := Generated.Generated.new() if generated else Original.Wasteland.new()
	terrain.width_scale = 0.75
	terrain.extra_plateaus = true
	course.rebuild = fractured.bind(generated)
	var screen := _build(course, terrain, Original.WastelandGlider)
	var hud := course.get_node("HUD") as CanvasLayer
	var fall := _add(hud, "Fall", ColorRect.new()) as ColorRect
	fall.hide()
	var message := _add(fall, "Message", VBoxContainer.new())
	_add(message, "Title", Label.new())
	_add(message, "Retry", Label.new())
	if generated:
		hud.layer = 12
		var status := _add(hud, "CombatStatus", PanelContainer.new()) as PanelContainer
		status.hide()
		var rows := _add(status, "Rows", VBoxContainer.new())
		for label in ["Title", "Loadout", "Hint"]:
			_add(rows, label, Label.new())
		var combat := Generated.Combat.new()
		combat.player_rig_path = ^"../PlayerRig"
		combat.terrain_manager_path = ^"../TerrainManager"
		_add(course, "Combat", combat)
		_add(combat, "RunUpgradeState", RunUpgradeState.new())
		_add(combat, "DebrisBudget", DebrisBudget.new())
	return screen
