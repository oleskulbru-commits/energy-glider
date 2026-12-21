extends TerrainManager

const Heights := preload("res://scripts/test/badlands_height.gd")
const Talus := preload("res://scripts/test/badlands_talus.gd")
const SURFACE := preload("res://shaders/test/badlands.gdshader")

# The mesa skyline must be visible long before normal streaming reaches it.
# Keep the six rows of cliffs resident. Dunes beyond them still stream normally.
const BASIN := Rect2i(-9, -3, 8, 6)

var _surface := ShaderMaterial.new()
var _stone: ArrayMesh


func course_ready() -> bool:
	return _pending_chunks.is_empty() and spawn_progress() >= 1.0


func region_at(position: Vector3) -> float:
	return (_height_sampler as Heights).badlands_weight(position.x, position.z)


func _apply_session_seed() -> void:
	# F6 uses the seed in the inspector. Never open the campaign's run_session.cfg.
	pass


func _prewarm_height_cache() -> void:
	_height_sampler = Heights.new(world_seed)
	super._prewarm_height_cache()


func _request_initial_chunks() -> void:
	var sand := sand_material as StandardMaterial3D
	_surface.shader = SURFACE
	_surface.set_shader_parameter("sand", sand.albedo_texture)
	_surface.set_shader_parameter("ripples", sand.normal_texture)
	_surface.set_shader_parameter("sand_tint", sand.albedo_color)
	_surface.set_shader_parameter("sand_scale", sand.uv1_scale.x)
	var noise := FastNoiseLite.new()
	noise.seed = world_seed + 181
	noise.frequency = 0.044
	noise.fractal_octaves = 5
	var weathering := NoiseTexture2D.new()
	weathering.noise = noise
	weathering.width = 256
	weathering.height = 256
	weathering.seamless = true
	_surface.set_shader_parameter("weathering", weathering)
	_stone = Talus.build_stone(_surface)
	super._request_initial_chunks()
	for x in range(BASIN.position.x, BASIN.end.x):
		for z in range(BASIN.position.y, BASIN.end.y):
			_request_chunk(Vector2i(x, z))


func _chunk_chebyshev_distance(key: Vector2i, center: Vector2i) -> int:
	# Preserve normal near-first priority, including after a checkpoint jump.
	var distance := super._chunk_chebyshev_distance(key, center)
	return mini(distance, UNLOAD_RADIUS) if BASIN.has_point(key) else distance


func _build_chunk_async(key: Vector2i) -> void:
	var sampler := Heights.new(world_seed)
	var result := ChunkBuilder.build(sampler, key.x, key.y)
	var arrays: Array = result.mesh_arrays
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	var stones: Array[Transform3D] = []
	var faces: PackedVector3Array
	if BASIN.has_point(key):
		for i in vertices.size():
			var point := vertices[i]
			colors[i] = Color(sampler.badlands_weight(point.x, point.z), 0.0, 0.0)
		stones = Talus.scatter(world_seed, key, vertices, colors)
		# Hover probes can clear ordinary dunes. A near-vertical rock face can
		# rise faster than their floor correction, so collide with the actual mesh.
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		faces.resize(indices.size())
		for i in indices.size():
			faces[i] = vertices[indices[i]]
	else:
		colors.fill(Color.BLACK)
		faces = ChunkBuilder.collision_faces(result)
	arrays[Mesh.ARRAY_COLOR] = colors
	_on_chunk_built.call_deferred({
		"chunk_key": key, "mesh_arrays": arrays, "stones": stones,
		"collision_faces": faces,
	})


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if BASIN.has_point(payload.chunk_key):
		(_height_sampler as Heights).cliff_grids[payload.chunk_key] = payload.mesh_arrays[Mesh.ARRAY_VERTEX]
	var ground := chunk.get_child(0) as MeshInstance3D
	ground.material_override = _surface
	if not payload.stones.is_empty():
		chunk.add_child(Talus.instances(_stone, payload.stones))
	return chunk
