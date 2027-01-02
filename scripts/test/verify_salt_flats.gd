extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_salt_flats.gd
const Fixture := preload("res://scripts/test/terrain_fixture.gd")
const Crossing := preload("res://scripts/test/salt_flats_test.gd")
const Basin := preload("res://scripts/test/salt_flats_terrain.gd")
const Whirl := preload("res://scripts/test/salt_whirl.gd")
const Fronts := preload("res://scripts/test/salt_fronts.gd")
const Skimmer := preload("res://scripts/test/salt_skimmer.gd")
var course: Crossing
var reflection: Crossing.BrineSky
var failed := false


class Ridge extends TerrainManager:
	# Flat brine followed by a ridge 1.5 km west of the mirrored eye.
	func sample_height(x: float, _z: float) -> float:
		return 5.0 - x * 0.1 if x < -1450.0 and x > -1550.0 else 8.0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _ready_to_ride() -> bool:
	for frame in 2400:
		await process_frame
		if not course.loading.visible and course.terrain.course_ready():
			await physics_frame
			return true
	_check(false, "Salt flats loading timed out")
	return false


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	root.push_input(event)


func _run() -> void:
	var scene := Fixture.salt_flats()
	root.add_child(scene)
	current_scene = scene
	course = scene.get_node("SubViewport/Course")
	if await _ready_to_ride():
		_check_basin()
		_check_light_samples()
		_check_landmarks()
		_check_reflection()
		_check_enemy_reflections()
		var reduced: Variant = GameSettings.preferences.get("reduced")
		_check_weather()
		# Hard turns only emit chips with full effects enabled.
		GameSettings.preferences["reduced"] = false
		await _check_controls()
		await _check_skim()
		await _check_ramps()
		if reduced == null:
			GameSettings.preferences.erase("reduced")
		else:
			GameSettings.preferences["reduced"] = reduced
		await _cross()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Salt flats audio survived teardown")
	if not failed:
		print("Salt Flats verification passed.")
	quit(1 if failed else 0)


func _check_basin() -> void:
	var terrain := course.terrain as Basin
	var field := terrain._height_sampler as Basin.Field
	var sand := terrain.sand_material as StandardMaterial3D
	var density := sand.albedo_texture.get_width() * sand.uv1_scale.x
	for channel: String in Basin.TILES:
		var tile := terrain._surface.get_shader_parameter(channel) as Texture2D
		_check(tile != null and tile.get_size() == Vector2(256, 256)
			and is_equal_approx(tile.get_width() / density, 10.0), "Incorrect scan scale for " + channel)
	var horizon := terrain._distant_dunes.material_override as ShaderMaterial
	var cutout: Vector4 = horizon.get_shader_parameter("resident_basin")
	_check(cutout.z > Basin.Field.RADII.x and cutout.w > Basin.Field.RADII.y, "Dunes can cover the lake bed")
	_check(terrain.region_at(course.glider.global_position) > 0.93, "Preview should start on salt")
	_check(field.deposits(Crossing.PAN.x, Crossing.PAN.z).g > 0.85, "Missing central crust")
	_check(field.deposits(Crossing.CHANNEL.x, Crossing.CHANNEL.z).b > 0.55, "Channel missed the silt")
	_check(terrain.surface_at(Crossing.PAN).x > 0.7 and terrain.surface_at(Crossing.BRINE_RUN).x < 0.3,
		"Missing wet or dry approach")
	_check(terrain.surface_at(Crossing.SHORE).x == 0.0, "Brine on the dune ridge")
	# The mesh and glider must agree at grid vertices, even across chunk borders.
	for west in range(768, 1793, 256):
		for side in 2:
			var key := Vector2i(-west / 256 - side, 0)
			var n := ChunkBuilder.verts_per_side_for_chunk(key.x)
			var mesh := terrain._active_chunks[key].get_child(0) as MeshInstance3D
			var uv2: PackedVector2Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
			_check(uv2.size() == n * n and uv2[side * (n - 1)].distance_to(terrain.surface_at(Vector3(-west, 0, 0))) < 0.002,
				"Brine discontinuity on %s" % key)
	for tower in course.towers:
		var p := tower.global_position
		var lake := 1.0 if tower.tower_index == 2 else 0.0
		var offset := Vector2(p.x - cutout.x, p.z - cutout.y) / Vector2(cutout.z, cutout.w)
		_check(offset.length() < 0.84 and terrain._resident.has_point(terrain._world_to_chunk(p)),
			"Backdrop may obscure the base of " + tower.name)
		_check(is_equal_approx(terrain.region_at(p), lake), "Wrong biome under " + tower.name)
		_check(absf(p.y - terrain.sample_height(p.x, p.z) - UpgradeTower.GROUND_OFFSET) < 0.01,
			"Floating tower " + tower.name)
	# Compare the physical surface to the hover samples on both sides of chunk seams.
	var space := course.glider.get_world_3d().direct_space_state
	for west in range(768, 1793, 256):
		for offset in [-1.25, 1.25]:
			var origin := Vector3(-west + offset, 72.0, 87.25)
			var ray := PhysicsRayQueryParameters3D.create(origin, origin - Vector3.UP * 100.0, 1)
			var hit := space.intersect_ray(ray)
			_check(not hit.is_empty() and absf(hit.position.y - terrain.sample_height(origin.x, origin.z)) < 0.01,
				"Collision disagrees with the board at %s" % origin)


