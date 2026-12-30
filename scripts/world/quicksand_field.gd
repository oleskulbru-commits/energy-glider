extends Node

const VORTEX := preload("res://shaders/quicksand.gdshader")
const CHUNK := ChunkBuilder.CHUNK_SIZE
const BASE_RADIUS := 24.0
const MAX_RADIUS := 60.0
## Farthest a sinkhole center may sit north or south of the westbound trail.
const LATERAL_LIMIT_M := 150.0


class Site:
	var center: Vector2
	var radius: float
	var travel_m: float

	func _init(pos: Vector2, size: float, roll: float) -> void:
		center = pos
		radius = size
		# A fixed roll per site prevents retries rerolling a shortcut.
		var weight := inverse_lerp(BASE_RADIUS, MAX_RADIUS, size)
		travel_m = roundf(lerpf(300.0, 600.0, pow(roll, lerpf(1.5, 0.5, weight))))

	func opening_radius() -> float:
		# Outer edge of the dark lip in quicksand.gdshader, before animated ripples.
		return 5.35 * radius / BASE_RADIUS

	func plunge_depth() -> float:
		return 8.0 * radius / BASE_RADIUS

	func catches(point: Vector2, aerial_entry: bool) -> bool:
		var reach := opening_radius() + (0.75 if aerial_entry else 0.0)
		return point.distance_squared_to(center) <= reach * reach

	func limit_path(start: Vector2, finish: Vector2) -> Vector2:
		var rim := radius + 1.0
		var from_center := start - center
		if from_center.length_squared() < rim * rim:
			var outward := from_center.normalized() if not from_center.is_zero_approx() else Vector2.RIGHT
			return center + outward * (rim + 0.01)
		var hit := Geometry2D.segment_intersects_circle(start, finish, center, rim)
		if hit < 0.0:
			return finish
		var edge := start.lerp(finish, hit)
		return center + (edge - center).normalized() * (rim + 0.01)


@onready var _terrain: TerrainManager = $"../TerrainManager"
var sites: Dictionary[Vector2i, Site] = {}
var wall_sites := {}
var _pool: ShaderMaterial
var ocean_extent := Vector2.ZERO
var ocean_growth := 0.0


func spread_ocean(value: float) -> void:
	ocean_growth = value
	_pool.set_shader_parameter("growth_time",value)


func start_ocean(center: Vector2, extent: Vector2) -> void:
	_pool_center = center
	_pool = ShaderMaterial.new()
	_pool.shader = VORTEX
	_pool.set_shader_parameter("center", center)
	_pool.set_shader_parameter("sand", _terrain.sand_material.albedo_texture)
	ocean_extent = extent
	_pool.set_shader_parameter("ocean", extent)
	_refresh_wall_sites()
var _pool_center := Vector2.ZERO
var _pool_half_length := 0.0
var _pool_radius := 0.0
var _pool_growth := Vector2.ZERO
var _pool_spacing := 0.0
var _previous := {}


func _ready() -> void:
	add_to_group("quicksand")
	process_physics_priority = 100
	sites = plan(_terrain)
	_terrain.preparing_chunk_visuals.connect(_prepare)
	_terrain.sand_mesh_ready.connect(_apply_wall_sites)


static func _radius(roll: int) -> float:
	# Diameters 48, 60, 72, 84, 96, 108, 120 m.
	var thresholds := [19, 36, 51, 65, 78, 90]
	for i in thresholds.size():
		if roll < thresholds[i]:
			return BASE_RADIUS + i * 6.0
	return MAX_RADIUS


