extends Node

const VORTEX := preload("res://shaders/quicksand.gdshader")
const CHUNK := ChunkBuilder.CHUNK_SIZE
const BASE_RADIUS := 24.0
const MAX_RADIUS := 60.0
## West of home, inside the opening stretch, so a sinkhole is reachable from spawn.
const STARTER_WEST_M := 160.0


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
		return 4.0 * radius / BASE_RADIUS

	func catches(point: Vector2, speed: float, aerial_entry: bool) -> bool:
		if not aerial_entry and speed >= 5.0:
			return false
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
var _previous := {}


func _ready() -> void:
	add_to_group("quicksand")
	process_physics_priority = 100
	sites = plan(_terrain)
	_terrain.preparing_chunk_visuals.connect(_prepare)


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
			var z := side * rng.randi_range(margin, floori(125.0 / cell)) * cell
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
	var starter := _starter_site(terrain)
	result[Vector2i((starter.center / CHUNK).floor())] = starter
	return result


static func _starter_site(terrain: TerrainManager) -> Site:
	# Largest bowl, set against the trail in the chunk just west of home.
	# The mesh is cut into one chunk, and the trail sits on that chunk's seam.
	var radius := MAX_RADIUS
	var chunk_x := floori((terrain.run_origin.x - STARTER_WEST_M) / CHUNK)
	var verts := ChunkBuilder.verts_per_side_for_chunk(chunk_x)
	var cell := CHUNK / (verts - 1)
	var reach := ceili(radius * 1.125 / cell)
	var inset := reach + 1
	var key_y := floori(terrain.run_origin.y / CHUNK)
	var x := float(chunk_x) * CHUNK + inset * cell
	var x_end := float(chunk_x) * CHUNK + float(verts - 1 - inset) * cell
	var z := float(key_y) * CHUNK + inset * cell
	var best := INF
	var candidate := Vector2(clampf(terrain.run_origin.x - STARTER_WEST_M, x, x_end), z)
	var step := x
	while step <= x_end:
		var height := terrain.sample_height(step, z)
		var score := 0.0
		for dir in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			score += absf(terrain.sample_height(step + dir.x * radius, z + dir.y * radius) - height)
		if score < best:
			best = score
			candidate = Vector2(step, z)
		step += cell * 8.0
	return Site.new(candidate, radius, 0.35)


func site_at(point: Vector2) -> Site:
	return sites.get(Vector2i((point / CHUNK).floor()))


func contains_point(pos: Vector3) -> bool:
	var point := Vector2(pos.x, pos.z)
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
			var offset := Vector2(x, z) * (cell / subdivisions) - Vector2.ONE * half_extent
			var point := site.center + offset
			# Match the original triangle planes exactly along the outer seam.
			var grid := Vector2(origin) + Vector2(x, z) / subdivisions
			var f := grid - grid.floor()
			var a := int(grid.y) * width + int(grid.x)
			var b := source[a + 1].y
			var c := source[a + width].y
			var h := b * f.x + c * f.y + source[a].y * (1.0 - f.x - f.y)
			if f.x + f.y > 1.0:
				h = b * (1.0 - f.y) + c * (1.0 - f.x) + source[a + width + 1].y * (f.x + f.y - 1.0)
			var r := offset.length() / scale_factor
			h -= 2.2 * scale_factor * (1.0 - smoothstep(3.0, 22.0, r))
			h -= 8.0 * scale_factor * (1.0 - smoothstep(1.6, 4.6, r))
			h += 0.48 * scale_factor * exp(-pow(absf(r - 20.0) / 2.5, 2.0)) * (1.0 - smoothstep(24, 27, r))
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
	var whirl := ShaderMaterial.new()
	whirl.shader = VORTEX
	whirl.set_shader_parameter("center", site.center)
	whirl.set_shader_parameter("vortex_scale", scale_factor)
	whirl.set_shader_parameter("sand", (_terrain.sand_material as StandardMaterial3D).albedo_texture)
	sand.material_overlay = whirl
	sand.set_meta("travel_m", site.travel_m)
	chunk.add_child(sand)
	_add_drifting_sand(sand, vertices, count, site, half_extent)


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