func _check_light_samples() -> void:
	var floor_point := Vector3.UP * Basin.Field.FLOOR_M
	var salt := Color(1.0, 1.0, 0.0)
	var mud := Color(1.0, 0.42, 0.56)
	var shallow := floor_point - Vector3.UP * 0.18
	var deep := floor_point - Vector3.UP * 0.42
	_check(is_zero_approx(Basin.SaltLight.bed(floor_point, Color.BLACK, 0.0))
			and is_equal_approx(Basin.SaltLight.bed(floor_point, mud, 0.0), 1.0)
			and is_equal_approx(Basin.SaltLight.bed(floor_point, salt, 0.0), 2.0)
			and is_equal_approx(Basin.SaltLight.bed(shallow, salt, 1.0), 3.0)
			and is_equal_approx(Basin.SaltLight.bed(deep, salt, 1.0), 4.0),
			"Sand, silt, salt and the two brine depths need distinct responses")
	var terrain := course.terrain as Basin
	var reflected := terrain.sample_rider_bounce(Crossing.PAN, 0.0)
	_check(reflected.z > reflected.x and reflected.x > 0.0, "No brine light on the single-pan course")
	_check(terrain.sample_rider_bounce(Vector3.ZERO, 0.0) == Vector4.ZERO, "Shore light outside the lake")
	# Cross the diagonal from red sand to brine. The midpoint should mix
	# reflected RGB, without passing through the white crust palette entry.
	var sand := Color(1.0, 0.0, 1.0)
	var grid := Basin.SaltLight.bake_grid(PackedVector3Array([floor_point, floor_point, deep, deep]),
			PackedColorArray([salt, sand, salt, salt]),
			PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.RIGHT, Vector2.RIGHT]),
			PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.DOWN]),
			PackedVector3Array([Vector3.ONE, Vector3.ONE]))
	var size := ChunkBuilder.CHUNK_SIZE
	var warm := Basin.SaltLight.sample_grid(grid, Vector2.RIGHT * size)
	var cool := Basin.SaltLight.sample_grid(grid, Vector2.DOWN * size)
	var shade := Basin.SaltLight.sample_grid(grid, Vector2.ONE * size)
	var shore := Basin.SaltLight.sample_grid(grid, Vector2.ONE * size * 0.5)
	_check(warm.x > warm.z and cool.z > cool.x and shore.is_equal_approx(warm.lerp(cool, 0.5)),
			"Wrong light across the sand and brine boundary")
	_check(shade.z > 0.0 and shade.z < cool.z * 0.25, "Formation cover missing from the light grid")
	var field := Basin.Field.new(0)
	var pose := Transform3D(Basis.IDENTITY, Crossing.CHANNEL)
	var radius := Vector3.ONE * 40.0
	var tones := Basin.SaltLight.sectors(field, pose, radius)
	pose.basis = Basis.from_scale(Vector3(-1, 1, 1))
	var mirrored := Basin.SaltLight.sectors(field, pose, radius)
	_check(not is_equal_approx(tones.y, tones.z) and mirrored.is_equal_approx(Vector3(tones.x, tones.z, tones.y)),
			"Rotated salt formations must sample the bed on the correct side")


