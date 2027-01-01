class_name ChunkBuilder
extends RefCounted

const CHUNK_SIZE := 256.0
## Mesh UV divisor. World-triplanar sand is independent of these UVs.
const TEXTURE_UV_WORLD_SCALE := 8.0
## Near home (~4 m spacing). Farther west uses denser grids so mesh tracks sharp dunes.
const RENDER_VERTS_NEAR := 65
const RENDER_VERTS_MID := 97
const RENDER_VERTS_FAR := 129
const RENDER_VERTS_PER_SIDE := RENDER_VERTS_NEAR
const CRESTS_PER_SIDE := 2
## Fixed physics grid — independent of render LOD.
const COLLISION_VERTS_PER_SIDE := 33
const SHARED_STEP := CHUNK_SIZE / (COLLISION_VERTS_PER_SIDE - 1)
const SUN_DIRECTION := Vector3(0.485, 0.824, 0.291)

## Absolute west distance for density (not % of full run — MEDIUM profiles arrive early).
const DENSE_MID_WEST_M := 5000.0
## FAR density before tower 7 (~11.5 km) so sharp mid-run dunes mesh cleanly.
const DENSE_FAR_WEST_M := 9000.0

static var _collision_indices := _build_indices(COLLISION_VERTS_PER_SIDE)


## Vertex density by absolute westbound distance.
static func verts_per_side_for_chunk(chunk_x: int) -> int:
	var center_x := (float(chunk_x) + 0.5) * CHUNK_SIZE
	var west_m := maxf(-center_x, 0.0)
	if west_m < DENSE_MID_WEST_M:
		return RENDER_VERTS_NEAR
	if west_m < DENSE_FAR_WEST_M:
		return RENDER_VERTS_MID
	return RENDER_VERTS_FAR


## Density changes only along X, with at most one change per tile.
## Return the local vertex column shared with the other resolution.
static func stitch_column(chunk_x: int) -> int:
	var side := verts_per_side_for_chunk(chunk_x)
	if verts_per_side_for_chunk(chunk_x - 1) != side:
		return 0
	if verts_per_side_for_chunk(chunk_x + 1) != side:
		return side - 1
	return -1


static func build(
	height_sampler: DuneHeight,
	chunk_x: int,
	chunk_z: int
) -> Dictionary:
	var verts := verts_per_side_for_chunk(chunk_x)
	var render_data := _build_mesh(height_sampler, chunk_x, chunk_z, verts, stitch_column(chunk_x))
	return {
		"mesh_arrays": render_data.mesh_arrays,
		"world_origin_x": float(chunk_x) * CHUNK_SIZE,
		"world_origin_z": float(chunk_z) * CHUNK_SIZE,
		"min_height": render_data.min_height,
		"verts_per_side": verts,
	}


## Pick one exposed ridge per quadrant on the worker. Every render density
## contains this 8 m lattice, so the points lie exactly on the rendered sand.
static func crest_points(render: Dictionary, ceiling := INF, brine := PackedVector2Array()) -> PackedVector3Array:
	var vertices: PackedVector3Array = render.mesh_arrays[Mesh.ARRAY_VERTEX]
	var width: int = render.verts_per_side
	var stride := (width - 1) / (COLLISION_VERTS_PER_SIDE - 1)
	var sector := (COLLISION_VERTS_PER_SIDE - 1) / CRESTS_PER_SIDE
	var points := PackedVector3Array()
	for row in CRESTS_PER_SIDE:
		for col in CRESTS_PER_SIDE:
			var best := -1
			var best_drop := 0.05
			for z in range(row * sector + 2, (row + 1) * sector - 1):
				for x in range(col * sector + 2, (col + 1) * sector - 1):
					var i := (z * width + x) * stride
					# Keep the wind along the canyon floor and off standing water.
					if vertices[i].y > ceiling or (not brine.is_empty() and brine[i].x >= 0.38):
						continue
					# A ridge falls away on both sides along at least one axis.
					var shoulder_x := maxf(vertices[i - 2 * stride].y, vertices[i + 2 * stride].y)
					var shoulder_z := maxf(vertices[i - 2 * stride * width].y, vertices[i + 2 * stride * width].y)
					var drop := vertices[i].y - minf(shoulder_x, shoulder_z)
					if drop > best_drop:
						best = i
						best_drop = drop
			if best >= 0:
				points.append(vertices[best])
	return points


