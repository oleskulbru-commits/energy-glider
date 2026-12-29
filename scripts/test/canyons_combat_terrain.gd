extends "res://scripts/test/canyons_terrain.gd"

## The glider, workers, and spawner all read the same seeded riverbed.
## Each worker keeps its own noise and triangle cache.
const TOWER_COUNT := 8
const Headlands := preload("res://scripts/test/canyons_headlands.gd")
const FOOTHILL_START := Headlands.EAST
const SKY_CELL := 16
const MOUTH_LENGTH := 1536
const STRIP_LENGTH := 1024
const STRIP_HALF_WIDTH := 640
const SKY_REACH := 2816 # Beyond the shader fade and one streaming step.
var _skyline_task := -1
var _skyline_material: ShaderMaterial
var _strips: Dictionary[int, MeshInstance3D] = {}
var _strip_jobs: Dictionary[int, int] = {}
var _strip_range := Vector2i.ZERO


class CourseField extends Field:
	var course: Plan
	var entry_drop: float
	var exit_x: float

	func _init(seed_value: int, layout: Plan) -> void:
		super(seed_value)
		course = layout
		exit_x = course.towers[-1].x
		entry_drop = clampf(_dunes.sample_height(0, 0) - 8.0, 38.0, 78.0)

	func plan_at(_z: float) -> Plan:
		return course

	func _wash_weight(x: float, z: float) -> float:
		var west := -x + 32.0 * _warp_noise.get_noise_2d(x, z) * smoothstep(0.0, 120.0, -x)
		return smoothstep(0.0, 330.0, west) * (1.0 - smoothstep(320.0, 590.0, west + exit_x))

	func badlands_weight(x: float, z: float) -> float:
		# Expose stone and use the live triangle grid on both headlands.
		# Keep the approach sand clear of the sandstone and gravel masks.
		var wash := _wash_weight(x, z)
		var outside := maxf(x, exit_x - x)
		if outside <= -368.0 or outside >= FOOTHILL_START:
			return wash
		var toe := Headlands.EXIT_LIMIT if x < exit_x else 748.0
		var exposure := smoothstep(50.0, 132.0, absf(z)) * smoothstep(toe, 290.0, outside)
		return maxf(wash, exposure)

	func _terrain_height(x: float, z: float) -> float:
		var outside := exit_x - x
		if outside >= Headlands.EXIT_LIMIT:
			return _dunes.sample_height(x, _wash_z(z))
		if x <= Headlands.WEST and outside <= Headlands.EXIT_INNER:
			return super._terrain_height(x, z)
		if x >= FOOTHILL_START:
			return _approach_sand(x, z)

		# Only the outer banks can rise. Leave both lines, the divider and
		# the tower pads under the original course's control.
		var reach := course.reach_at(-x)
		var lines := reach.lines(-x)
		var side := signf(z - (lines.x + lines.y) * 0.5)
		var bank := minf((z - lines.x) * side - reach.half_width(-x),
				(z - lines.y) * side - reach.cut_half_width(-x))
		# Replace the high interior relief with sand under the outer terraces.
		# Otherwise a debris fan can inherit a full cliff's worth of height.
		var wash := _wash_weight(x, z)
		if outside > -320.0:
			wash *= 1.0 - smoothstep(-320.0, -120.0, outside) * smoothstep(4.0, 46.0, bank)
		var y := _approach_sand(x, z) if x > 0.0 else _wash_height(x, z, wash)
		# Ease the last bank into a widening mouth. The arena's scalloped
		# edge ends behind the rider instead of repeating out into the dunes.
		if outside > 220.0:
			var opening := 82.0 + 110.0 * smoothstep(330.0, 865.0, outside)
			bank = lerpf(bank, absf(z) - opening, smoothstep(220.0, 385.0, outside))
		if bank <= 4.0:
			return y
		var bed := _shelf.get_noise_2d(x * 0.46, z * 0.44)
		var grain := _erosion.get_noise_2d(x, z)
		# On very short visits the two profiles overlap. Blend across the
		# interior only, preserving the separate outward-facing silhouettes.
		var mix_exit := smoothstep(-160.0, 160.0, outside - x)
		var entry := y
		if mix_exit < 1.0:
			entry = Headlands.elevation(x, z * side, side > 0.0, bank, y, bed, grain)
		if mix_exit <= 0.0:
			return entry
		var exit := Headlands.elevation(outside, z * side, side > 0.0, bank, y, bed, grain, true)
		return lerpf(entry, exit, mix_exit)

	func _approach_sand(x: float, z: float) -> float:
		var y := _dunes.sample_height(x, _wash_z(z))
		if x >= 880.0:
			return y
		# Carry the sand up to the crest over a longer slope. The old final
		# dune forced the glider down to its minimum climb speed.
		var apron := smoothstep(0.0, 100.0, x) * smoothstep(880.0, 550.0, x)
		apron *= smoothstep(168.0, 36.0, absf(z))
		var grade := 8.0 + entry_drop * smoothstep(830.0, 40.0, x)
		grade += 5.0 * smoothstep(256.0, 75.0, x)
		grade += 2.6 * sin(x * 0.024 + _shelf.get_noise_2d(x, z))
		return lerpf(y, grade, 0.90 * apron * smoothstep(40.0, 8.0, y - grade))

	func _entry_floor(west: float, dune: float, floor_y: float, weight: float, wash: float, _sight: float) -> float:
		if west <= 0.0:
			return dune
		if west >= 330.0:
			return lerpf(dune, floor_y, weight)
		# Grade the entire mouth before the earliest possible fork. A convex
		# descent keeps both channels visible past the old dune crest.
		var downhill := entry_drop * pow(maxf(0.0, 1.0 - west / 330.0), 1.5)
		var grade := maxf(wash, weight) * smoothstep(0.0, 80.0, west)
		return lerpf(dune, floor_y + downhill, grade)