func _check_landmarks() -> void:
	var terrain := course.terrain as Basin
	var water := Basin.Field.HIGH_WATER_M
	for material in [terrain._surface, terrain._rock_material, terrain._enamel]:
		_check(material != null and material.get_shader_parameter("high_water") == water,
			"High-water marks must agree")
	var stencils := terrain._enamel.get_shader_parameter("stencils") as Texture2D
	_check(is_equal_approx(terrain._rock_material.get_shader_parameter("texels_per_metre"), Basin.Density.WORLD),
		"Natural deposits should match the terrain")
	_check(stencils != null and stencils.get_size() == Vector2.ONE * 10.0 * Basin.Density.PROP
		and is_equal_approx(terrain._enamel.get_shader_parameter("texels_per_metre"), Basin.Density.PROP),
		"Waterworks markings and salt must use the same texel density")
	var kinds := {}
	var sites := 0
	var pieces := 0
	var max_cover := 0.0
	var field := terrain._height_sampler as Basin.Field
	for key: Vector2i in terrain._active_chunks:
		var chunk: Node3D = terrain._active_chunks[key]
		# The headless rendering server returns identity for every MultiMesh
		# transform. Recover the same deterministic placements on the CPU.
		var groups := Basin.Deposits.scatter(field, key, terrain.world_seed)
		if not groups.is_empty():
			var ground := chunk.get_child(0) as MeshInstance3D
			var drifts: PackedVector2Array = ground.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
			var last := roundi(sqrt(drifts.size())) - 1
			for i in drifts.size():
				if drifts[i].y > 0.0:
					_check(i > last and i < last * (last + 1) and i % (last + 1) not in [0, last],
							"Formation cover leaked across a streaming seam")
					max_cover = maxf(max_cover, drifts[i].y)
		for kind: int in groups:
			var label: String = "Salt" + Basin.Deposits.NAMES[kind]
			var group := chunk.get_node_or_null(label) as MultiMeshInstance3D
			var placements: Array[Transform3D] = groups[kind]
			_check(group != null and group.multimesh.instance_count == placements.size(), "Missing " + label)
			if not group:
				continue
			_check(group.multimesh.use_custom_data, "Missing bed probes on " + label)
			if not kinds.has(kind):
				_check_transfer(group.multimesh.mesh, label)
			kinds[kind] = true
			for placement in placements:
				_check_clear(placement * group.multimesh.mesh.get_aabb())
				pieces += 1
		for node in chunk.get_children():
			if node.name in Basin.Ruins.SITES:
				_check_clear(node.global_transform * node.mesh.get_aabb())
				_check(node.mesh.get_surface_count() == 1 and node.material_override == terrain._enamel,
					"Waterworks should share a single material per site")
				_check_transfer(node.mesh, node.name)
				if node.name == &"BrokenPier" or node.name == &"PumpStation":
					_check_waterworks_light(node)
				else:
					_check(not node.has_node("SaltBed"), "Gauge inherited a platform footprint")
				if node.name == &"BrokenPier":
					_check_deck(node, Basin.Ruins.pier)
				elif node.name == &"PumpStation":
					_check_deck(node, Basin.Ruins.pump)
				sites += 1
	_check(sites == Basin.Ruins.SITES.size(), "Missing waterworks")
	_check(max_cover > 0.6, "No contact shade below the salt islands")
	# This layout has a pool on the positive X side of the pump. Mirror
	# the placement to check that the tint follows the bank in world space.
	var flooded := Basin.Field.new(0)
	var pump := Basin.Ruins.pump.site
	var pose := Transform3D(Basis.IDENTITY, Vector3(pump.x, 0.0, pump.y))
	var banks := Basin._pool_light(flooded, pose).wetness
	pose.basis = Basis.from_scale(Vector3(-1, 1, 1))
	var mirrored := Basin._pool_light(flooded, pose).wetness
	_check(banks.z > banks.y and mirrored.is_equal_approx(Vector3(banks.x, banks.z, banks.y)),
		"Brine tint must follow the wet bank")
	pose.origin = Crossing.SHORE
	_check(Basin._pool_light(flooded, pose).wetness.is_zero_approx(), "Blue reflection on a dry bank")
	_check(kinds.size() == Basin.Deposits.NAMES.size() and pieces > 0, "Incomplete salt clusters")
	# These sites share the existing terrain body. Check the actual collision
	# mesh rather than just the visual bounding box.
	var space := course.glider.get_world_3d().direct_space_state
	for p in [Vector2(-1037, -124.63), Vector2(-1495, 254), Vector2(-1294, 172)]:
		var from := Vector3(p.x, 60.0, p.y)
		var ray := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * 65.0, 1)
		var hit := space.intersect_ray(ray)
		_check(not hit.is_empty() and hit.position.y > terrain.sample_height(p.x, p.y) + 2.0,
			"Missing solid scenery at %s" % p)
	print("Salt formations ", pieces, "  landmark batches ", sites)


func _check_transfer(mesh: ArrayMesh, label: String) -> void:
	var arrays := mesh.surface_get_arrays(0)
	if arrays[Mesh.ARRAY_CUSTOM0] == null:
		_check(false, "Missing transfer on " + label)
		return
	var data: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
	_check(data.size() == arrays[Mesh.ARRAY_VERTEX].size() * 4, "Missing transfer on " + label)
	var channels := 0
	for i in data.size():
		if data[i] > 0:
			channels |= 1 << (i % 4)
		if channels == 15:
			break
	_check(channels == 15, "Missing sky or directional bed light on " + label)


