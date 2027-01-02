extends SceneTree

class TestTerrain extends TerrainManager:
	var samples := 0

	func _ready() -> void:
		add_to_group("terrain_manager")
		set_process(false)
		_distant_dunes = DistantDunes.new(42, StandardMaterial3D.new())
		add_child(_distant_dunes)
		dune_crests[Vector2i(1, 0)] = PackedVector3Array([Vector3(320, 10, 56)])

	func sample_height(world_x: float, world_z: float) -> float:
		samples += 1
		return world_x * 0.125 + world_z * 0.5 + 30.0


var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _check_ground(effect: WindStreaks, terrain: TestTerrain, expected_samples: int) -> void:
	_check(terrain.samples == expected_samples, "Only newly exposed terrain should be sampled")
	terrain.samples = 0
	var position := Vector2(effect.global_position.x, effect.global_position.z)
	_check_window(effect._near, position)
	if effect.distant_sand:
		_check_window(effect._far, position)


func _check_window(grid: WindStreaks.HeightWindow, position: Vector2) -> void:
	var size := grid.grid_size
	var start := Vector2i((position / grid.cell_m).floor()) - Vector2i.ONE * (size / 2)
	for z in range(start.y, start.y + size):
		for x in range(start.x, start.x + size):
			var height := grid.heights.get_pixel(posmod(x, size), posmod(z, size)).r
			var expected := (x * 0.125 + z * 0.5) * grid.cell_m + 30.0
			if not is_equal_approx(height, expected):
				_check(false, "Wrong ground height at cell (%d, %d)" % [x, z])
				return


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var field := WindField.new()
	field.wind_direction = Vector2.RIGHT
	field.rotation_rate = 0.0
	field.wind_strength = 8.0
	root.add_child(field)
	var effect := WindStreaks.new()
	root.add_child(effect)
	var sand := effect.get_node("AirborneSand") as MultiMeshInstance3D
	var material := sand.material_override as ShaderMaterial
	var dust := sand.get_node("WindDust") as MultiMeshInstance3D
	var dust_material := dust.material_override as ShaderMaterial
	_check(not sand.visible, "Sand should wait for a rider")

	var rider := Node3D.new()
	root.add_child(rider)
	rider.add_to_group("glider")
	effect._process(0.0)
	_check(not sand.visible, "Sand should wait for the terrain")
	var terrain := TestTerrain.new()
	root.add_child(terrain)
	effect._process(0.5)
	var drift: Vector3 = material.get_shader_parameter("drift")
	_check(sand.visible and drift.is_equal_approx(Vector3(4, 0, 0)), "Sand should follow the wind")
	_check(dust.is_visible_in_tree(), "Dust should be visible in moving air")
	_check(dust_material.get_shader_parameter("ground") == material.get_shader_parameter("ground"),
			"Dust should use the same terrain as the low streams")
	_check(dust.multimesh.instance_count == WindStreaks.EDDIES * WindStreaks.PARTICLES_PER_EDDY,
			"All eddies should be allocated in one batch")
	# The headless renderer returns placeholder colors for MultiMesh data.
	if DisplayServer.get_name() != "headless":
		var first := dust.multimesh.get_instance_custom_data(0)
		var second := dust.multimesh.get_instance_custom_data(1)
		_check(first.r == second.r and first.g == second.g and first.b == second.b and first.a != second.a,
				"Grains in a gust need the same origin and different local motion")
	var far_sand := sand.get_node("DistantSand") as MultiMeshInstance3D
	var far_size := WindStreaks.FAR_GRID_SIZE
	var far_material := far_sand.material_override as ShaderMaterial
	_check(far_sand.visible and far_sand.multimesh.instance_count == WindStreaks.FAR_STREAMS,
			"Distant streams should use a sparse batch")
	var plumes := far_sand.get_node("CrestPlumes") as MultiMeshInstance3D
	var batch := plumes.multimesh
	for layer: ShaderMaterial in [material, dust_material, far_material, plumes.material_override]:
		_check(layer.get_shader_parameter(&"sand_noise") == WindStreaks.SAND_NOISE
				and layer.get_shader_parameter(&"full_resolution_noise") == true,
				"Near streams, wisps and distant wind should share the full noise pattern")
		_check(not layer.get_shader_parameter(&"close_up_texels_per_m"),
				"Gameplay wind must keep the standard sand grid")
	_check((batch.mesh as PlaneMesh).subdivide_depth > 0, "Crest plumes must bend across their height")
	var haze := terrain._distant_dunes.material_override as ShaderMaterial
	_check(batch.visible_instance_count == 1 and plumes.top_level
			and plumes.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"Crests should use one world-space, shadow-free batch")
	_check(haze.get_shader_parameter("dust_flow").is_equal_approx(Vector3(4, 0, 0.70)),
			"Haze must start with the same displacement and opacity as the sand")
	var mesh := sand.multimesh
	var size := WindStreaks.GRID_SIZE
	_check_ground(effect, terrain, size * size + far_size * far_size)
	effect.sand_opacity = 0.55
	rider.position = Vector3(0.25, 26, 0.5)
	effect._process(0.0)
	for layer in [material, dust_material, far_material]:
		_check(is_equal_approx(layer.get_shader_parameter("sand_opacity"), 0.55)
				and is_equal_approx(layer.get_shader_parameter("strength"), 1.0),
				"Opacity should affect all wind layers without reducing lift")
	_check_ground(effect, terrain, 0)
	effect.crest_plume_opacity = 0.0
	effect.distant_haze_opacity = 0.5
	effect._process(0.0)
	_check(not plumes.visible and far_sand.visible and dust.visible
			and haze.get_shader_parameter("dust_flow").is_equal_approx(Vector3(4, 0, 0.275)),
			"New layers should be independently adjustable without affecting existing sand")
	effect.crest_plume_opacity = 1.0
	effect.distant_haze_opacity = 1.0
	rider.position.x += WindStreaks.CELL_M
	effect._process(0.0)
	_check_ground(effect, terrain, size)
	rider.position += Vector3(-2, 0, -1) * WindStreaks.CELL_M
	effect._process(0.0)
	_check_ground(effect, terrain, 3 * size - 2 + 2 * far_size - 1)
	rider.position -= Vector3(-2, 0, -1) * WindStreaks.CELL_M
	effect._process(0.0)
	_check_ground(effect, terrain, 3 * size - 2 + 2 * far_size - 1)
	effect.distant_sand = false
	rider.position.x += WindStreaks.FAR_CELL_M
	effect._process(0.0)
	_check(not far_sand.visible and dust.is_visible_in_tree(), "Near dust stays visible with distant sand off")
	_check(not plumes.is_visible_in_tree() and haze.get_shader_parameter("dust_flow").z == 0.0,
			"Distant sand toggle should disable plumes and haze")
	_check_ground(effect, terrain, 3 * size)
	effect.distant_sand = true
	rider.position = Vector3(-320, 6, 200)
	effect._process(0.0)
	_check_ground(effect, terrain, size * size + far_size * far_size)
	_check(effect.global_position == rider.position and sand.multimesh == mesh, "Reuse sand after teleport")
	_check(material.get_shader_parameter("drift") == drift, "Rider movement must not move the wind")
	_check(batch.visible_instance_count == 0, "Leave out crests beyond the new streaming window")
	terrain.dune_crests[Vector2i(-1, 0)] = PackedVector3Array([Vector3(-96, 15, 160)])
	terrain.crest_revision += 1

	field.set_wind_direction(Vector2.DOWN)
	effect._process(0.25)
	_check(plumes.multimesh == batch and batch.visible_instance_count == 1,
			"Stream new crests into the existing batch")
	_check_ground(effect, terrain, 0)
	var plume_wind: Vector4 = plumes.material_override.get_shader_parameter("wind")
	var flow: Vector3 = haze.get_shader_parameter("dust_flow")
	_check(plume_wind.is_equal_approx(Vector4(0, 1, 6, 0.55)) and flow.is_equal_approx(Vector3(4, 2, 0.55)),
			"Plumes and haze should follow the same turn without resetting their motion")
	drift = material.get_shader_parameter("drift")
	_check(drift.is_equal_approx(Vector3(4, 0, 2)), "Wind turns must preserve the previous displacement")
	_check(dust_material.get_shader_parameter("drift") == drift
			and dust_material.get_shader_parameter("wind_dir") == Vector2.DOWN
			and is_equal_approx(dust_material.get_shader_parameter("travel"), 6.0),
			"Swirls should turn and advance with the wind")
	paused = true
	await process_frame
	await process_frame
	_check(material.get_shader_parameter("drift") == drift, "Sand should freeze with the game")
	_check(plumes.material_override.get_shader_parameter("wind") == plume_wind
			and haze.get_shader_parameter("dust_flow") == flow, "Distant wind should pause with the game")
	_check(is_equal_approx(dust_material.get_shader_parameter("travel"), 6.0),
			"Turbulence should freeze with the game")
	paused = false
	field.wind_strength = 0.0
	effect._process(0.25)
	_check(not sand.visible and not dust.is_visible_in_tree(), "No blowing sand in still air")
	_check(not plumes.is_visible_in_tree() and haze.get_shader_parameter("dust_flow") == Vector3.ZERO,
			"Still air should clear the ridge plumes and the horizon")
	field.wind_strength = 8.0
	effect._process(0.0)
	_check(sand.visible and material.get_shader_parameter("drift") == drift, "Resume from the same field")
	rider.free()
	effect._process(0.1)
	_check(not sand.visible, "No sand around a freed rider")
	_check(haze.get_shader_parameter("dust_flow") == Vector3.ZERO, "No lingering haze after losing the rider")
	effect.free()
	terrain.free()
	field.free()
	if not _failed:
		print("Airborne sand verification passed.")
	quit(1 if _failed else 0)
