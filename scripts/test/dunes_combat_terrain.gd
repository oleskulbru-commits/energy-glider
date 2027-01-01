extends "res://scripts/test/biome_preview_terrain.gd"

const Banks := preload("res://scripts/test/dune_banks.gd")
const Talus := preload("res://scripts/test/badlands_talus.gd")
const DuneSurface := preload("res://scripts/materials/dune_surface.gd")
const DuneLight := preload("res://scripts/world/dune_indirect.gd")
const EnemyLight := preload("res://scripts/world/terrain_enemy_light.gd")

## Wind-sorted sand shared by all streamed chunks in the F6 course.
var _drifts := DuneSurface.Drifts.new()
var _surface: ShaderMaterial
var _shale := ShaderMaterial.new()
var _slab: ArrayMesh
var _field_seed: int
var _indirect: DuneLight
var _profile: Band.DuneProfile


func camera_landscape(_point: Vector3) -> Vector3:
	return Vector3(1, 0, 0)


func biome_location(point: Vector3) -> PackedStringArray:
	# Standalone F6 uses the fixed crescent banks without a campaign profile.
	return PackedStringArray(["Dunes", _profile.region_name(-point.x) if _profile else "Crescents"])


func _prewarm_height_cache() -> void:
	_field_seed = layout_seed()
	if world_stretch and world_stretch.regions:
		_profile = Band.DuneProfile.new(world_stretch)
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
	_drifts.add_visit(_field_seed, 0.0, -preview_offsets()[-1])
	var dunes := DuneSurface.new(sand_material, world_seed, true)
	sand_material = dunes.sand
	_surface = dunes.material
	_skyline = Skyline.new(Skyline.DUNES, _bank_field, _surface, Callable(), _drifts.apply_to)
	add_child(_skyline, false, Node.INTERNAL_MODE_BACK)
	_shale.shader = preload("res://shaders/test/dune_shale.gdshader")
	_shale.set_shader_parameter("bedrock", DuneSurface.BEDROCK)
	_shale.set_shader_parameter("bedrock_surface", DuneSurface.BEDROCK_SURFACE)
	_shale.set_shader_parameter("density", dunes.sand.albedo_texture.get_width() * dunes.sand.uv1_scale.x)
	_slab = Talus.build_stone(_shale)
	var clock := get_node_or_null("../DayNightCycle") as DayNightCycle
	if clock:
		_indirect = clock.dune_light
		_indirect.bind(_surface)
		_indirect.bind(_shale)
		add_child(EnemyLight.new(self, clock))
	super._request_initial_chunks()


func set_surface_preview(mode: int) -> void:
	_drifts.preview = mode
	_surface.set_shader_parameter(&"dune_preview", mode)
	_shale.set_shader_parameter(&"dune_preview", mode)


func sample_tower_ground(point: Vector3) -> Vector4:
	return DuneLight.tower_ground(_profile.ochre(-point.x) if _profile else 0.48)


func sample_rider_bounce(point: Vector3, clearance: float) -> Vector4:
	if not _indirect:
		return Vector4.ZERO
	return _indirect.reflected_light(point, clearance, _active_chunks, _world_to_chunk(point), _drifts)


func _bank_field() -> Banks:
	var sampler := Banks.new(world_seed, _field_seed)
	# The prewarmed sampler already has the selected visit's origin, even
	# if the first skyline request precedes the director's spawn update.
	sampler.set_run_origin(_height_sampler.run_origin)
	return sampler


func _build_chunk_async(key: Vector2i) -> void:
	var sampler := _bank_field()
	var result := sampler.build(key)
	var grid := DuneLight.Grid.new()
	grid.bake(result, sampler, _profile)
	var payload := _chunk_payload(key, sampler, result)
	var slabs := sampler.outcrops(result, key, _field_seed)
	var probes := PackedColorArray()
	for pose in slabs:
		probes.append(grid.sample(Vector2(pose.origin.x, pose.origin.z) - Vector2(key) * CHUNK_SIZE))
	payload.dune_light = grid
	payload.slabs = slabs
	payload.probes = probes
	call_deferred("_on_chunk_built", payload)


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	chunk.set_meta(DuneLight.Grid.META, payload.dune_light)
	var ground := chunk.get_child(0) as MeshInstance3D
	ground.material_override = _surface
	_drifts.apply_to(ground, payload.chunk_key.x)
	if not payload.slabs.is_empty():
		var slabs := Talus.instances(_slab, payload.slabs, payload.probes)
		slabs.layers = ground.layers
		_drifts.apply_to(slabs, payload.chunk_key.x)
		chunk.add_child(slabs)
	return chunk
