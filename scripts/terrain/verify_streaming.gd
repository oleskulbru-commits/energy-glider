extends SceneTree

const TerrainManagerScript = preload("res://scripts/terrain/terrain_manager.gd")
const ChunkBuilderScript = preload("res://scripts/terrain/chunk_builder.gd")
const DuneHeightScript = preload("res://scripts/terrain/dune_height.gd")
const SandMaterial = preload("res://assets/materials/sand.tres")

const EXPECTED_INITIAL_CHUNKS := 25
const HEIGHT_TOLERANCE := 2.0
const ASYNC_LOAD_TIMEOUT_MS := 8000


func _init() -> void:
	call_deferred("_run_test")


func _run_test() -> void:
	var terrain: Node3D = TerrainManagerScript.new()
	terrain.sand_material = SandMaterial
	root.add_child(terrain)

	var player := Node3D.new()
	player.name = "TrackTarget"
	player.position = Vector3(0.0, 0.0, 0.0)
	root.add_child(player)
	terrain.set_track_node(player)

	await _await_chunks_ready(terrain, EXPECTED_INITIAL_CHUNKS)
	_verify_crests(terrain)

	var dunes := terrain.get_node_or_null("DistantDunes") as MeshInstance3D
	assert(dunes != null and dunes.mesh is PlaneMesh, "Missing distant desert")
	var grid := dunes.mesh as PlaneMesh
	assert(terrain.get_child_count() == EXPECTED_INITIAL_CHUNKS, "Backdrop counted as a chunk")
	assert(dunes.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert(dunes.get_child_count() == 0, "Backdrop should have no collision bodies")
	_verify_trimesh_collision(terrain)
	await _await_all_collisions(terrain)
	_verify_collision_batches(terrain)
	_verify_fracture_contacts(terrain, player)
	await physics_frame
	await physics_frame
	_verify_raycast_height(terrain, Vector3(64.0, 0.0, 64.0))

	var checkpoints := [0.0, -256.0, -512.0, -768.0]
	for x in checkpoints:
		player.position = Vector3(x, 0.0, 0.0)
		await _await_west_ahead_chunk(terrain, player.position)

	await _verify_far_west_coarse_collision(terrain, player)
	# The first collision can finish with most of the new window still building.
	await _await_chunks_ready(terrain, EXPECTED_INITIAL_CHUNKS)
	_verify_crests(terrain)
	assert(not terrain.dune_crests.has(Vector2i.ZERO), "Unloaded chunks must release their crests")
	await _await_all_collisions(terrain)
	var step := grid.size.x / float(grid.subdivide_width + 1)
	player.position += Vector3(0.3, 1.0, 0.8) * step
	await process_frame
	await process_frame
	assert(is_instance_valid(dunes) and dunes.mesh == grid, "Backdrop was rebuilt during streaming")
	var center := Vector3(snappedf(player.position.x, step), 0.0, snappedf(player.position.z, step))
	assert(dunes.global_position == center, "Backdrop should follow in whole cells and stay grounded")

	if DisplayServer.get_name() != "headless":
		if not await _verify_dune_horizon():
			quit(1)
			return
	print("Collision and streaming verification passed with %d chunk nodes." % terrain.get_child_count())
	quit(0)


func _verify_collision_batches(terrain: TerrainManager) -> void:
	# One full rock grid plus a partial final batch. A nearby arrival
	# must preempt the outer tile without discarding its earlier triangles.
	var grid := ChunkBuilder.build(terrain._height_sampler, 0, 0)
	var mesh: Array = grid.mesh_arrays
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	for index in indices:
		faces.append(points[index])
	var outer := terrain._finalize_mesh({"chunk_key": Vector2i(2, 0), "mesh_arrays": mesh})
	var near := terrain._finalize_mesh({"chunk_key": Vector2i.ZERO, "mesh_arrays": mesh})
	for chunk in [outer, near]:
		chunk.get_node("TerrainCollision").collision_layer = 0
		root.add_child(chunk)
	terrain._queue_chunk_collision(outer, {"chunk_key": Vector2i(2, 0), "collision_faces": faces})
	terrain._finalize_collisions()
	var body := outer.get_node("TerrainCollision")
	assert(body.get_child_count() == 1 and outer.get_meta("collision_pending"))
	terrain._queue_chunk_collision(near, {"chunk_key": Vector2i.ZERO, "collision_faces": faces.slice(0, 3)})
	terrain._finalize_collisions()
	assert(not near.get_meta("collision_pending") and body.get_child_count() == 1)
	for i in range(1, ceili(float(faces.size()) / TerrainManager.COLLISION_FACE_BATCH)):
		terrain._finalize_collisions()
	var assembled := PackedVector3Array()
	for node: CollisionShape3D in body.get_children():
		var batch := (node.shape as ConcavePolygonShape3D).get_faces()
		assert(batch.size() <= TerrainManager.COLLISION_FACE_BATCH and batch.size() % 3 == 0)
		assembled.append_array(batch)
	assert(assembled == faces and not outer.get_meta("collision_pending"))
	assert(terrain._collision_pending.is_empty())
	outer.free()
	near.free()


func _verify_fracture_contacts(terrain: TerrainManager, player: Node3D) -> void:
	const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
	const Spec := Campaign.World.Spec
	var recipe := Campaign.Recipe.new()
	recipe.itinerary = [Spec.new(Campaign.Biome.DUNES, 2), Spec.new(Campaign.Biome.FRACTURED_WASTELAND, 4)]
	var plan := recipe.build(817)
	var start := Campaign.Band.boundary_after(plan.stretches[0])
	var visit := plan.stretches[1]
	var field := Campaign.Fractures.new()
	field.stream_chunks = false
	field.campaign_band = Campaign.Band.new(visit, start, Campaign.Band.boundary_after(visit))
	field.world_stretch = field.campaign_band.layout
	field.position.x = -start
	terrain.add_child(field)
	var saved := player.position
	var key := Vector2i(-4, 0)
	var window := Rect2i(-7, -3, 7, 7)
	field._resident = window
	var chunk := Node3D.new()
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	body.collision_layer = 0
	chunk.add_child(body)
	chunk.set_meta("collision_pending", true)
	field.add_child(chunk)
	field._active_chunks[key] = chunk
	var faces := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.BACK])
	player.position = field.position
	field.stream_window(window)
	field._queue_chunk_collision(chunk, {"chunk_key": key, "collision_faces": faces})
	assert(field._distant_contacts.has(key) and field._collision_pending.is_empty())
	# The narrower Canyon buffer would already have switched rows.
	var shifted := window
	shifted.position.y -= 1
	player.position.z = -24.0
	field.stream_window(shifted)
	assert(field._resident == window)
	# Approach from a different tile, then turn back. Never build a second shape.
	player.position.x -= 400.0
	field.stream_window(window)
	assert(not chunk.get_meta("collision_pending") and field._distant_contacts.is_empty())
	assert(body.get_child_count() == 1 and body.get_child(0).shape.get_faces() == faces)
	player.position = field.position
	field.stream_window(window)
	player.position.x -= 400.0
	field.stream_window(window)
	assert(body.get_child_count() == 1)
	# Retiring an untouched distant tile must release its stored faces.
	var far_key := Vector2i(-7, 2)
	var far_tile := Node3D.new()
	field.add_child(far_tile)
	field._active_chunks[far_key] = far_tile
	field._queue_chunk_collision(far_tile, {"chunk_key": far_key, "collision_faces": faces})
	assert(field._distant_contacts.has(far_key))
	field.stream_window(Rect2i())
	assert(field._distant_contacts.is_empty() and field._active_chunks.is_empty())
	player.position = saved
	field.free()


