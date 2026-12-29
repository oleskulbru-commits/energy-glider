extends "res://scripts/test/biome_preview_terrain.gd"

const Banks := preload("res://scripts/test/dune_banks.gd")
const Talus := preload("res://scripts/test/badlands_talus.gd")
const DuneSurface := preload("res://scripts/materials/dune_surface.gd")

## Wind-sorted sand shared by all streamed chunks in the F6 course.
var _surface: ShaderMaterial
var _slab: ArrayMesh
var _field_seed: int


func _prewarm_height_cache() -> void:
	_field_seed = layout_seed()
	_height_sampler = Banks.new(world_seed, _field_seed)
	_height_sampler.set_run_origin(run_origin)
	if not world_stretch:
		super._prewarm_height_cache()
		return
	# Sample campaign difficulty at the selected visit while PlayerRig
	# still uses the local origin for its initial spawn.
	_height_sampler.set_run_origin(Vector2(world_stretch.origin_m, run_origin.y))
	for west in range(0, ceili(world_stretch.length_m + CHUNK_SIZE), int(CHUNK_SIZE)):
		_height_sampler.sample_height(-west, run_origin.y)


func _request_chunk(key: Vector2i) -> void:
	# Workers copy run_origin. Wait until the director maps the local grid
	# onto the correct leg, so even the first row matches the hover probes.
	if world_stretch and run_origin.x != world_stretch.origin_m:
		return
	super._request_chunk(key)


func _request_initial_chunks() -> void:
	var dunes := DuneSurface.new(sand_material, world_seed, true)
	sand_material = dunes.sand
	_surface = dunes.material
	var shale := ShaderMaterial.new()
	shale.shader = preload("res://shaders/test/dune_shale.gdshader")
	shale.set_shader_parameter("bedrock", DuneSurface.BEDROCK)
	shale.set_shader_parameter("bedrock_surface", DuneSurface.BEDROCK_SURFACE)
	shale.set_shader_parameter("density", dunes.sand.albedo_texture.get_width() * dunes.sand.uv1_scale.x)
	_slab = Talus.build_stone(shale)
	super._request_initial_chunks()


func _build_chunk_async(key: Vector2i) -> void:
	var sampler := Banks.new(world_seed, _field_seed)
	sampler.set_run_origin(run_origin)
	var result := sampler.build(key)
	call_deferred("_on_chunk_built", {
		"chunk_key": key,
		"mesh_arrays": result.mesh_arrays,
		"crests": ChunkBuilder.crest_points(result),
		"collision_faces": ChunkBuilder.collision_faces(result),
		"slabs": sampler.outcrops(result, key, _field_seed),
	})


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	var ground := chunk.get_child(0) as MeshInstance3D
	ground.material_override = _surface
	if not payload.slabs.is_empty():
		var slabs := Talus.instances(_slab, payload.slabs)
		slabs.layers = ground.layers
		chunk.add_child(slabs)
	return chunk
