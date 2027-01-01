extends "res://scripts/test/biome_preview_terrain.gd"

const Density := preload("res://scripts/materials/texel_density.gd")
const DuneSurface := preload("res://scripts/materials/dune_surface.gd")
const Heights := preload("res://scripts/test/badlands_height.gd")
const Talus := preload("res://scripts/test/badlands_talus.gd")
const Rocks := preload("res://scripts/test/badlands_rocks.gd")
const Scatter := preload("res://scripts/test/badlands_scatter.gd")
const Terraforming := preload("res://scripts/world/terraforming_sites.gd")
const SURFACE := preload("res://shaders/test/badlands.gdshader")
const SANDSTONE := preload("res://shaders/test/badlands_sandstone.gdshader")
const SANDSTONE_TILES := {
	"crust_color": preload("res://assets/materials/badlands/canyon_sandstone_rock_vimldgeg_color.res"),
	"crust": preload("res://assets/materials/badlands/canyon_sandstone_rock_vimldgeg_surface.res"),
	"bedding_color": preload("res://assets/materials/badlands/layered_rock_cliff_ulliefuew_color.res"),
	"bedding": preload("res://assets/materials/badlands/layered_rock_cliff_ulliefuew_surface.res"),
}

# The mesa skyline must be visible long before normal streaming reaches it.
# Keep the six rows of cliffs resident. Dunes beyond them still stream normally.
const BASIN := Rect2i(-9, -3, 8, 6)
var _resident := BASIN
var _stream_tick := -1
var _previous_frame_spare := false

## Disable before running F6 to ride just the two ridges.
@export var extra_plateaus := false
## Lateral spacing of the Badlands. Set to 1 for the original width.
@export_range(0.75, 1.0, 0.05) var width_scale := 1.0

var _surface := ShaderMaterial.new()
var remnants := Terraforming.new()
var weathering_mask: NoiseTexture2D
var _stone: ArrayMesh
var _rocks := Rocks.new()
var _rock_material: ShaderMaterial


func region_at(position: Vector3) -> float:
	return (_height_sampler as Heights).badlands_weight(position.x, position.z)


func sample_tower_ground(point: Vector3) -> Vector4:
	# The short course has a single exposed sandstone shelf.
	var mineral: Vector3 = preload("res://scripts/world/badlands_indirect.gd").MINERALS[0]
	return Vector4(mineral.x, mineral.y, mineral.z, region_at(point))


func route_position(point: Vector3) -> Vector3:
	point.z *= width_scale
	return point


func _new_field() -> Heights:
	var field := Heights.new(world_seed)
	field.extra_plateaus = extra_plateaus
	field.width_scale = width_scale
	return field


func _worker_field() -> Heights:
	var field := _new_field()
	field.campaign_band = campaign_band
	return field


## Only called by the campaign. A window is expressed in the generator's
## local grid, already clipped to the columns owned by this stretch.
func stream_window(window: Rect2i) -> void:
	if _resident != window:
		_resident = window
		for key: Vector2i in _active_chunks.keys():
			if not window.has_point(key):
				var chunk: Node3D = _active_chunks[key]
				_active_chunks.erase(key)
				_remove_collision_pending_for_chunk(chunk)
				_retire_chunk(key, chunk)
		_request_cliff_window()
	_finalize_window()


func _finalize_window() -> void:
	if _defer_outer_strip(Engine.get_physics_frames(), get_tree().paused):
		return
	# A dense mesh upload can consume most of a frame by itself. Defer
	# distant collision work to the next frame, never the rider's own tile.
	var start := Time.get_ticks_usec()
	_finalize_meshes()
	if not _collision_pending.is_empty() and Time.get_ticks_usec() - start > _mesh_budget_us() \
			and not get_tree().paused and _only_distant_collisions(_world_to_chunk(_get_track_position())):
		return
	_finalize_collisions()


func _mesh_budget_us() -> int:
	return 3500