func _check_waterworks_light(site: MeshInstance3D) -> void:
	var patch := site.get_node_or_null("SaltBed") as Decal
	_check(patch != null and patch.cull_mask == TerrainManager.GROUND_LIGHT_MASK and patch.distance_fade_enabled,
		"Only the nearby lake bed should receive the waterworks footprint")
	if patch:
		var center := site.mesh.get_aabb().get_center()
		_check(patch.position.is_equal_approx(Vector3(center.x, 0, center.z))
				and (Vector2(patch.size.x, patch.size.z) * Basin.Density.WORLD).is_equal_approx(patch.texture_albedo.get_size()),
			"Misaligned salt bed under " + site.name)


func _check_deck(site: MeshInstance3D, ramp: Basin.Ruins.Ramp) -> void:
	# Ray-test the Blender mesh itself. The simple collider and hover probes
	# can agree with one another even if an export is offset or rotated.
	var triangles := site.mesh.generate_triangle_mesh()
	var crest := ramp.crest()
	crest.y += course.terrain.sample_height(ramp.site.x, ramp.site.y)
	for along: float in [-ramp.run * 0.91, -ramp.run * 0.39, -0.25, 0.21, ramp.deck * 0.88]:
		for side: float in [-0.45, 0.0, 0.45]:
			var p := crest + ramp.uphill * along + ramp.frame.x * (side * ramp.width)
			p.y += ramp.height_offset(along)
			var hit := triangles.intersect_segment(site.to_local(p + Vector3.UP), site.to_local(p + Vector3.DOWN))
			_check(not hit.is_empty() and site.to_global(hit.position).distance_to(p) < 0.02,
				"%s deck does not match the rideable surface at %s" % [site.name, p])


func _check_clear(bounds: AABB) -> void:
	var limit := Basin.Deposits.CLEAR_M
	_check(bounds.position.z >= limit or bounds.end.z <= -limit, "Westbound lane obstructed by %s" % bounds)
	var tower := Basin.Field.TOWER
	var plan := Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))
	_check(not plan.grow(40.0).has_point(tower), "Obstructed tower approach")


func _check_reflected_sky() -> void:
	var ridge := Ridge.new()
	var eye := Vector3(0, 5, 0)
	for example in [Vector2(-0.06, 0.0), Vector2(-0.10, 0.5), Vector2(-0.16, 1.0), Vector2(0.06, 1.0)]:
		var sun := Vector3(signf(example.x), absf(example.x), 0).normalized()
		var light := Crossing.BrineSky._visible_sun(ridge, eye, 8.0, sun)
		_check(absf(light - example.y) < 0.001, "Incorrect reflected sun at slope %s" % example.x)
	ridge.free()
	# The clock swaps materials on the same Sky when the preset changes.
	var sky := Sky.new()
	for shader in [DayNightCycle.CLASSIC_SHADER, DayNightCycle.MARS_SHADER,
			DayNightCycle.MARS_V2_SHADER, DayNightCycle.TERRAFORM_SHADER]:
		var source := ShaderMaterial.new()
		source.shader = shader
		source.set_shader_parameter(&"sun_visibility", 1.0)
		source.set_shader_parameter(&"show_stars", true)
		source.set_shader_parameter(&"star_gain", 3.0)
		sky.sky_material = source
		reflection._sync_sky(sky)
		var reflected := reflection._eye.environment.sky.sky_material as ShaderMaterial
		_check(reflected != source and reflected.shader == shader
				and reflected.get_shader_parameter(&"show_stars") == false
				and source.get_shader_parameter(&"show_stars") == true, "Only the brine should omit stars")
		source.set_shader_parameter(&"sun_direction", Vector3.DOWN)
		source.set_shader_parameter(&"star_gain", 1.5)
		reflected.set_shader_parameter(&"sun_visibility", 0.0)
		reflection._sync_sky(sky)
		_check(reflected.get_shader_parameter(&"sun_visibility") == 0.0
				and source.get_shader_parameter(&"sun_visibility") == 1.0, "Sun occlusion leaked between skies")
		_check(reflected == reflection._eye.environment.sky.sky_material
				and reflected.get_shader_parameter(&"sun_direction") == Vector3.DOWN
				and reflected.get_shader_parameter(&"star_gain") == 1.5
				and reflected.get_shader_parameter(&"show_stars") == false, "Brine lost the live sky or moon brightness")