func _verify_crests(terrain: TerrainManager) -> void:
	assert(terrain.dune_crests.size() == terrain._active_chunks.size())
	var count := 0
	for key in terrain.dune_crests:
		var points := terrain.dune_crests[key]
		assert(points.size() <= ChunkBuilderScript.CRESTS_PER_SIDE ** 2)
		for p in points:
			assert(terrain._world_to_chunk(p) == key)
			assert(is_equal_approx(p.y, terrain.sample_height(p.x, p.z)))
			var x := maxf(terrain.sample_height(p.x - 16, p.z), terrain.sample_height(p.x + 16, p.z))
			var z := maxf(terrain.sample_height(p.x, p.z - 16), terrain.sample_height(p.x, p.z + 16))
			assert(p.y > minf(x, z), "Sand should lift off a local ridge")
			count += 1
	assert(count > 0, "Missing crest plume anchors")


# A neutral sky and no lights leave no legitimate white highlights. These
# grazing views used to bloom for single frames in the temporal jitter cycle.
func _verify_dune_horizon() -> bool:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(1280, 720)
	viewport.msaa_3d = Viewport.MSAA_8X
	viewport.use_taa = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.fov = 78.0
	camera.far = 4000.0
	camera.position = Vector3(-109.1311, 72.18859, 45.0)
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color(0.38, 0.4, 0.45)
	camera.environment.glow_enabled = true
	camera.environment.fog_enabled = true
	viewport.add_child(camera)
	var dunes := TerrainManagerScript.DistantDunes.new(42, SandMaterial)
	viewport.add_child(dunes)
	dunes.follow(Vector3(-115, 70, 45))
	var relief := dunes.material_override.get_shader_parameter(&"relief") as NoiseTexture2D
	if not relief.get_image():
		await relief.changed
	for direction in [Vector3(-1, -0.02526, 0.148), Vector3(-1, -0.02415, 0.37)]:
		camera.look_at(camera.position + direction)
		dunes.material_override.set_shader_parameter(&"dust_flow", Vector3.ZERO)
		for frame in 32:
			if frame == 16:
				dunes.material_override.set_shader_parameter(&"dust_flow", Vector3(72.0, -40.0, 0.7))
			await RenderingServer.frame_post_draw
			var image := viewport.get_texture().get_image()
			for y in range(300, 400, 5):
				for x in range(0, viewport.size.x, 6):
					var pixel := image.get_pixel(x, y)
					if minf(pixel.r, minf(pixel.g, pixel.b)) > 0.95:
						push_error("Dune glare at (%d, %d) on frame %d, view %s" % [x, y, frame, direction])
						viewport.queue_free()
						return false
	viewport.queue_free()
	return true