func _prewarm_height_cache() -> void:
	_rocks = CliffRocks.new()
	var offsets := LevelRun.tower_x_offsets_from_origin().slice(0, TOWER_COUNT)
	plan = Plan.new(world_seed, width_scale, 0, offsets)
	_height_sampler = _new_field()
	_resident = Rect2i()


func _new_field() -> Heights:
	return CourseField.new(world_seed, plan)


func _request_initial_chunks() -> void:
	# The director positions the glider before the first streaming update.
	_setup_ground_material()
	_skyline_task = WorkerThreadPool.add_task(_build_skyline)
	if campaign_band:
		# The shared rock kit builds these on first use. A single pillar
		# can take a full frame to model. Canyon bridges replace the arch.
		_rock_material = _make_rock_material()
		for id in range(Rocks.OUTCROP, Rocks.ARCH):
			_rocks.mesh_for(id, _rock_material)


func _build_skyline() -> void:
	# Use the same world-space lattice as the live meshes. For short
	# stretches stop both patches at a shared row, without overlapping.
	var field := _worker_field()
	var exit_x := snappedi(int(plan.towers[-1].x), 16)
	var join := snappedi(exit_x / 2, 16)
	var east := mini(1024, campaign_band.end_column * CHUNK_SIZE) if campaign_band else 1024
	var west := maxi(exit_x - 1024, campaign_band.first_column * CHUNK_SIZE) if campaign_band else exit_x - 1024
	var entry := _skyline_patch(field, maxi(-MOUTH_LENGTH, join), east)
	var departure := _skyline_patch(field, west, mini(exit_x + MOUTH_LENGTH, join))
	_finish_skyline.call_deferred(entry, departure)


func _skyline_patch(field: Heights, west_x: int, east_x: int, half_width := 1280) -> Array:
	var side := 2 * half_width / SKY_CELL + 1
	var rows := (east_x - west_x) / SKY_CELL + 1
	assert(rows > 1 and rows <= side)
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	vertices.resize(side * rows)
	colors.resize(side * rows)
	for row in rows:
		var x := float(east_x - row * SKY_CELL)
		for col in side:
			var z := float(col * SKY_CELL - half_width)
			var i := row * side + col
			var y := field.sample_height(x, z)
			vertices[i] = Vector3(x, y, z)
			var weight := field.badlands_weight(x, z)
			if campaign_band:
				weight *= campaign_band.influence(x)
			colors[i] = Color(weight, 0.0, 0.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var indices := ChunkBuilder._build_indices(side)
	indices.resize((rows - 1) * (side - 1) * 6)
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(vertices, indices)
	return arrays


func _finish_skyline(entry: Array, departure: Array) -> void:
	if _skyline_task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_skyline_task)
	_skyline_task = -1
	_add_skyline("CanyonSkyline", entry)
	_add_skyline("CanyonExitSkyline", departure)


func _add_skyline(label: String, arrays: Array) -> MeshInstance3D:
	if not _skyline_material:
		_skyline_material = _surface.duplicate()
		_skyline_material.set_shader_parameter("distant_headlands", true)
	var ridge := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	ridge.name = label
	ridge.mesh = mesh
	ridge.material_override = _skyline_material
	ridge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ridge.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	ridge.visibility_range_end = 4600.0
	add_child(ridge)
	return ridge


# A thin, visual-only continuation between the two permanent headlands.
# Keep the same world lattice at either end. Only schedule work when the
# playable window moves, even on the longest generated routes.
func _follow_skyline(window: Rect2i) -> void:
	var west := snappedi(int(plan.towers[-1].x), SKY_CELL) + MOUTH_LENGTH
	var count := maxi(0, ceili(float(-MOUTH_LENGTH - west) / STRIP_LENGTH))
	var span := Vector2i.ZERO
	if window.has_area() and count > 0:
		var along := -_get_track_position().x - MOUTH_LENGTH
		span.x = clampi(floori((along - SKY_REACH) / STRIP_LENGTH), 0, count)
		span.y = clampi(ceili((along + SKY_REACH) / STRIP_LENGTH), 0, count)
	if span == _strip_range:
		return
	_strip_range = span
	for id in _strips.keys():
		if id < span.x or id >= span.y:
			_strips[id].queue_free()
			_strips.erase(id)
	for id in range(span.x, span.y):
		if _strips.has(id) or _strip_jobs.has(id):
			continue
		var east := -MOUTH_LENGTH - id * STRIP_LENGTH
		_strip_jobs[id] = WorkerThreadPool.add_task(
				_build_strip.bind(id, maxi(west, east - STRIP_LENGTH), east))