func _check_reflection() -> void:
	reflection = course.get_node_or_null("BrineSky")
	if not reflection:
		_check(DisplayServer.get_name() == "headless", "Rendered Salt Flats scene did not attach the brine camera")
		# Exercise the same model bindings and camera maths on the dummy renderer.
		reflection = Crossing.BrineSky.new(
			course.terrain as Basin, course.glider, course.towers, course.get_node("Sun"))
		course.add_child(reflection)
	_check_reflected_sky()
	var fog := Environment.new()
	fog.fog_enabled = true
	fog.fog_light_color = Color("a67864")
	fog.fog_density = 0.00102
	fog.fog_sky_affect = 0.0
	for tint in [0.12, 0.0]:
		fog.fog_aerial_perspective = tint
		reflection._sync_models(fog)
		var reflected_fog := reflection._eye.environment
		_check(reflected_fog.fog_enabled and reflected_fog.fog_density == fog.fog_density
				and reflected_fog.fog_light_color == fog.fog_light_color
				and reflected_fog.fog_aerial_perspective == fog.fog_aerial_perspective
				and reflected_fog.fog_sky_affect == fog.fog_sky_affect, "Brine missed a change in scene fog")
	reflection._process(0.0)
	_check(reflection.render_target_update_mode == SubViewport.UPDATE_ALWAYS
		and reflection.size == Vector2i(960, 540) and reflection.world_3d != course.get_world_3d(),
		"Brine should share one isolated, low-resolution capture with the sky")
	var model := course.glider.get_node("Visual/GliderSkin/Model/GliderRoot")
	for path in ["GliderBoard", "Hero_Rig/Skeleton3D/Body", "Hero_Rig/Skeleton3D/Head",
			"SailPivot/MastBase", "SailPivot/MastBase/SailDeployRig/Skeleton3D/Solar Panel"]:
		var source := model.get_node(path) as MeshInstance3D
		var mirror := reflection._models.get(source) as MeshInstance3D
		_check(mirror != null and mirror.mesh == source.mesh
			and mirror.get_active_material(0) == source.get_active_material(0), "Missing shared reflection for " + path)
		if mirror and source.skin:
			_check(mirror.get_skin_reference() != null and mirror.get_skin_reference() == source.get_skin_reference(),
				"Reflection must use the animated skeleton for " + path)
		if mirror and source.name == &"Solar Panel":
			var sail = course.glider.get_node("SandAccumulation")._sail_motion
			for extension in [1.0, 0.0]:
				sail.advance(0.05, Vector3.RIGHT, extension)
				reflection._process(0.0)
				_check(mirror.mesh == source.mesh and mirror.get_active_material(0) == sail.material,
						"Brine reflection lost the solar film during deployment")
	for tower in course.towers:
		var horizon := tower.get_node("OutpostVisual/Horizon") as MeshInstance3D
		var mirror := reflection._models.get(horizon) as MeshInstance3D
		_check(mirror != null and mirror.mesh == horizon.mesh and mirror.visibility_range_begin == 0.0
			and mirror.global_position.is_equal_approx(horizon.global_position), "Missing silhouette for " + tower.name)
	var site := course.towers[1]
	var dish := site.get_node("OutpostVisual/Radar/Silhouette") as MeshInstance3D
	var reflected := reflection._models.get(dish) as MeshInstance3D
	_check(reflected != null and not reflected.visible, "Ordinary towers should have no reflected dish")
	var hull := reflection._models.get(site.get_node("OutpostVisual/Horizon")) as MeshInstance3D
	var tint := course.terrain.sample_tower_ground(site.global_position)
	_check(tint.z > tint.x, "No cool light above the salt pan")
	for part in [hull, reflected]:
		_check(part.get_instance_shader_parameter(&"tower_ground") == tint, "Brine lost the tower ground tint")
	site.is_bonus = true
	reflection._process(0.0)
	_check(hull.get_instance_shader_parameter(&"bonus_relay") == true, "Missing dish shade in the brine")
	_check(reflected != null and reflected.visible and reflected.mesh == dish.mesh
		and reflected.visibility_range_begin == 0.0 and reflected.global_transform.is_equal_approx(dish.global_transform),
		"Bonus reflections should use the distant dish even at close range")
	_check(dish.get_instance_shader_parameter(&"tower_ground") == tint,
			"Switching from regular to bonus lost the salt tint")
	# A tower can snap to its final site after the reflection is created.
	var start := site.global_position
	site.global_position = Crossing.SHORE
	site.snap_to_terrain()
	var shore := course.terrain.sample_tower_ground(site.global_position)
	_check(shore != tint, "Shore and pan returned the same tower light")
	for part in [hull, reflected]:
		_check(part.get_instance_shader_parameter(&"tower_ground") == shore,
				"Reflected bonus tower retained light from its previous site")
	site.global_position = start
	site.snap_to_terrain()
	site.is_bonus = false
	reflection._process(0.0)
	_check(hull.get_instance_shader_parameter(&"bonus_relay") == false, "Stale dish shade in the brine")
	_check(reflected != null and not reflected.visible, "Stale bonus dish in the brine")


