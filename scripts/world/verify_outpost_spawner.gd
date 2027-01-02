extends SceneTree

const OutpostSpawnerScript = preload("res://scripts/world/outpost_spawner.gd")
const TerrainManagerScript = preload("res://scripts/terrain/terrain_manager.gd")
const LevelLayoutScript = preload("res://scripts/game/level_layout.gd")
const SandMaterial = preload("res://assets/materials/sand.tres")
const GliderScene = preload("res://scenes/player/glider.tscn")
const Density := preload("res://scripts/materials/texel_density.gd")
const Visual := preload("res://scripts/world/outpost_visual.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var root_node := Node.new()
	root_node.name = "VerifyOutpostRoot"
	root.add_child(root_node)

	var terrain: TerrainManager = TerrainManagerScript.new()
	terrain.sand_material = SandMaterial
	terrain.name = "TerrainManager"
	terrain.stream_chunks = false
	root_node.add_child(terrain)
	await process_frame

	var tower := OutpostSpawnerScript.UPGRADE_TOWER_SCENE.instantiate() as UpgradeTower
	tower.name = "OffsetTower"
	root_node.add_child(tower)
	tower.terrain_manager_path = tower.get_path_to(terrain)
	tower.global_position = Vector3(250.0, 0.0, -180.0)
	tower.snap_to_terrain()
	_verify_ground_contact(tower, terrain)
	_fail_unless(
		absf(tower.global_position.x - 250.0) < 0.01
		and absf(tower.global_position.z + 180.0) < 0.01,
		"Tower snap should keep XZ (got %s)" % tower.global_position
	)
	var expected_y := terrain.sample_height(250.0, -180.0) + 0.05
	_fail_unless(
		absf(tower.global_position.y - expected_y) < 0.05,
		"Tower should snap Y to terrain height"
	)

	# The home ridge is much higher than the sand drawn beyond the streamed chunks.
	tower.global_position = Vector3.ZERO
	tower.snap_to_terrain()
	await process_frame
	var footings := tower.get_node("OutpostVisual/Foundations") as MeshInstance3D
	_fail_unless(
		footings.visibility_parent.is_empty() and footings.visibility_range_end == 0.0,
		"The distant tower must keep its foundations"
	)
	var buried_legs := {}
	var buried_core := false
	var vertices: PackedVector3Array = footings.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for point in vertices:
		if footings.to_global(point).y >= -6.0:
			continue
		var radius := Vector2(point.x, point.z).length()
		if radius < 7.0:
			buried_core = true
		elif radius > 15.0:
			buried_legs[Vector2(signf(point.x), signf(point.z))] = true
	_fail_unless(
		buried_core and buried_legs.size() == 4,
		"All four legs and the center shaft should extend below the distant sand"
	)
	var fittings := tower.get_node("OutpostVisual/ServiceWorks") as MeshInstance3D
	_fail_unless(fittings.mesh.get_surface_count() == 1, "Batch the tower fittings into one surface")
	var radar := tower.get_node("OutpostVisual/Radar") as Node3D
	var receiver := radar.get_node("Receiver") as MeshInstance3D
	var silhouette := radar.get_node("Silhouette") as MeshInstance3D
	var collider := tower.get_node("OutpostVisual/TowerCollision/Radar") as CollisionShape3D
	_fail_unless(not radar.visible and collider.shape == null, "Regular relay should have no dish")
	_fail_unless(
		receiver.get_node(receiver.visibility_parent) == silhouette and silhouette.visibility_range_end == 0.0
		and receiver.material_override == fittings.material_override
		and silhouette.material_override == receiver.material_override,
		"Radar needs the shared finish and an uninterrupted transition to its distant silhouette"
	)
	tower.tower_index = BonusTowerPlanner.index_for_level(4)
	_fail_unless(fittings.get_instance_shader_parameter(&"relay_number") == -1, "Bonus ID should show B+")
	_fail_unless(radar.visible and collider.shape != null, "Bonus ID should enable the receiver")
	tower.tower_index = 0
	_fail_unless(not radar.visible and collider.shape == null, "Clearing the ID should remove the receiver")
	tower.is_bonus = true
	_verify_ground_contact(tower, terrain)
	_fail_unless(fittings.get_instance_shader_parameter(&"relay_number") == -1, "Bonus flag should show B+")
	_fail_unless(radar.visible and collider.shape != null, "Bonus flag should enable the receiver")
	tower.is_bonus = false
	_fail_unless(fittings.get_instance_shader_parameter(&"relay_number") == 0, "Home should show 00")
	_fail_unless(not radar.visible and collider.shape == null, "Home must not retain a bonus dish")
	await _verify_tower_collision(tower)

	# Drop live terrain before the 41-tower layout check. Chunk workers race the
	# static dune cache and can abort the headless process.
	tower.queue_free()
	terrain.queue_free()
	await process_frame
	await process_frame

	var LevelRunScript = preload("res://scripts/game/level_run.gd")
	var LevelRunGeneratorScript = preload("res://scripts/game/level_run_generator.gd")
	LevelRunScript.ensure(42)

	var expected_offsets: Array[float] = LevelLayoutScript.tower_x_offsets_from_origin()
	_fail_unless(expected_offsets.size() == 40, "Expected 40 west tower offsets")
	var journey := LevelRunGeneratorScript.total_journey_m()
	_fail_unless(
		is_equal_approx(expected_offsets[0], -1000.0)
		and is_equal_approx(expected_offsets[1], -2000.0)
		and is_equal_approx(expected_offsets[4], -7000.0)
		and is_equal_approx(expected_offsets[39], -journey),
		"Unexpected level tower offsets: %s" % str(expected_offsets)
	)
	_fail_unless(LevelLayoutScript.level_at_world_x(40.0) == 1, "Spawn X should be level 1")
	_fail_unless(LevelLayoutScript.level_at_world_x(-1000.0) == 2, "At first west tower should be level 2")
	_fail_unless(LevelLayoutScript.level_at_world_x(-journey) == 40, "At last tower should be level 40")

	var spawner: Node = OutpostSpawnerScript.new()
	spawner.name = "OutpostSpawner"
	spawner.set("include_home", true)
	spawner.set("include_bonus", false)
	root_node.add_child(spawner)
	await process_frame
	await process_frame
	await process_frame

	var spawned := 0
	var home_found := false
	var west_ok := 0
	var bonus_ok := 0
	var matched_offsets: Dictionary = {}
	var hub_r := AntennaState.HUB_RADIUS_M
	for node in get_nodes_in_group("upgrade_tower"):
		var west_tower := node as UpgradeTower
		if west_tower == null or not is_instance_valid(west_tower):
			continue
		if west_tower.is_bonus:
			bonus_ok += 1
			continue
		spawned += 1
		var dx := west_tower.global_position.x
		var dz := west_tower.global_position.z
		if absf(dx) < 1.0 and absf(dz) < 1.0:
			home_found = true
			continue
		_fail_unless(
			absf(dz) <= hub_r + 0.01,
			"West tower Z snap (%.2f) exceeds hub radius %.2f" % [dz, hub_r]
		)
		for offset_x in expected_offsets:
			# X must stay on the planned west distance (ridge snap is Z-only).
			if absf(dx - offset_x) < 0.5 and not matched_offsets.has(offset_x):
				matched_offsets[offset_x] = true
				west_ok += 1
				break

	_fail_unless(home_found, "Expected home tower at run origin")
	_fail_unless(spawned == 41, "Expected home+40 west towers, got %d spawned" % spawned)
	_fail_unless(west_ok == 40, "Expected 40 west towers on planned X, got %d" % west_ok)
	_fail_unless(bonus_ok == 0, "Westbound layout check should skip bonus towers")

	var seen_indexes: Dictionary = {}
	for node in get_nodes_in_group("upgrade_tower"):
		var west := node as UpgradeTower
		if west == null or not is_instance_valid(west) or west.is_bonus:
			continue
		var works := west.get_node("OutpostVisual/ServiceWorks") as MeshInstance3D
		_fail_unless(
			works.get_instance_shader_parameter(&"relay_number") == west.tower_index,
			"Painted number should match tower %d after spawning" % west.tower_index
		)
		if west.is_home:
			_fail_unless(west.tower_index == 0, "Home tower index should be 0")
			_fail_unless(not west.is_upgrade_stop(), "Home should not be an upgrade stop")
			continue
		_fail_unless(west.is_upgrade_stop(), "West tower %d should be an upgrade stop" % west.tower_index)
		_fail_unless(west.tower_index >= 1 and west.tower_index <= 40, "West tower index out of range: %d" % west.tower_index)
		_fail_unless(not seen_indexes.has(west.tower_index), "Duplicate west tower index %d" % west.tower_index)
		seen_indexes[west.tower_index] = true
	_fail_unless(seen_indexes.size() == 40, "Expected 40 unique west tower indexes")

	# Planned westbound line (Z=0) must still be inside hub for deposit / night safety.
	for offset_x in expected_offsets:
		var line_pos := Vector3(offset_x, 0.0, 0.0)
		var nearest_hub := INF
		for node in get_nodes_in_group("upgrade_tower"):
			var hub_tower := node as UpgradeTower
			if hub_tower == null or not is_instance_valid(hub_tower) or hub_tower.is_bonus:
				continue
			var xz := Vector2(
				line_pos.x - hub_tower.global_position.x,
				line_pos.z - hub_tower.global_position.z
			)
			nearest_hub = minf(nearest_hub, xz.length())
		_fail_unless(
			nearest_hub <= hub_r,
			"Westbound line at X offset %.0f is %.2fm from nearest hub (>%s)" % [
				offset_x, nearest_hub, hub_r
			]
		)

	print("Outpost spawner verification passed.")
	quit(0)


func _verify_ground_contact(tower: UpgradeTower, terrain: TerrainManager) -> void:
	var visual := tower.get_node("OutpostVisual") as Visual
	var centers := [Vector3.ZERO]
	for i in 4:
		centers.append(Vector3.BACK.rotated(Vector3.UP, Visual.LEG_ROTATION + i * PI / 2.0) * Visual.LEG_RADIUS)
	for patch in visual.get_children():
		if not patch is Decal:
			continue
		_fail_unless(patch.cull_mask == TerrainManager.GROUND_LIGHT_MASK and patch.distance_fade_enabled,
				"Tower contacts must fade and only affect the ground")
		_fail_unless(patch.texture_albedo.get_size().is_equal_approx(Vector2(patch.size.x, patch.size.z) * Density.WORLD),
				"Tower contacts must match the sand texel grid")
		for center: Vector3 in centers:
			if center.is_equal_approx(patch.position):
				centers.erase(center)
				break
	_fail_unless(centers.is_empty(), "Missing contact under the tower or a footplate")
	var bank := visual.get_node("SandDrifts") as MeshInstance3D
	_fail_unless(bank.mesh.get_surface_count() == 1 and bank.visibility_range_end <= 100.0
			and bank.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"Use a single close-range sand surface with no extra shadow pass")
	var stations: PackedVector2Array = bank.mesh.get_meta(&"stations")
	_fail_unless(stations.size() == Visual.STATION_GROUPS.size() * 4, "Invalid foundation sample count")
	for i in stations.size():
		var p := stations[i]
		var heights: Vector4 = bank.get_instance_shader_parameter(Visual.STATION_GROUPS[i >> 2])
		var ground := terrain.sample_height(bank.global_position.x + p.x, bank.global_position.z + p.y)
		_fail_unless(absf(bank.global_position.y + heights[i % 4] - ground) < 0.001,
				"Sand drift detached from the terrain after snapping")


func _verify_tower_collision(tower: UpgradeTower) -> void:
	# Without input the real glider can coast at a controlled speed and height.
	var glider := GliderScene.instantiate() as GliderPlayer
	glider.get_node("HoverboardAudio").free()
	root.add_child(glider)
	tower.tower_index = 1
	var approach := Vector3(26.0, GliderPhysics.BASE_HEIGHT, 0.0)
	var speed := GliderPhysics.BOOST_ABSOLUTE_MAX
	var nearest := await _coast_at_tower(glider, tower, approach, GliderPhysics.FLAT_MAX_SPEED)
	_fail_unless(nearest > 6.7 and nearest < 8.5, "Glider should stop or slide at the tower core")
	_fail_unless(
		TowerVisitController.find_visit_tower(self, glider.global_position) == tower,
		"Glider should be able to reach the upgrade menu"
	)

	tower.is_bonus = true
	BonusTowerShield.ensure_on(tower).set_shield_active(false)
	nearest = await _coast_at_tower(glider, tower, approach, speed)
	_fail_unless(nearest > 6.7 and nearest < 8.5, "Full boost should hit a cleared bonus tower")
	var leg := approach.rotated(Vector3.UP, deg_to_rad(-20.0))
	nearest = await _coast_at_tower(glider, tower, leg, speed)
	_fail_unless(nearest > 16.0 and nearest < 20.0, "Outer legs should block the glider")
	nearest = await _coast_at_tower(glider, tower, Vector3(26, 50, 0), speed)
	_fail_unless(nearest > 8.0 and nearest < 12.0, "Airborne gliders should hit the control room")
	nearest = await _coast_at_tower(glider, tower, Vector3(29, 78, 0), speed)
	_fail_unless(nearest > 20.0 and nearest < 23.0, "The cleared tower's radar rim should be solid")

	glider.teleport_to(tower.global_position + approach + Vector3.BACK * 10.0, PlayerRig.SPAWN_YAW_WEST)
	glider.linear_velocity = Vector3.LEFT * speed
	for i in ceili(60.0 / speed * Engine.physics_ticks_per_second):
		await physics_frame
	_fail_unless(glider.global_position.x < tower.global_position.x - 20.0, "Gap between legs should stay open")

	# Simulate a snap to a high ridge with more than 20 m of exposed piers.
	tower.global_position = Vector3(250, 42, -180)
	nearest = await _coast_at_tower(glider, tower, Vector3(26, -37, 0), speed)
	_fail_unless(nearest > 6.6 and nearest < 8.5, "Exposed foundations should follow the terrain snap")
	leg.y = -37.0
	nearest = await _coast_at_tower(glider, tower, leg, speed)
	_fail_unless(nearest > 17.0 and nearest < 20.0, "Exposed outer piers should block the glider")
	glider.queue_free()


func _coast_at_tower(glider: GliderPlayer, tower: UpgradeTower, offset: Vector3, speed: float) -> float:
	var direction := -MathUtil.horizontal(offset).normalized()
	glider.teleport_to(tower.global_position + offset, atan2(direction.x, direction.z))
	glider.linear_velocity = direction * speed
	var nearest := INF
	# Travel far enough to enter the target, allowing for a glancing deflection.
	for i in ceili(24.0 / speed * Engine.physics_ticks_per_second):
		await physics_frame
		nearest = minf(nearest, MathUtil.horizontal_distance(glider.global_position, tower.global_position))
	return nearest


func _fail_unless(condition: bool, message: String) -> void:
	if condition:
		return
	push_error(message)
	quit(1)