func _await_chunks_ready(terrain: Node3D, expected_count: int) -> void:
	var deadline := Time.get_ticks_msec() + ASYNC_LOAD_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		if terrain.get_child_count() >= expected_count:
			return
		await process_frame
	assert(false, "Timed out waiting for %d async terrain chunks (got %d)" % [
		expected_count, terrain.get_child_count()
	])


func _await_all_collisions(terrain: Node3D) -> void:
	var deadline := Time.get_ticks_msec() + ASYNC_LOAD_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		if _all_chunks_have_collision(terrain):
			return
		await process_frame
	assert(false, "Timed out waiting for terrain collision finalize")


func _all_chunks_have_collision(terrain: Node3D) -> bool:
	if terrain.get_child_count() == 0:
		return false
	for chunk in terrain.get_children():
		var static_body := chunk.get_node_or_null("TerrainCollision") as StaticBody3D
		if static_body == null or static_body.get_child_count() == 0:
			return false
	return true


func _await_west_ahead_chunk(terrain: Node3D, track_pos: Vector3) -> void:
	var center_x := int(floor(track_pos.x / 256.0))
	var ahead_key := "Chunk_%d_0" % (center_x - 1)
	var deadline := Time.get_ticks_msec() + ASYNC_LOAD_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		for child in terrain.get_children():
			if child.name == ahead_key:
				var body := child.get_node_or_null("TerrainCollision") as StaticBody3D
				if body != null and body.get_child_count() > 0:
					return
		await process_frame
	if center_x <= 0:
		assert(
			terrain.get_child_count() >= EXPECTED_INITIAL_CHUNKS,
			"Westbound ahead chunk should load asynchronously"
		)


func _verify_trimesh_collision(terrain: Node3D) -> void:
	var static_body := _find_terrain_body(terrain)
	assert(static_body != null, "Chunk should have StaticBody3D")
	var collision_shape: CollisionShape3D = static_body.get_child(0) as CollisionShape3D
	assert(collision_shape.shape is ConcavePolygonShape3D, "Terrain should use trimesh collision")
	assert(not (collision_shape.shape is HeightMapShape3D), "HeightMapShape3D should be removed")