func _build_strip(id: int, west: int, east: int) -> void:
	var arrays := _skyline_patch(_worker_field(), west, east, STRIP_HALF_WIDTH)
	_finish_strip.call_deferred(id, arrays)


func _finish_strip(id: int, arrays: Array) -> void:
	if not _strip_jobs.has(id):
		return
	WorkerThreadPool.wait_for_task_completion(_strip_jobs[id])
	_strip_jobs.erase(id)
	if id >= _strip_range.x and id < _strip_range.y:
		_strips[id] = _add_skyline("CanyonRim_%d" % id, arrays)


func course_ready() -> bool:
	return _skyline_task < 0 and _strip_jobs.is_empty() and super.course_ready()


func _exit_tree() -> void:
	for job in _strip_jobs.values():
		WorkerThreadPool.wait_for_task_completion(job)
	_strip_jobs.clear()
	if _skyline_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_skyline_task)
		_skyline_task = -1
	super._exit_tree()


func _has_cliffs(key: Vector2i) -> bool:
	return key.x * CHUNK_SIZE < FOOTHILL_START and key.x * CHUNK_SIZE > plan.towers[-1].x - Headlands.EXIT_LIMIT - CHUNK_SIZE


func _cliff_window() -> Rect2i:
	# The standalone survey compares the full 1.12 km approach with the
	# playable grid. The campaign only needs collision in the near field.
	if not campaign_band:
		return Rect2i(_world_to_chunk(_get_track_position()) - Vector2i(4, 3), Vector2i(7, 7))
	return Rect2i(_world_to_chunk(_get_track_position()) - Vector2i(2, 2), Vector2i(5, 5))


func stream_window(window: Rect2i) -> void:
	var near := Rect2i()
	if window.has_area():
		# The campaign has already buffered the lateral row. Only the columns
		# may be clipped at biome boundaries, so retain the true local X.
		near = _cliff_window()
		near.position.y = window.get_center().y - near.size.y / 2
		near = window.intersection(near)
	if near != _resident:
		_follow_skyline(near)
	if near.has_area() and plan.region_edges.x > 0.0:
		var camera := get_viewport().get_camera_3d()
		var eye := to_local(camera.global_position) if camera else _get_track_position()
		var snapped_eye := Vector2(eye.x, eye.z).snappedf(32.0)
		if snapped_eye != _wall_eye:
			_wall_eye = snapped_eye
			_refresh_walls()
	super(near)


func _update_streaming() -> void:
	var window := _cliff_window()
	if _distant_dunes != null and _resident == window:
		_distant_dunes.follow(_get_track_position())
		return
	_follow_skyline(window)
	super._update_streaming()


func _build_ground(sampler: Heights, key: Vector2i) -> Dictionary:
	var result := super._build_ground(sampler, key)
	# Interpolate each channel independently across the triangles. A single
	# nearest-line UV would stretch through the divider as the routes split.
	var arrays: Array = result.mesh_arrays
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var side := ChunkBuilder.verts_per_side_for_chunk(key.x)
	# Ground shading uses world coordinates. Store the matching coarse
	# triangle height in its spare UV so the shader can join the two grids
	# without sampling terrain again or changing the physical surface.
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var stride := (side - 1) / (int(CHUNK_SIZE) / SKY_CELL)
	var channels := PackedVector2Array()
	channels.resize(vertices.size())
	for col in side:
		var west := -vertices[col].x
		var pair := plan.reach_at(west).lines(west)
		var x0 := mini(col - col % stride, side - 1 - stride)
		var u := float(col - x0) / stride
		for row in side:
			var index := row * side + col
			channels[index] = pair
			var z0 := mini(row - row % stride, side - 1 - stride)
			var v := float(row - z0) / stride
			# Skyline rows run west and columns run south. The shared
			# diagonal connects the low X/Z corner to the high X/Z corner.
			var a := z0 * side + x0
			var d := a + stride * (side + 1)
			var corner := a + (stride if u > v else stride * side)
			var y := vertices[a].y * (1.0 - maxf(u, v)) + vertices[d].y * minf(u, v)
			uvs[index] = Vector2(y + vertices[corner].y * absf(u - v), 0.0)
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = channels
	# At the campaign's two changes in mesh density, join both sides
	# on their common 8 m lattice. A small crack here can span a cliff.
	for direction: int in [-1, 1]:
		if ChunkBuilder.verts_per_side_for_chunk(key.x + direction) == side:
			continue
		var col := 0 if direction < 0 else side - 1
		var step := (side - 1) / (ChunkBuilder.COLLISION_VERTS_PER_SIDE - 1)
		for row in range(0, side - 1, step):
			var first := row * side + col
			for j in range(1, step):
				vertices[first + j * side] = vertices[first].lerp(vertices[first + step * side], float(j) / step)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(vertices, arrays[Mesh.ARRAY_INDEX])
	return result