static func plan(terrain: TerrainManager) -> Dictionary[Vector2i, Site]:
	# Build the entire run once. Only the associated meshes stream with the sand.
	var result: Dictionary[Vector2i, Site] = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([terrain.world_seed, "quicksand"])
	var towers := LevelRun.tower_x_offsets_from_origin()
	var column := floori(terrain.run_origin.x / CHUNK) - 2
	while column * CHUNK >= terrain.run_origin.x - LevelRun.journey_length_m():
		var radius := _radius(rng.randi_range(0, 99))
		var cell := CHUNK / (ChunkBuilder.verts_per_side_for_chunk(column) - 1)
		var margin := ceili((radius * 1.125) / cell) + 2
		var width := roundi(CHUNK / cell)
		var best := INF
		var candidate := Vector2.ZERO
		# Prefer broad, even ground so steep dunes don't obscure the throat.
		for trial in 5:
			var x := column * CHUNK + rng.randi_range(margin, width - margin) * cell
			var near_tower := false
			for tower_x in towers:
				if absf(x - terrain.run_origin.x - tower_x) < 120.0 + radius:
					near_tower = true
					break
			if near_tower:
				continue
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			# The replacement mesh must share the cutout's grid on both axes.
			var lateral := rng.randf_range(margin * cell, LATERAL_LIMIT_M)
			var z := side * minf(roundf(lateral / cell), floorf(LATERAL_LIMIT_M / cell)) * cell
			var h := terrain.sample_height(x, z)
			var score := 0.0
			for dir in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				score += absf(terrain.sample_height(x + dir.x * radius, z + dir.y * radius) - h)
			if score < best:
				best = score
				candidate = Vector2(x, z)
		if best < INF:
			result[Vector2i((candidate / CHUNK).floor())] = Site.new(candidate, radius, rng.randf())
			column -= rng.randi_range(4, 8)
		else:
			column -= 1
	return result


func add_wall_sites(course: Node, walls: Array, half_span: float) -> void:
	var ends: Array[Site] = []
	for wall in walls:
		for side in [-1, 1]:
			var center := Vector2(wall.position.x, side*(half_span+15.0))
			ends.append(Site.new(center, MAX_RADIUS, 0.5))
	wall_sites[course] = ends
	_refresh_wall_sites()


func clear_wall_sites(course: Node) -> void:
	if wall_sites.erase(course):
		_refresh_wall_sites()


func start_pillar_pool(center: Vector2, length_m: float, radius: float, spacing: float) -> void:
	_pool_spacing = spacing
	_pool_center = center
	_pool_half_length = length_m * 0.5
	_pool_radius = radius
	_pool_growth = Vector2.ZERO
	_pool = ShaderMaterial.new()
	_pool.shader = VORTEX
	_pool.set_shader_parameter("center", center)
	_pool.set_shader_parameter("pool_spacing", spacing)
	_pool.set_shader_parameter("sand", _terrain.sand_material.albedo_texture)
	_pool.set_shader_parameter("pool_half_length", _pool_half_length)
	_pool.set_shader_parameter("pool_radius", radius)
	_refresh_wall_sites()


func grow_pillar_pool(index: int, growth: float) -> void:
	if _pool != null and _pool_growth[index] != growth:
		_pool_growth[index] = growth
		_pool.set_shader_parameter("pool_growth", _pool_growth)


func clear_pillar_pool() -> void:
	if _pool == null:
		return
	_pool = null
	ocean_extent = Vector2.ZERO
	ocean_growth = 0.0
	_pool_growth = Vector2.ZERO
	_refresh_wall_sites()


func _refresh_wall_sites() -> void:
	var surfaces := _terrain.sand_surfaces()
	for key in surfaces:
		_apply_wall_sites(key, surfaces[key])


# End bowls can cross chunk boundaries and share a chunk. Keep the original
# collision surface for the glider, just like the ordinary quicksand patches.
func _apply_wall_sites(key: Vector2i, surface: MeshInstance3D) -> void:
	if surface.has_meta("before_wall_sites"):
		surface.mesh = surface.get_meta("before_wall_sites")
		surface.material_overlay = null
		surface.remove_meta("before_wall_sites")
	if surface.has_meta("pillar_pool"):
		surface.material_overlay = null
		surface.remove_meta("pillar_pool")
	if _pool != null:
		# Include the shader's soft fringe beyond the playable shoreline.
		var extent := Vector2(_pool_radius + 66.0 + _pool_spacing, _pool_half_length + _pool_radius + 66.0)
		if ocean_extent.x > 0:
			extent = ocean_extent + Vector2.ONE * 32.0
		if Rect2(_pool_center-extent, extent*2.0).intersects(Rect2(Vector2(key)*CHUNK, Vector2.ONE*CHUNK)):
			surface.material_overlay = _pool
			surface.set_meta("pillar_pool", true)
	var bounds := Rect2(Vector2(key)*CHUNK, Vector2.ONE*CHUNK).grow(MAX_RADIUS*1.125)
	var local: Array[Site] = []
	for ends in wall_sites.values():
		for site in ends:
			if bounds.has_point(site.center):
				local.append(site)
	if local.is_empty():
		return
	surface.set_meta("before_wall_sites", surface.mesh)
	var arrays := surface.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var scale_factor := MAX_RADIUS / BASE_RADIUS
	for i in vertices.size():
		var point := Vector2(vertices[i].x, vertices[i].z)
		var nearest := INF
		for site in local:
			nearest = minf(nearest, point.distance_squared_to(site.center))
		if nearest < pow(MAX_RADIUS*1.125, 2):
			vertices[i].y += _bowl_offset(sqrt(nearest)/scale_factor, scale_factor, local[0].plunge_depth())
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(vertices, arrays[Mesh.ARRAY_INDEX])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	surface.mesh = mesh
	for site in local:
		var whirl := _vortex_material(site)
		whirl.next_pass = surface.material_overlay
		surface.material_overlay = whirl