## Every render grid contains the 33 x 33 collision grid exactly. Extract its
## triangles on the worker, avoiding another height pass and a GPU readback.
static func collision_faces(render: Dictionary) -> PackedVector3Array:
	var width: int = render.verts_per_side
	var vertices: PackedVector3Array = render.mesh_arrays[Mesh.ARRAY_VERTEX]
	const CELLS := COLLISION_VERTS_PER_SIDE - 1
	assert((width - 1) % CELLS == 0)
	var stride := (width - 1) / CELLS
	# Match the vertex snapping performed by Mesh.create_trimesh_shape().
	const SNAP := Vector3.ONE * 0.0001
	var grid := PackedVector3Array()
	grid.resize(COLLISION_VERTS_PER_SIDE * COLLISION_VERTS_PER_SIDE)
	for z in COLLISION_VERTS_PER_SIDE:
		for x in COLLISION_VERTS_PER_SIDE:
			grid[z * COLLISION_VERTS_PER_SIDE + x] = vertices[(z * width + x) * stride].snapped(SNAP)
	var faces := PackedVector3Array()
	faces.resize(_collision_indices.size())
	for i in faces.size():
		faces[i] = grid[_collision_indices[i]]
	return faces


## Independent coarse grid when no render mesh is available.
static func build_collision(
	height_sampler: DuneHeight,
	chunk_x: int,
	chunk_z: int
) -> Dictionary:
	var verts := COLLISION_VERTS_PER_SIDE
	var collision_data := _build_collision_surface(height_sampler, chunk_x, chunk_z, verts)
	return {
		"mesh_arrays": collision_data.mesh_arrays,
		"verts_per_side": verts,
	}


static func _build_collision_surface(
	height_sampler: DuneHeight,
	chunk_x: int,
	chunk_z: int,
	verts_per_side: int
) -> Dictionary:
	var x0 := float(chunk_x) * CHUNK_SIZE
	var z0 := float(chunk_z) * CHUNK_SIZE
	var step := CHUNK_SIZE / float(verts_per_side - 1)

	var vertex_count := verts_per_side * verts_per_side
	var vertices := PackedVector3Array()
	vertices.resize(vertex_count)

	for iz in verts_per_side:
		for ix in verts_per_side:
			var index := iz * verts_per_side + ix
			var world_x := x0 + float(ix) * step
			var world_z := z0 + float(iz) * step
			var height := height_sampler.sample_height(world_x, world_z)
			vertices[index] = Vector3(world_x, height, world_z)

	var indices := _build_indices(verts_per_side)
	var normals := _compute_normals_from_indices(vertices, indices)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices

	return {"mesh_arrays": arrays}


static func _build_mesh(
	height_sampler: DuneHeight,
	chunk_x: int,
	chunk_z: int,
	verts_per_side: int,
	edge: int = -1
) -> Dictionary:
	var x0 := float(chunk_x) * CHUNK_SIZE
	var z0 := float(chunk_z) * CHUNK_SIZE
	var step := CHUNK_SIZE / float(verts_per_side - 1)

	var vertex_count := verts_per_side * verts_per_side
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	vertices.resize(vertex_count)
	uvs.resize(vertex_count)

	var min_height := INF
	var max_height := -INF

	for iz in verts_per_side:
		for ix in verts_per_side:
			var index := iz * verts_per_side + ix
			var world_x := x0 + float(ix) * step
			var world_z := z0 + float(iz) * step
			var height := height_sampler.sample_height(world_x, world_z)
			min_height = minf(min_height, height)
			max_height = maxf(max_height, height)
			vertices[index] = Vector3(world_x, height, world_z)
			uvs[index] = Vector2(world_x / TEXTURE_UV_WORLD_SCALE, world_z / TEXTURE_UV_WORLD_SCALE)

	var indices := _build_indices(verts_per_side)
	var normals := prepare_ground(height_sampler, vertices, indices, verts_per_side, edge)
	var colors := _compute_slope_colors(normals, vertices, min_height, max_height)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	return {
		"mesh_arrays": arrays,
		"min_height": min_height,
	}


