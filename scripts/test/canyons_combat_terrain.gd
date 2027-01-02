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
		var outside := maxf(x, exit_x - x)
		# Even the full 32 m warp leaves both ramps saturated here. Every
		# board normal and enemy footing probe in the interior takes this path.
		if outside <= -368.0:
			return 1.0
		var wash := _wash_weight(x, z)
		if outside >= FOOTHILL_START:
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
		var bank := (z - reach.outer_edge(-x, side)) * side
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
	_rocks = CliffRocks.new(BANKS.transfer)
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


func _skyline_extent(exit_x: int) -> Vector2i:
	var east := mini(1024, campaign_band.end_column * CHUNK_SIZE) if campaign_band else 1024
	var west := maxi(exit_x - 1024, campaign_band.first_column * CHUNK_SIZE) if campaign_band else exit_x - 1024
	return Vector2i(west, east)


## World X limits and half-width of the continuous wash, inside the rim skirt.
func horizon_bounds() -> Vector3:
	var extent := _skyline_extent(snappedi(int(plan.towers[-1].x), SKY_CELL))
	return Vector3(position.x + extent.x, position.x + extent.y, STRIP_HALF_WIDTH - 128)


func _build_skyline() -> void:
	# Use the same world-space lattice as the live meshes. For short
	# stretches stop both patches at a shared row, without overlapping.
	var field := _worker_field()
	var exit_x := snappedi(int(plan.towers[-1].x), SKY_CELL)
	var join := snappedi(exit_x / 2, SKY_CELL)
	var extent := _skyline_extent(exit_x)
	var entry := _skyline_patch(field, maxi(-MOUTH_LENGTH, join), extent.y)
	var departure := _skyline_patch(field, extent.x, mini(exit_x + MOUTH_LENGTH, join))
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
		var grade := plan.reach_at(-x).grade
		var height_offset := grade.lift(-x) if grade else 0.0
		for col in side:
			var z := float(col * SKY_CELL - half_width)
			var i := row * side + col
			var y := field.sample_height(x, z)
			vertices[i] = Vector3(x, y, z)
			var weight := field.badlands_weight(x, z)
			if campaign_band:
				weight *= campaign_band.influence(x)
			# The skyline has no gravel or scour masks. Carry the same bed
			# elevation across the near/far handoff in its green channel.
			colors[i] = Color(weight, height_offset / 64.0, 0.0)
	var indices := ChunkBuilder._build_indices(side, rows)
	_refine_spire_feet(field, side, rows, vertices, colors, indices)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(vertices, indices)
	var surfaces := [arrays]
	var bounds := Rect2(west_x, -half_width, east_x - west_x, 2 * half_width)
	var scatter := _new_scatter() as BankScatter
	var spires := scatter.spire_skyline(field as Field, bounds)
	if not spires.is_empty():
		surfaces.append(spires)
	return surfaces


# Sample the steep aprons on the shared 8 m lattice. Include one cell beyond
# the patch so both workers split exactly the same edges at a strip boundary.
func _refine_spire_feet(field: Heights, side: int, rows: int, vertices: PackedVector3Array,
		colors: PackedColorArray, indices: PackedInt32Array) -> void:
	var cells: Dictionary[Vector2i, bool] = {}
	var limit := Vector2i(rows - 1, side - 1)
	for reach in plan.reaches:
		if not reach is Plan.SpireRun:
			continue
		for stack: Vector4 in reach.pillars:
			# Rows run west (-X), columns south (+Z).
			var centre := Vector2(vertices[0].x + stack.x, stack.y - vertices[0].z)
			var extent := Vector2(1.0 / Plan.SpireRun.LONG_AXIS, 1.0) * (stack.z + 8.0)
			var lo := Vector2i(((centre - extent) / SKY_CELL).floor()).max(-Vector2i.ONE)
			var hi := Vector2i(((centre + extent) / SKY_CELL).floor()).min(limit)
			for row in range(lo.x, hi.x + 1):
				for col in range(lo.y, hi.y + 1):
					cells[Vector2i(row, col)] = true
	var cache: Dictionary[Vector2, int] = {}
	const NEIGHBOURS := [Vector2i.LEFT, Vector2i.DOWN, Vector2i.RIGHT, Vector2i.UP]
	for cell in cells:
		if not Rect2i(Vector2i.ZERO, limit).has_point(cell):
			continue
		var a := cell.x * side + cell.y
		var corners := [a, a + 1, a + side + 1, a + side]
		var mid := _sky_midpoint(field, vertices, colors, cache, a, a + side + 1)
		var ring := PackedInt32Array()
		for i in 4:
			ring.append(corners[i])
			if cells.has(cell + NEIGHBOURS[i]):
				ring.append(_sky_midpoint(field, vertices, colors, cache, corners[i], corners[(i + 1) % 4]))
		# Fan to the centre, keeping unsplit edges next to the coarse grid.
		var fan := PackedInt32Array()
		for i in ring.size():
			fan.append(ring[i - 1])
			fan.append(ring[i])
			fan.append(mid)
		var offset := (cell.x * limit.y + cell.y) * 6
		for i in 6:
			indices[offset + i] = fan[i]
		indices.append_array(fan.slice(6))