func _check_enemy_reflections() -> void:
	var original_count := reflection._models.size()
	var eye := reflection._eye.global_transform
	var actors: Array[SwarmPill] = []
	var crawler := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
	for scene: PackedScene in [crawler, EnemyStreamSpawner.ChargerPillScene, EnemyStreamSpawner.LeaperPillScene,
			EnemyStreamSpawner.MachineGunDroneScene, EnemyStreamSpawner.LaserDroneScene, EnemyStreamSpawner.MissileDroneScene]:
		var unit := scene.instantiate() as SwarmPill
		course.add_child(unit)
		unit._terrain = course.terrain
		unit.global_position = eye * Vector3(0, 0, -12 - actors.size())
		unit.reset_physics_interpolation()
		actors.append(unit)
	reflection._process(0.12)
	for unit in actors:
		var parts: Array = reflection._enemies.get(unit, [])
		_check(parts.size() == (2 if unit is CombatDrone else 1), "Wrong reflected parts for " + unit.name)
		for source: MeshInstance3D in parts:
			var mirror := reflection._models[source]
			_check(mirror.mesh == source.mesh and mirror.global_transform.is_equal_approx(source.global_transform),
				"Brine lost enemy position or mesh for " + unit.name)
			if unit is CombatDrone:
				_check(mirror.get_active_material(0) == source.get_active_material(0)
						and mirror.get_instance_shader_parameter(&"mechanism") == source.get_instance_shader_parameter(&"mechanism"),
						"Brine lost a drone mechanism")
			else:
				var shell := mirror.material_override as ShaderMaterial
				var skin := source.get_active_material(0) as StandardMaterial3D
				_check(shell and skin and shell.get_shader_parameter(&"base_map") == skin.albedo_texture
						and mirror.get_skin_reference() != null and mirror.get_skin_reference() == source.get_skin_reference(),
						"Brine lost the shell texture or live skeleton for " + unit.name)
	actors[0].hide()
	actors[1].global_position = eye * Vector3(0, 0, -140)
	actors[2].global_position = eye * Vector3(0, 0, 18)
	reflection._process(0.12)
	_check(reflection._enemies.size() == 3, "Brine retained hidden, distant or offscreen units")
	for i in Crossing.BrineSky.ENEMY_LIMIT:
		var unit := crawler.instantiate() as SwarmPill
		course.add_child(unit)
		unit._terrain = course.terrain
		unit.global_position = eye * Vector3(0, 0, -30 - i)
		actors.append(unit)
	reflection._process(0.12)
	_check(reflection._enemies.size() == Crossing.BrineSky.ENEMY_LIMIT and reflection._enemies.has(actors[3])
			and not reflection._enemies.has(actors.back()), "Brine must prioritise nearby enemies in a large swarm")
	for unit in actors:
		unit.free()
	_check(reflection._models.size() == original_count and reflection._enemies.is_empty(),
			"Brine retained despawned enemy geometry")


func _check_weather() -> void:
	var whirl := course.get_node("SaltWhirl") as Whirl
	var fronts := course.get_node("SaltFronts") as Fronts
	var field := course.get_node("WindField") as WindField
	GameSettings.preferences["reduced"] = false
	whirl._process(0.0)
	var first := whirl.global_position
	whirl._process(0.5)
	var offset := whirl.global_position - first
	_check(whirl.visible and Vector2(offset.x, offset.z).dot(field.get_wind_direction()) > 0.0,
		"Salt whirl should follow wind")
	var drift := fronts._drift
	fronts._process(0.5)
	_check(fronts.visible and (fronts._drift - drift).is_equal_approx(field.get_wind_direction() * field.wind_strength * 0.5),
		"Wind curtains missed the wind field")
	var strength := field.wind_strength
	field.wind_strength = 0.0
	fronts._process(0.5)
	_check(not fronts.visible, "Still air should clear the crossing")
	field.wind_strength = strength
	GameSettings.preferences["reduced"] = true
	whirl._process(0.0)
	fronts._process(0.0)
	_check(not whirl.visible and not fronts.visible, "Reduced effects must hide the vortex and wind curtains")