## Join the two grids before deriving normals, cliff contacts or collision.
## Every density contains the same 8 m samples. Keep those anchors fixed
## and put intermediate vertices on the straight segments between them.
static func prepare_ground(
	sampler: DuneHeight,
	vertices: PackedVector3Array,
	indices: PackedInt32Array,
	side: int,
	edge: int
) -> PackedVector3Array:
	var stride := (side - 1) / (COLLISION_VERTS_PER_SIDE - 1)
	if edge >= 0:
		for row in range(0, side - 1, stride):
			var first := row * side + edge
			var last := first + stride * side
			for j in range(1, stride):
				var index := first + j * side
				var t := (vertices[index].z - vertices[first].z) / SHARED_STEP
				vertices[index].y = lerpf(vertices[first].y, vertices[last].y, t)
	var normals := _compute_normals_from_indices(vertices, indices)
	const SPACING := CHUNK_SIZE / (RENDER_VERTS_FAR - 1)
	var step := CHUNK_SIZE / (side - 1)
	# Both workers can sample a centred slope without loading the neighbour.
	# Along a stitched edge interpolate lighting from the same anchors too.
	for col: int in [0, side - 1]:
		var interval := stride if col == edge else 1
		for row in range(0, side, interval):
			var i := row * side + col
			var point := vertices[i]
			normals[i] = sampler.sample_normal(point.x, point.z, SPACING)
			if interval > 1 and row > 0:
				var start := i - interval * side
				for j in range(1, interval):
					var k := start + j * side
					var t := (vertices[k].z - vertices[start].z) / SHARED_STEP
					normals[k] = normals[start].lerp(normals[i], t).normalized()
	# Neighbouring rows always have the same grid. Reuse three of the
	# four heights and round the outside samples to mesh precision too.
	for i in range(1, side - 1):
		var j := side * (side - 1) + i
		var x := vertices[0].x + i * step
		var outside := Vector2(sampler.sample_height(x, vertices[i].z - step),
				sampler.sample_height(x, vertices[j].z + step))
		normals[i] = Vector3(vertices[i - 1].y - vertices[i + 1].y, 2.0 * step,
				outside.x - vertices[i + side].y).normalized()
		normals[j] = Vector3(vertices[j - 1].y - vertices[j + 1].y, 2.0 * step,
				vertices[j - side].y - outside.y).normalized()
	return normals


static func _compute_normals_from_indices(
	vertices: PackedVector3Array,
	indices: PackedInt32Array
) -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.ZERO)

	for i in range(0, indices.size(), 3):
		var a: int = indices[i]
		var b: int = indices[i + 1]
		var c: int = indices[i + 2]
		var face_normal := (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a]).normalized()
		normals[a] += face_normal
		normals[b] += face_normal
		normals[c] += face_normal

	for i in normals.size():
		if normals[i].length_squared() > 0.0001:
			normals[i] = normals[i].normalized()
		else:
			normals[i] = Vector3.UP

	return normals


static func _compute_slope_colors(
	normals: PackedVector3Array,
	vertices: PackedVector3Array,
	min_height: float,
	max_height: float
) -> PackedColorArray:
	var colors := PackedColorArray()
	colors.resize(normals.size())
	var height_range := maxf(max_height - min_height, 1.0)

	for i in normals.size():
		var normal := normals[i]
		var facing := clampf(normal.y, 0.0, 1.0)
		var shade := lerpf(0.38, 1.25, facing)
		var ndotl := clampf(normal.dot(SUN_DIRECTION), 0.0, 1.0)
		var sun_shade := lerpf(0.32, 1.35, ndotl)
		shade *= sun_shade
		var height_t := clampf((vertices[i].y - min_height) / height_range, 0.0, 1.0)
		var cool := lerpf(0.94, 1.04, height_t)
		colors[i] = Color(shade * cool, shade * cool, shade * cool * 1.03)

	return colors


static func _build_indices(verts_per_side: int, rows := 0) -> PackedInt32Array:
	var indices := PackedInt32Array()
	for iz in (rows if rows > 0 else verts_per_side) - 1:
		for ix in verts_per_side - 1:
			var top_left := iz * verts_per_side + ix
			var top_right := top_left + 1
			var bottom_left := (iz + 1) * verts_per_side + ix
			var bottom_right := bottom_left + 1
			# CCW from above (+Y) so StandardMaterial3D front faces show the desert texture.
			indices.append(top_left)
			indices.append(top_right)
			indices.append(bottom_left)
			indices.append(top_right)
			indices.append(bottom_right)
			indices.append(bottom_left)
	return indices