## At high frame rates the renderer often alternates between physics and
## render-only frames. Give a distant strip one chance to use a spare frame.
## Never wait on consecutive frames, during a seek, or for nearby ground.
func _defer_outer_strip(tick: int, paused: bool) -> bool:
	var spare := tick == _stream_tick
	var can_wait := _previous_frame_spare and not spare
	_previous_frame_spare = spare
	_stream_tick = tick
	if not can_wait or paused or (_mesh_ready_queue.is_empty() and _collision_pending.is_empty()):
		return false
	var center := _world_to_chunk(_get_track_position())
	for payload in _mesh_ready_queue:
		if center.distance_squared_to(payload.chunk_key) <= 2:
			return false
	return _only_distant_collisions(center)


func _only_distant_collisions(center: Vector2i) -> bool:
	for entry in _collision_pending:
		if not entry.has("key") or center.distance_squared_to(entry.key) <= 2:
			return false
	return true


func _prewarm_height_cache() -> void:
	_height_sampler = _new_field()
	super._prewarm_height_cache()


func _request_initial_chunks() -> void:
	_setup_ground_material()
	super._request_initial_chunks()
	_request_cliff_window()


func _setup_ground_material() -> void:
	_setup_surface(SURFACE)


func _setup_surface(shader: Shader) -> void:
	var sand := sand_material as StandardMaterial3D
	_surface.shader = shader
	DuneSurface.bind_sand(_surface, sand, world_seed)
	if not weathering_mask:
		weathering_mask = make_weathering_mask(world_seed, sand.albedo_texture)
	_surface.set_shader_parameter("weathering", weathering_mask)


static func make_weathering_mask(seed_value: int, grain: Texture2D) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value + 181
	noise.frequency = 0.044
	noise.fractal_octaves = 5
	var weathering := NoiseTexture2D.new()
	weathering.noise = noise
	weathering.width = grain.get_width()
	weathering.height = grain.get_height()
	weathering.generate_mipmaps = false
	weathering.seamless = true
	return weathering


func _request_cliff_window() -> void:
	for x in range(_resident.position.x, _resident.end.x):
		for z in range(_resident.position.y, _resident.end.y):
			_request_chunk(Vector2i(x, z))


func _chunk_chebyshev_distance(key: Vector2i, center: Vector2i) -> int:
	# A job may complete after its whole strip has left the live window.
	if campaign_band and not _resident.has_point(key):
		return UNLOAD_RADIUS + 1
	# Preserve normal near-first priority, including after a checkpoint jump.
	var distance := super._chunk_chebyshev_distance(key, center)
	return mini(distance, UNLOAD_RADIUS) if _resident.has_point(key) else distance


func _has_cliffs(key: Vector2i) -> bool:
	return BASIN.has_point(key)


func _new_scatter() -> Scatter:
	return Scatter.new()


func _scatter_formations(sampler: Heights, key: Vector2i, payload: Dictionary) -> void:
	payload.formations = _new_scatter().scatter(sampler, key, world_seed)


func _ground_color(sampler: Heights, point: Vector3) -> Color:
	var weight := sampler.badlands_weight(point.x, point.z)
	if campaign_band:
		weight *= campaign_band.influence(point.x)
	return Color(weight, 0.0, 0.0)


func _build_ground(sampler: Heights, key: Vector2i) -> Dictionary:
	return ChunkBuilder.build(sampler, key.x, key.y)