func _check_controls() -> void:
	var day := course.cycle.time_normalized
	var finish := (course.terrain as Basin)._enamel
	var noon: Vector3 = finish.get_shader_parameter(&"works_salt")
	_check(noon.length() > 0.1, "Daylight missing from the waterworks")
	_press(KEY_L)
	_check(course.cycle.time_normalized > day and not course.cycle.is_night(), "Golden hour failed")
	_press(KEY_L)
	_check(course.cycle.is_night(), "Blue hour failed")
	var dusk: Vector3 = finish.get_shader_parameter(&"works_salt")
	_check(dusk.length() < noon.length() * 0.25, "Salt bounce stayed bright after sunset")
	for material in [course.terrain._surface, course.terrain._rock_material]:
		_check(material.get_shader_parameter(&"works_salt") == dusk, "Lake and rock clocks disagree at dusk")
	_press(KEY_L)
	_check(is_equal_approx(course.cycle.time_normalized, day), "Daylight failed to wrap")
	_check(noon.is_equal_approx(finish.get_shader_parameter(&"works_salt")), "Stale waterworks lighting")
	var checkpoints := [Crossing.SHORE, Crossing.PAN, Crossing.CHANNEL,
		Crossing.INTAKE, Crossing.ISLAND, Crossing.PIER]
	for key in [KEY_4, KEY_6, KEY_7, KEY_8, KEY_9, KEY_5]:
		_press(key)
		if not await _ready_to_ride():
			return
		var target: Vector3 = checkpoints[key - KEY_4]
		var p := course.glider.global_position
		_check(Vector2(p.x, p.z).distance_to(Vector2(target.x, target.z)) < 1.0, "Wrong checkpoint")
		var salt := (course.terrain as Basin).powder_at(p)
		for emitter in (course.get_node("SaltSkimmer") as Skimmer).emitters:
			var value: float = emitter.get_instance_shader_parameter(&"salt_fraction")
			_check(absf(value - salt) < 0.02, "Wrong salt colour on " + emitter.name)
		if key == KEY_4:
			_check(salt < 0.1, "Shore should lift red dust")
		elif key == KEY_5:
			_check(salt > 0.9, "Centre should lift white powder")
		elif key == KEY_6:
			_check(salt > 0.1 and salt < 0.9, "Channel should mix the two dust colours")
		elif key >= KEY_7:
			Input.action_press("move_forward")
			for tick in 235:
				await physics_frame
			Input.action_release("move_forward")
			_check(course.glider.global_position.x < target.x - 64.0, "Blocked landmark approach")
	_check(is_equal_approx(course.cycle.time_normalized, day) and course.cycle._wind_seconds > 0.0,
		"Keep weather moving with a fixed sun")


func _check_skim() -> void:
	var skim := course.get_node("SaltSkimmer") as Skimmer
	for loop in [Skimmer.CRUNCH, Skimmer.HISS]:
		_check(loop.loop_mode == AudioStreamWAV.LOOP_FORWARD and loop.get_length() > 4.0, "Missing salt loop")
	_check(not skim._hiss.playing and not skim._crust.playing, "Idle surface audio")
	Input.action_press("move_forward")
	for tick in 72:
		await physics_frame
	_check(skim._sprays[0].emitting and skim._sprays[1].emitting and skim._hiss.playing,
		"Moving board missed the brine")
	_check(skim._track.multimesh.visible_instance_count > 0, "No brine wake")
	Input.action_press("jump")
	for tick in 10:
		await physics_frame
	Input.action_release("jump")
	Input.action_release("move_forward")
	_check(not course.glider.is_grounded() and not skim._sprays[0].emitting, "Airborne board kept spraying")
	var p := course.glider.global_position
	var camera := course.get_viewport().get_camera_3d()
	var level := (camera.get_camera_transform().origin.y + reflection._eye.global_position.y) * 0.5
	_check(absf(level - course.terrain.sample_height(p.x, p.z)) < 0.05, "Mirror followed the board into the air")
	_press(KEY_0)
	if not await _ready_to_ride():
		return
	_check(skim._track.multimesh.visible_instance_count == 0 and not skim._hiss.playing,
		"Checkpoint left live spray or trail")
	Input.action_press("move_forward")
	Input.action_press("boost")
	for tick in 58:
		await physics_frame
	_check(skim._crust.playing and not skim._sprays[0].emitting and skim._track.multimesh.visible_instance_count > 0,
		"Dry boost missed the swept powder or crust sound")
	Input.action_release("boost")
	Input.action_release("move_forward")
	skim._track.update_track(Skimmer.Wake.LIFETIME + 0.1, Vector3.ZERO, 0.0, 0.0)
	_check(skim._track.multimesh.visible_instance_count == 0,
		"Dry boost streak failed to fade")
	course._jump_to(Vector3(-1075, 0, 0))
	if not await _ready_to_ride():
		return
	Input.action_press("move_forward")
	Input.action_press("steer_right")
	var kicked_chips := false
	for tick in 86:
		await physics_frame
		kicked_chips = kicked_chips or skim._chips.emitting
	Input.action_release("steer_right")
	Input.action_release("move_forward")
	_check(kicked_chips, "Hard turn should scatter chips on brittle ground")