func site_at(point: Vector2) -> Site:
	if absf(point.y) > LATERAL_LIMIT_M + MAX_RADIUS:
		var closest: Site
		var distance := MAX_RADIUS*MAX_RADIUS + 0.001
		for ends in wall_sites.values():
			for site in ends:
				var d := point.distance_squared_to(site.center)
				if d < distance:
					closest = site
					distance = d
		if closest != null:
			return closest
	return sites.get(Vector2i((point / CHUNK).floor()))


func contains_point(pos: Vector3) -> bool:
	var point := Vector2(pos.x, pos.z)
	if ocean_extent.x > 0:
		var p := point - _pool_center
		var half := ocean_extent.x+23.0
		var sector := clampf(floorf((half-p.x)/(half*0.5)),0,3)
		var reach := smoothstep(0,3.5,8.0*ocean_growth-sector*1.47)
		if reach <= 0 or absf(p.y) > reach*(ocean_extent.y+25.0):
			return false
		var edge := maxf(absf(p.x)-ocean_extent.x,absf(p.y)-ocean_extent.y) - 7.0*sin(p.y*0.059+p.x*0.027)
		if edge <= 0 and _terrain.causeway:
			if _terrain.causeway.dune_height(pos.x,pos.z)>_terrain.natural_height(pos.x,pos.z):
				return false
			var deck: float = _terrain.causeway.height_at(pos.x,pos.z,pos.y)
			return deck == -INF or pos.y < deck-2.0
	for index in 2:
		if _pool_growth[index] <= 0.0:
			continue
		var p := point - _pool_center + Vector2.RIGHT * (_pool_spacing * index)
		if absf(p.x) < _pool_radius + 56.0 and absf(p.y) < _pool_half_length + _pool_radius + 56.0:
			# Same shoreline as quicksand.gdshader, independent of the animated ripples.
			var d := Vector2(p.x, maxf(absf(p.y)-_pool_half_length, 0.0)).length()
			var spread := 30.0 + 11.0*sin(p.y*0.059+p.x*0.027) + 7.0*sin(p.y*0.131-p.x*0.051) + 4.0*sin(p.x*0.113+p.y*0.23)
			if d <= _pool_radius + spread * _pool_growth[index]:
				return true
	var site := site_at(point)
	return site != null and point.distance_squared_to(site.center) <= site.radius * site.radius


func limit_enemy_path(start: Vector2, finish: Vector2) -> Vector2:
	var site := site_at(start)
	if site == null:
		site = site_at(finish)
	return site.limit_path(start, finish) if site else finish


func _physics_process(_delta: float) -> void:
	var nearby := {}
	for enemy in get_tree().get_nodes_in_group("swarm_pill"):
		if not enemy is CharacterBody3D or enemy.is_queued_for_deletion():
			continue
		var pos: Vector3 = enemy.global_position
		var point := Vector2(pos.x, pos.z)
		var id := enemy.get_instance_id()
		var start: Vector2 = _previous.get(id, point)
		var site := site_at(start)
		if site == null:
			continue
		var allowed := site.limit_path(start, point)
		if allowed != point:
			var height_delta := _terrain.sample_height(allowed.x, allowed.y) - _terrain.sample_height(point.x, point.y)
			enemy.global_position = Vector3(allowed.x, pos.y + height_delta, allowed.y)
			enemy.velocity = Vector3.ZERO
		nearby[id] = allowed
	_previous = nearby