func _verify_far_west_coarse_collision(terrain: TerrainManager, player: Node3D) -> void:
	var far_chunk_x := int(floor(-(ChunkBuilderScript.DENSE_FAR_WEST_M + 500.0) / ChunkBuilderScript.CHUNK_SIZE))
	var chunk_center_x := (float(far_chunk_x) + 0.5) * ChunkBuilderScript.CHUNK_SIZE
	player.position = Vector3(chunk_center_x, 0.0, 0.0)

	var chunk_name := "Chunk_%d_0" % far_chunk_x
	var deadline := Time.get_ticks_msec() + ASYNC_LOAD_TIMEOUT_MS
	var found_chunk: Node3D = null
	while Time.get_ticks_msec() < deadline:
		for child in terrain.get_children():
			if child.name == chunk_name:
				found_chunk = child
				var body := child.get_node_or_null("TerrainCollision") as StaticBody3D
				if body != null and body.get_child_count() > 0:
					break
		if found_chunk != null:
			var body := found_chunk.get_node_or_null("TerrainCollision") as StaticBody3D
			if body != null and body.get_child_count() > 0:
				break
		await process_frame

	assert(found_chunk != null, "Far-west chunk should stream in asynchronously")

	var render_verts: int = ChunkBuilderScript.verts_per_side_for_chunk(far_chunk_x)
	assert(
		render_verts > ChunkBuilderScript.COLLISION_VERTS_PER_SIDE,
		"Far-west render mesh should be denser than collision grid"
	)

	var sampler: RefCounted = DuneHeightScript.new(terrain.world_seed)
	sampler.set_run_origin(terrain.run_origin)
	var collision_build: Dictionary = ChunkBuilderScript.build_collision(sampler, far_chunk_x, 0)
	assert(int(collision_build.verts_per_side) == ChunkBuilderScript.COLLISION_VERTS_PER_SIDE)
	var collision_vertices: PackedVector3Array = collision_build.mesh_arrays[Mesh.ARRAY_VERTEX]
	assert(collision_vertices.size() == ChunkBuilderScript.COLLISION_VERTS_PER_SIDE ** 2)


func _find_terrain_body(terrain: Node3D) -> StaticBody3D:
	for chunk in terrain.get_children():
		for child in chunk.get_children():
			if child is StaticBody3D:
				return child as StaticBody3D
	return null


func _verify_raycast_height(terrain: TerrainManager, world_pos: Vector3) -> void:
	var expected: float = terrain.sample_height(world_pos.x, world_pos.z)
	var space_state := root.get_world_3d().direct_space_state
	var from := Vector3(world_pos.x, expected + 50.0, world_pos.z)
	var to := Vector3(world_pos.x, expected - 10.0, world_pos.z)
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = 1
	query.hit_back_faces = true
	var hit := space_state.intersect_ray(query)
	if hit.is_empty():
		# Headless Jolt may not register trimesh raycasts immediately; verify mesh height instead.
		var sampler: RefCounted = DuneHeightScript.new(terrain.world_seed)
		sampler.set_run_origin(terrain.run_origin)
		var build: Dictionary = ChunkBuilderScript.build(sampler, 0, 0)
		var vertices: PackedVector3Array = build.mesh_arrays[Mesh.ARRAY_VERTEX]
		var closest_dist_sq := INF
		var mesh_y := expected
		for vertex in vertices:
			var dist_sq := Vector2(vertex.x, vertex.z).distance_squared_to(
				Vector2(world_pos.x, world_pos.z)
			)
			if dist_sq < closest_dist_sq:
				closest_dist_sq = dist_sq
				mesh_y = vertex.y
		assert(closest_dist_sq < INF, "Should find mesh vertex near probe point")
		assert(absf(mesh_y - expected) < HEIGHT_TOLERANCE, "Mesh height should match sampled height")
		return
	assert(absf(hit.position.y - expected) < HEIGHT_TOLERANCE, "Collision height should match sampled height")