func _check_ramps() -> void:
	for key in [KEY_J, KEY_P]:
		var ramp := Basin.Ruins.pier if key == KEY_J else Basin.Ruins.pump
		var cruise := await _ride_ramp(key, ramp, false, false)
		var boosted := await _ride_ramp(key, ramp, true, false)
		var jumped := await _ride_ramp(key, ramp, false, true)
		_check(cruise > ramp.deck + 10.0, "Failed to clear the walkway at cruise speed")
		_check(boosted > cruise and jumped > cruise, "Boost and a timed jump should extend the flight")
		print("Ramp ", ramp.site, "  cruise / boost / jump (m) ", Vector3(cruise, boosted, jumped))

	var pier := Basin.Ruins.pier
	var board := course.glider as Skimmer.Board
	# Starting at the foot without a run-up should cross the bend without
	# a tiny hop and a second touchdown on the flat part of the pier.
	course._jump_facing(pier.crest() - pier.uphill * pier.run, PI)
	if not await _ready_to_ride():
		return
	Input.action_press("move_forward")
	var reached_deck := false
	for tick in 420:
		await physics_frame
		if board.is_gliding():
			break
		if (board.global_position - pier.crest()).dot(pier.uphill) > pier.deck * 0.5:
			reached_deck = board.over_walkway()
			break
	Input.action_release("move_forward")
	_check(reached_deck, "Slow approach should stay on the pier")

	# Cross between the second and third pier supports where the old pipe
	# has sunk into the salt. The board should pass below the incline.
	var across := pier.frame.x
	var under := pier.crest() - pier.uphill
	course._jump_facing(under - across * 15.0, atan2(across.x, across.z))
	if not await _ready_to_ride():
		return
	Input.action_press("move_forward")
	var passed := false
	for tick in 150:
		await physics_frame
		if board.over_walkway() or not board.is_grounded():
			break
		if (board.global_position - under).dot(across) > pier.width:
			passed = true
			break
	Input.action_release("move_forward")
	_check(passed, "Pier caught a rider underneath the platform")


func _ride_ramp(key: Key, ramp: Basin.Ruins.Ramp, boost: bool, jump: bool) -> float:
	_press(key)
	if not await _ready_to_ride():
		return 0.0
	var board := course.glider as Skimmer.Board
	var skim := course.get_node("SaltSkimmer") as Skimmer
	var space := board.get_world_3d().direct_space_state
	var launch := -INF
	var distance := 0.0
	var on_steel := false
	var tapped := false
	Input.action_press("move_forward")
	if boost:
		Input.action_press("boost")
	for tick in 540:
		await physics_frame
		var p := board.global_position
		var along := (p - ramp.crest()).dot(ramp.uphill)
		if not on_steel and board.over_walkway() and along > -ramp.run * 0.5:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 3.0, 1))
			_check(not hit.is_empty() and absf(hit.position.y - board._get_ground_y(p.x, p.z)) < 0.01,
				"Hover height disagrees with the ramp collider")
			_check(board.is_grounded() and not skim._sprays[0].emitting and not skim._dust._wake.emitting,
				"Board lost support or kicked up a wake on steel")
			on_steel = true
		if jump and not tapped and along >= -1.0:
			Input.action_press("jump")
			tapped = true
		elif tapped:
			Input.action_release("jump")
		if not is_finite(launch) and board.is_gliding():
			launch = along
			_check(on_steel and absf(launch) < 1.5 and board.velocity.y > 1.0,
				"Expected an uphill launch from the lip at %s" % ramp.site)
		elif is_finite(launch) and board.is_grounded():
			distance = along - launch
			break
	for action in ["move_forward", "boost", "jump"]:
		Input.action_release(action)
	_check(distance > 0.0 and not board.over_walkway(), "No landing back on the salt")
	return distance


func _cross() -> void:
	_press(KEY_R)
	if not await _ready_to_ride():
		return
	var board := course.glider
	_check(board.global_position.x > 0.0, "Restart skipped the entry dunes")
	_check(reflection.render_target_update_mode == SubViewport.UPDATE_DISABLED
		and not course.terrain._surface.get_shader_parameter(&"sky_ready"), "Mirror still active in the dunes")
	var finish: float = course.towers.back().position.x
	var clearance := INF
	var drift := 0.0
	Input.action_press("move_forward")
	for tick in 8400:
		await physics_frame
		var p := board.global_position
		clearance = minf(clearance, p.y - course.terrain.sample_height(p.x, p.z))
		drift = maxf(drift, absf(p.z))
		if p.x < finish:
			break
	Input.action_release("move_forward")
	print("Westbound finish ", board.global_position, "  min clearance ", clearance, "  drift ", drift)
	_check(board.global_position.x < finish and clearance > 0.0 and drift < 20.0,
		"Could not cruise from the dune ridge past Tower 3")