func _prepare(key: Vector2i, arrays: Array, chunk: Node3D) -> void:
	var site: Site = sites.get(key)
	if site == null:
		return
	var scale_factor := site.radius / BASE_RADIUS
	var width := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var cell := CHUNK / (width - 1)
	var reach := ceili(site.radius * 1.125 / cell)
	var half_extent := reach * cell
	var origin := Vector2i(((site.center - Vector2(key) * CHUNK) / cell).round()) - Vector2i.ONE * reach
	# Cut whole grid cells only, after the collision faces have been baked.
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var outside := PackedInt32Array()
	for row in width - 1:
		var base := row * (width - 1) * 6
		var end := base + (width - 1) * 6
		if row >= origin.y and row < origin.y + reach * 2:
			outside.append_array(indices.slice(base, base + origin.x * 6))
			outside.append_array(indices.slice(base + (origin.x + reach * 2) * 6, end))
		else:
			outside.append_array(indices.slice(base, end))
	arrays[Mesh.ARRAY_INDEX] = outside
	var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var subdivisions := maxi(2, roundi(cell / (0.5 * scale_factor)))
	var count := reach * 2 * subdivisions + 1
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	var faces := PackedInt32Array()
	for z in count:
		for x in count:
			# Match the original triangle planes exactly along the outer seam.
			var grid := Vector2(origin) + Vector2(x, z) / subdivisions
			var f := grid - grid.floor()
			var a := int(grid.y) * width + int(grid.x)
			var point := Vector2(
				lerpf(source[a].x, source[a + 1].x, f.x),
				lerpf(source[a].z, source[a + width].z, f.y)
			)
			var offset := point - site.center
			var b := source[a + 1].y
			var c := source[a + width].y
			var h := b * f.x + c * f.y + source[a].y * (1.0 - f.x - f.y)
			if f.x + f.y > 1.0:
				h = b * (1.0 - f.y) + c * (1.0 - f.x) + source[a + width + 1].y * (f.x + f.y - 1.0)
			var r := offset.length() / scale_factor
			h += _bowl_offset(r, scale_factor, site.plunge_depth())
			vertices.append(Vector3(point.x, h, point.y))
			uv.append(point / ChunkBuilder.TEXTURE_UV_WORLD_SCALE)
			if x > 0 and z > 0:
				var i := z * count + x
				faces.append_array(PackedInt32Array([i-count-1, i-count, i-1, i-count, i, i-1]))

	var patch := []
	patch.resize(Mesh.ARRAY_MAX)
	patch[Mesh.ARRAY_VERTEX] = vertices
	patch[Mesh.ARRAY_TEX_UV] = uv
	patch[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(vertices, faces)
	patch[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, patch)
	var sand := MeshInstance3D.new()
	sand.name = "Quicksand"
	sand.mesh = mesh
	sand.material_override = _terrain.sand_material
	sand.material_overlay = _vortex_material(site)
	sand.set_meta("travel_m", site.travel_m)
	chunk.add_child(sand)
	_add_drifting_sand(sand, vertices, count, site, half_extent)


func _bowl_offset(r: float, scale_factor: float, depth: float) -> float:
	var h := -2.2 * scale_factor * (1.0 - smoothstep(3.0, 22.0, r))
	h -= depth * (1.0 - smoothstep(1.6, 4.6, r))
	return h + 0.48 * scale_factor * exp(-pow(absf(r - 20.0) / 2.5, 2.0)) * (1.0 - smoothstep(24, 27, r))


func _vortex_material(site: Site) -> ShaderMaterial:
	var whirl := ShaderMaterial.new()
	whirl.shader = VORTEX
	whirl.set_shader_parameter("center", site.center)
	whirl.set_shader_parameter("vortex_scale", site.radius / BASE_RADIUS)
	whirl.set_shader_parameter("sand", (_terrain.sand_material as StandardMaterial3D).albedo_texture)
	return whirl


func _add_drifting_sand(sand: MeshInstance3D, vertices: PackedVector3Array, count: int, site: Site, half_extent: float) -> void:
	var scale_factor := site.radius / BASE_RADIUS
	# The GPU samples the same bowl, so airborne sand follows the local dune.
	var heights := Image.create(count, count, false, Image.FORMAT_RF)
	var bounds := sand.mesh.get_aabb()
	for z in count:
		for x in count:
			heights.set_pixel(x, z, Color(vertices[z * count + x].y, 0, 0))
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/quicksand_drift.gdshader")
	material.set_shader_parameter("heights", ImageTexture.create_from_image(heights))
	material.set_shader_parameter("half_extent", half_extent)
	material.set_shader_parameter("center", site.center)
	material.set_shader_parameter("vortex_scale", scale_factor)
	var quad := QuadMesh.new()
	quad.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	batch.instance_count = roundi(480 * scale_factor)
	batch.custom_aabb = bounds.grow(4.0 * scale_factor)
	var drift := MultiMeshInstance3D.new()
	drift.multimesh = batch
	drift.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sand.add_child(drift)