func _sky_midpoint(field: Heights, vertices: PackedVector3Array, colors: PackedColorArray,
		cache: Dictionary[Vector2, int], a: int, b: int) -> int:
	var p := (vertices[a] + vertices[b]) * 0.5
	var key := Vector2(p.x, p.z)
	if not cache.has(key):
		cache[key] = vertices.size()
		p.y = field.sample_height(p.x, p.z)
		vertices.append(p)
		colors.append(colors[a].lerp(colors[b], 0.5))
	return cache[key]


func _finish_skyline(entry: Array, departure: Array) -> void:
	if _skyline_task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_skyline_task)
	_skyline_task = -1
	_add_skyline("CanyonSkyline", entry)
	_add_skyline("CanyonExitSkyline", departure)


func _add_skyline(label: String, surfaces: Array) -> MeshInstance3D:
	if not _skyline_material:
		_skyline_material = _surface.duplicate()
		_skyline_material.set_shader_parameter("distant_headlands", true)
		if _indirect:
			_indirect.bind(_skyline_material)
			_shadows.bind(_skyline_material)
	var ridge := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	for arrays in surfaces:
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
	var surfaces := _skyline_patch(_worker_field(), west, east, STRIP_HALF_WIDTH)
	_finish_strip.call_deferred(id, surfaces)


func _finish_strip(id: int, surfaces: Array) -> void:
	if not _strip_jobs.has(id):
		return
	WorkerThreadPool.wait_for_task_completion(_strip_jobs[id])
	_strip_jobs.erase(id)
	if id >= _strip_range.x and id < _strip_range.y:
		_strips[id] = _add_skyline("CanyonRim_%d" % id, surfaces)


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


# Use the campaign's scheduling for the standalone course too. A cliff
# upload can take 2 ms before Jolt even starts cooking its first batch.
func _finalize_chunks() -> void:
	_finalize_window()


func _mesh_budget_us() -> int:
	return 1000


func _update_streaming() -> void:
	var window := _cliff_window()
	if _distant_dunes != null and _resident == window:
		_distant_dunes.follow(_get_track_position())
	else:
		_follow_skyline(window)
		super._update_streaming()
	if _distant_dunes:
		_distant_dunes.sync_mountain(_skyline_material)
		_distant_dunes._material.set_shader_parameter("canyon_bounds", horizon_bounds())


func _build_ground(sampler: Heights, key: Vector2i) -> Dictionary:
	var result := super._build_ground(sampler, key)
	# Interpolate each channel independently across the triangles. A single
	# nearest-line UV would stretch through the divider as the routes split.
	var arrays: Array = result.mesh_arrays
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var side := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var channels := PackedVector2Array()
	channels.resize(vertices.size())
	# Sand and stone use world-space projection, leaving UV free to encode
	# the local grade and the strength of a trail on the upper route.
	var profile := PackedVector2Array()
	profile.resize(vertices.size())
	for col in side:
		var west := -vertices[col].x
		var reach := plan.reach_at(west)
		var pair := reach.lines(west)
		var g := reach.grade
		var surface := Vector2.ZERO
		var abutment := false
		if g:
			surface.x = g.lift(west)
			if g.bridge:
				pair.y = g.bridge.upper_z(west)
				surface.y = smoothstep(1.0, g.bridge.SHOULDER, absf(pair.y - pair.x))
				abutment = absf(west - g.bridge.west) < g.bridge.HALF_SPAN + 12.0
			elif g.ledge_side != 0.0:
				pair.y += g.ledge_offset(west)
				surface.y = smoothstep(g.run_up - 72.0, g.run_up, west) * (1.0 - smoothstep(g.lip, g.lip + 34.0, west))
		for row in side:
			var i := row * side + col
			channels[i] = pair
			profile[i] = surface
			# On the flush part of an abutment, the last triangle of the
			# steep bank must not tilt the shading of the level deck.
			if abutment:
				var p := vertices[i]
				var level := 1.0 - smoothstep(0.35, 1.2, absf(p.y - g.bridge.DECK))
				level *= 1.0 - smoothstep(g.bridge.HALF_DECK, g.bridge.HALF_DECK + 7.0, absf(p.z - pair.y))
				normals[i] = normals[i].lerp(Vector3.UP, level).normalized()
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = profile
	arrays[Mesh.ARRAY_TEX_UV2] = channels
	return result