func _build_chunk_async(key: Vector2i) -> void:
	var sampler := _worker_field()
	var result := _build_ground(sampler, key)
	var arrays: Array = result.mesh_arrays
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	var payload := {"chunk_key": key, "mesh_arrays": arrays, "stones": [], "formations": {}}
	if campaign_band:
		var canyon := world_stretch.biome == Band.Spec.Biome.CANYONS
		payload.plume_points = ChunkBuilder.crest_points(result, 65.0 if canyon else INF)
	if _has_cliffs(key):
		for i in vertices.size():
			colors[i] = _ground_color(sampler, vertices[i])
		payload.stones = Talus.scatter(world_seed, key, vertices, colors)
		sampler.cliff_grids[key] = vertices
		# Hover probes can clear ordinary dunes. A near-vertical rock face can
		# rise faster than their floor correction, so collide with the actual mesh.
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var faces := PackedVector3Array()
		faces.resize(indices.size())
		for i in indices.size():
			faces[i] = vertices[indices[i]]
		payload.collision_faces = faces
		arrays[Mesh.ARRAY_COLOR] = colors
		_scatter_formations(sampler, key, payload)
	else:
		colors.fill(Color.BLACK)
		arrays[Mesh.ARRAY_COLOR] = colors
		payload.collision_faces = ChunkBuilder.collision_faces(result)
	_on_chunk_built.call_deferred(payload)


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if campaign_band and not payload.plume_points.is_empty():
		# Cached ledges leave the tree and come back without rebuilding.
		# Publish their crests in the campaign grid only while resident.
		var campaign := get_parent() as TerrainManager
		var key: Vector2i = payload.chunk_key
		key.x -= roundi(campaign_band.anchor_m / CHUNK_SIZE)
		var points: PackedVector3Array = transform * payload.plume_points
		chunk.tree_entered.connect(campaign.register_crests.bind(key, points))
		chunk.tree_exiting.connect(campaign.remove_crests.bind(key))
	if _has_cliffs(payload.chunk_key):
		(_height_sampler as Heights).cliff_grids[payload.chunk_key] = payload.get("height_grid", payload.mesh_arrays[Mesh.ARRAY_VERTEX])
	var ground := chunk.get_child(0) as MeshInstance3D
	ground.material_override = _surface
	if campaign_band:
		campaign_band.configure_ground(ground, payload.chunk_key.x)
		if payload.has("remnant"):
			var drift := remnants.attach(chunk, payload, _surface)
			if drift:
				campaign_band.configure_ground(drift, payload.chunk_key.x)
	# The fractured course supplies its own plates instead of formations.
	if payload.has("formations") and _rock_material == null:
		_rock_material = _make_rock_material()
	if not payload.stones.is_empty():
		if _stone == null:
			_stone = Talus.build_sandstone(_rock_material) if _rock_material else Talus.build_stone(_surface)
		chunk.add_child(Talus.instances(_stone, payload.stones))
	if payload.has("formations") and not payload.formations.is_empty():
		_add_formations(chunk, payload.formations, payload.collision_faces)
	return chunk


func _apply_sandstone(material: ShaderMaterial) -> void:
	material.set_shader_parameter("texels_per_metre", Density.WORLD)
	for channel: String in SANDSTONE_TILES:
		material.set_shader_parameter(channel, SANDSTONE_TILES[channel])


func _make_rock_material() -> ShaderMaterial:
	var sand := sand_material as StandardMaterial3D
	var material := ShaderMaterial.new()
	material.shader = SANDSTONE
	_apply_sandstone(_surface)
	_apply_sandstone(material)
	material.set_shader_parameter("sand", sand.albedo_texture)
	material.set_shader_parameter("sand_tint", _surface.get_shader_parameter("sand_tint"))
	return material


func _formation_distance(id: int) -> float:
	if id >= Rocks.RUBBLE and id < Rocks.FIN:
		return 345.0
	if id >= Rocks.BOULDER and id < Rocks.PILLAR:
		return 615.0
	return 1250.0


func _attach_formation(_chunk: Node3D, id: int, placements: Array[Transform3D],
		solid: PackedVector3Array, shadows: PackedVector3Array) -> void:
	for placement in placements:
		_rocks.append_geometry(id, placement, solid, shadows)


func _add_formations(chunk: Node3D, batches: Dictionary, collision_faces: PackedVector3Array) -> void:
	var solid := PackedVector3Array()
	var shadows := PackedVector3Array()
	for id: int in batches:
		var mesh := _rocks.mesh_for(id, _rock_material)
		var placements: Array[Transform3D] = []
		placements.assign(batches[id])
		var rocks := Talus.instances(mesh, placements)
		rocks.name = "Formation_%02d" % id
		rocks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rocks.visibility_range_end = _formation_distance(id)
		chunk.add_child(rocks)
		_attach_formation(chunk, id, placements, solid, shadows)
	if not solid.is_empty():
		collision_faces.append_array(solid)
	if shadows.is_empty():
		return
	# Submit one untextured silhouette per chunk per shadow cascade.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = shadows
	var silhouette := ArrayMesh.new()
	silhouette.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var shadow := MeshInstance3D.new()
	shadow.name = "RockShadows"
	shadow.mesh = silhouette
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	chunk.add_child(shadow)
