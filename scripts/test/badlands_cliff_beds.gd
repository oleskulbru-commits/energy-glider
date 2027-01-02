extends RefCounted

## Long rock exposures between the freestanding buttresses. Each crossing
## of the 8 m lattice owns one profile, shared by both neighbouring cells.
const Field := preload("res://scripts/test/badlands_combat_height.gd")
const STEP := 8
const CELLS := int(ChunkBuilder.CHUNK_SIZE) / STEP
const WIDTH := CELLS + 1
const COURSES := preload("res://assets/3dmodels/world/badlands/sandstone_courses.res")
const ROWS := 12
const LIP := 8
const TOE := 1.28
const BORDER := 6.0  # Half a cell diagonal, rounded up to protect the whole span.
enum { BED, CROWN }

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var tones := PackedColorArray()
var lighting := PackedInt32Array()
var indices := PackedInt32Array()
var _anchors := PackedVector2Array()
var _links := PackedByteArray()
var _grid := PackedVector3Array()
var _levels: PackedFloat32Array
var _panels: Array[PackedVector3Array]
var _light: Array[PackedColorArray]
var _columns: Dictionary[int, int] = {}
var _wear := FastNoiseLite.new()
var _field: Field
var _clear: Callable


# Read the two Blender strips once on the main thread. Each column runs
# from the buried foot to the buried back. The final column repeats the
# first so the fitter can sample across the join without a hard edge.
static func read_panels() -> Array[PackedVector3Array]:
	var panels: Array[PackedVector3Array] = []
	for surface in [BED, CROWN]:
		var arrays := COURSES.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var shade: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var panel := PackedVector3Array()
		for i in points.size():
			panel.append(Vector3(points[i].z, points[i].y, shade[i].x))
		panels.append(panel)
	return panels


func _init(panels: Array[PackedVector3Array], courses: Array[PackedColorArray]) -> void:
	_panels = panels
	_light = courses


# At bake time the near triangles are projected onto two 23 x 13 grids,
# one for each shoulder pose. Store the frontmost z at each tenth of the
# model's x and y. A folded half uses the second grid, just like the mesh.
class Wall:
	const WIDTH := 23
	const HEIGHT := 13
	var inverse: Transform3D
	var outward: Vector2
	var flags: int
	var depths: PackedFloat32Array

	func _init(placement: Transform3D, profile: int, front: PackedFloat32Array) -> void:
		inverse = placement.affine_inverse()
		outward = Vector2(placement.basis.z.x, placement.basis.z.z).normalized()
		flags = profile
		depths = front

	func depth(x: float, y: float) -> float:
		var col := clampf(11.0 + x * 10.0, 0.0, WIDTH - 1.001)
		var row := clampf(1.0 + y * 10.0, 0.0, HEIGHT - 1.001)
		var index := floori(row) * WIDTH + floori(col)
		if flags & (1 if x < 0.0 else 2):
			index += WIDTH * HEIGHT
		var t := col - floorf(col)
		return lerpf(lerpf(depths[index], depths[index + 1], t),
				lerpf(depths[index + WIDTH], depths[index + WIDTH + 1], t), row - floorf(row))

	func project(point: Vector3, down: Vector2) -> float:
		if down.dot(outward) < 0.56:
			return 0.0
		var local := inverse * point
		if absf(local.x) >= 1.12 or local.y < -0.1 or local.y >= 1.05 or local.z > 1.32 or local.z < -1.0:
			return 0.0
		# A contour can meet the face obliquely. Re-sample at the first
		# intersection so the lip follows the return around a corner.
		var ray := inverse.basis * Vector3(down.x, 0.0, down.y)
		var distance := (depth(local.x, local.y) - local.z) / ray.z
		if distance <= 0.0:
			return 0.0
		var x := local.x + distance * ray.x
		distance = (depth(x, local.y) - local.z) / ray.z
		return distance * (1.0 - smoothstep(0.83, 1.1, absf(x)))


const BUCKET := 32.0
const MAX_REACH := 15.0
# Carry the resistant stone over a projecting face, then cut back into
# that face below the lip. Leave both buried ends on the original slope.
const WRAP := [0.0, 0.0, 0.02, 0.13, 0.29, 0.48, 0.68, 0.91, 1.0, 0.94, 0.46, 0.0]
const CAP_HEIGHTS := [0.0, 0.16, 0.68, 0.9, 1.0]
var _walls: Dictionary[Vector2i, Array] = {}
var _center: Vector2


# Keep only nearby faces in each worker's lookup. The maps themselves are
# immutable and shared by every placement of that Blender asset.
func index_wall(placement: Transform3D, flags: int, depths: PackedFloat32Array) -> void:
	var wall := Wall.new(placement, flags, depths)
	var bounds := placement.basis.x.abs() * 1.12 + placement.basis.z.abs() * 1.32
	var extent := Vector2(bounds.x, bounds.z) + Vector2.ONE * MAX_REACH
	var at := Vector2(placement.origin.x, placement.origin.z)
	var lo := Vector2i(((at - extent) / BUCKET).floor())
	var hi := Vector2i(((at + extent) / BUCKET).floor())
	for z in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var key := Vector2i(x, z)
			if not _walls.has(key):
				_walls[key] = []
			_walls[key].append(wall)


func _wrap(p: Vector2, level: float, down: Vector2, reach: float) -> float:
	var key := Vector2i((p / BUCKET).floor())
	if not _walls.has(key):
		return reach
	var point := Vector3(p.x, level - dip(p) - 0.44, p.y)
	var front := 0.0
	for wall: Wall in _walls[key]:
		front = maxf(front, wall.project(point, down))
	if front <= 0.0:
		return reach
	# Neighbouring chunks can be generated in either order. Return to
	# the shared terrain contour before reaching the boundary.
	var d := (p - _center).abs()
	var border := 0.5 * ChunkBuilder.CHUNK_SIZE - maxf(d.x, d.y)
	var lip := minf(MAX_REACH, front + 0.65 + 0.22 * reach)
	return lerpf(reach, maxf(reach, lip), smoothstep(0.0, 15.0, border))


# Keep the same tilted bedding planes as badlands_sandstone.gdshaderinc.
static func dip(p: Vector2) -> float:
	return 3.6 * sin(p.x * 0.014 + p.y * 0.010) + 2.4 * sin(p.y * 0.017 - p.x * 0.016) \
			+ 0.69 * sin(p.y * 0.060 + p.x * 0.049)


func build(field: Field, key: Vector2i, seed_value: int, clear_at: Callable) -> void:
	_center = (Vector2(key) + Vector2(0.5, 0.5)) * ChunkBuilder.CHUNK_SIZE
	_field = field
	_clear = clear_at
	_wear.seed = seed_value + 161
	_wear.frequency = 0.046
	_wear.fractal_octaves = 2
	var ground := field.cliff_grids[key]
	var stride := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var step := (stride - 1) / CELLS
	var crests := PackedFloat32Array()
	var bedding := PackedFloat32Array()
	for row in WIDTH:
		for col in WIDTH:
			var p := ground[(row * stride + col) * step]
			_grid.append(p)
			bedding.append(p.y + dip(Vector2(p.x, p.z)))
			crests.append(field.course.caps.coverage(p) if p.y > 19.0 else 0.0)
	_levels = bedding
	for layer in range(1, 8):
		_trace(18.0 * layer + 2.4 * sin(1.65 * layer), BED)
	# Follow the edge of the existing cap mask after the route survey. No
	# changes to the crest heights, slope solver or reserved riding lines.
	_levels = crests
	_trace(0.63, CROWN)
	# Fold the open ends back below grade instead of cutting each run off
	# vertically. Border profiles are shared with the neighbouring tile.
	for j in _links.size():
		if _links[j] != 1:
			continue
		var start := j * ROWS
		var back := vertices[start + ROWS - 1]
		for i in ROWS - 1:
			var v := vertices[start + i]
			v.x = lerpf(back.x, v.x, 0.10)
			v.z = lerpf(back.z, v.z, 0.10)
			v.y = minf(v.y, back.y - 0.12 * (ROWS - 1 - i))
			if i == 0:
				v.y = minf(v.y, _field.rock_support(Vector2(v.x, v.z)) - 1.5)
			vertices[start + i] = v
	_links.clear()
	_anchors.clear()
	_walls.clear()
	_field = null
	_clear = Callable()
	_grid.clear()
	_levels.clear()
	_columns.clear()


func _trace(level: float, family: int) -> void:
	_columns.clear()
	for row in CELLS:
		for col in CELLS:
			var i := row * WIDTH + col
			var a := _levels[i] >= level
			var b := _levels[i + 1] >= level
			var c := _levels[i + WIDTH] >= level
			var d := _levels[i + WIDTH + 1] >= level
			if a == b and a == c and a == d:
				continue
			# Walk clockwise. Split saddle cells along the terrain diagonal.
			var edges := PackedInt32Array()
			if a != b:
				edges.append(_crossing(i, 1, level, family))
			if b != d:
				edges.append(_crossing(i + 1, WIDTH, level, family))
			if c != d:
				edges.append(_crossing(i + WIDTH, 1, level, family))
			if a != c:
				edges.append(_crossing(i, WIDTH, level, family))
			_span(edges[0], edges[-1], level, family)
			if edges.size() == 4:
				_span(edges[1], edges[2], level, family)


func _crossing(i: int, step: int, level: float, family: int) -> int:
	var key := 2 * i + int(step == WIDTH)
	if not _columns.has(key):
		var t := inverse_lerp(_levels[i], _levels[i + step], level)
		var p := _grid[i].lerp(_grid[i + step], t)
		var edge := (step == WIDTH and i % WIDTH in [0, CELLS]) \
				or (step == 1 and i / WIDTH in [0, CELLS])
		_columns[key] = _profile(Vector2(p.x, p.z), level, edge, family)
	return _columns[key]


func _height(p: Vector2, edge: bool) -> float:
	# Boundary profiles must agree before the other chunk has even loaded.
	if edge:
		return _field._terrain_height(p.x, p.y)
	return _field.sample_height(p.x, p.y)


func _profile(p: Vector2, level: float, edge: bool, family: int) -> int:
	if _field.badlands_weight(p.x, p.y) < 0.6:
		return -1
	var dx := Vector2(5, 0)
	var dz := Vector2(0, 5)
	var slope := Vector2(_height(p - dx, edge) - _height(p + dx, edge),
			_height(p - dz, edge) - _height(p + dz, edge)) / 10.0
	var crest := family == CROWN
	if slope.length_squared() < (0.81 if crest else 0.36):
		return -1
	var downhill := slope.normalized()
	var broken := _wear.get_noise_2d(p.x + level, p.y - level)
	var grain := _wear.get_noise_2d(p.x * 2.4, p.y * 2.4)
	var strength := smoothstep(-0.36, 0.53, broken + 0.38 * grain)
	var anchor := p
	var reach: float
	var overhang := 0.0
	var top: float
	if crest:
		# Use the upper bench as the datum. Following the height exactly
		# at the mask edge would trace stair steps on diagonal ridges.
		var ground := _height(p, edge)
		top = minf(ground + 18.0, _height(p - downhill * 12.0, edge)) + 0.6 * grain
		var inset := clampf((top - ground) / slope.length(), 0.0, 5.0)
		p -= downhill * inset
		reach = (4.0 + strength * 2.4 + grain) * smoothstep(0.9, 1.32, slope.length()) + inset
	else:
		# Let weak layers weather away in stretches. A uniform shelf at
		# every band would leave parallel terraces all around each mesa.
		reach = (1.38 + 5.2 * strength + grain) * smoothstep(0.60, 1.06, slope.length())
		top = level - dip(p + downhill * reach) + 0.53 * grain
	var toe := _height(p + downhill * reach * TOE, edge)
	var drop := top - toe
	var radius := BORDER + reach * TOE
	if drop < 3.2 or not _clear.call(anchor, radius, -INF if crest else toe - 4.0):
		return -1
	if not edge:
		# Trace the cap against the rock face below it as well. The crown
		# mask is a coverage fraction, so use the actual upper shelf in metres.
		var bed_level := top + dip(p) - 1.25 if crest else level
		var extra := _wrap(p, bed_level, downhill, reach) - reach
		extra *= smoothstep(0.0, 0.46, strength) if crest else smoothstep(0.02, 0.58, strength)
		# The larger envelope protects the entire undercut and both ends
		# of the span. Keep the narrow ledge if there's a route below it.
		if extra > 0.0 and _clear.call(anchor, radius + extra, toe - 4.0):
			overhang = extra
	var start := vertices.size()
	var back := minf(top, _height(p - downhill * reach * 0.26, edge))
	_anchors.append(anchor)
	_links.append(2 if edge else 0)
	# Interpolate the authored flutes, recesses and undercuts in world
	# space. Both sides of a chunk seam sample the same pair of columns.
	var panel := _panels[family]
	var transfer := _light[family]
	var columns := panel.size() / ROWS - 1
	var along := fposmod(0.089 * p.x + 0.071 * p.y + 4.0 * broken + 1.7 * grain, columns)
	var column := floori(along) * ROWS
	var t := along - floorf(along)
	# The outer rim splits into plates. The thinner sections retreat into
	# the slope. Leave the centre of the plateau and both roots alone.
	var plate := smoothstep(-0.35, 0.28, broken - 0.46 * grain) if crest else 0.0
	var thickness := minf(drop * 0.42, 1.3 + 3.1 * plate)
	for row in ROWS:
		var i := column + row
		var sample := panel[i].lerp(panel[i + ROWS], t)
		# Match the profile interpolation exactly, including at chunk joins.
		lighting.append(transfer[i].lerp(transfer[i + ROWS], t).to_abgr32())
		var distance: float = sample.x * reach + WRAP[row] * overhang
		var height := toe + sample.y * drop
		if crest and row > 0 and row < ROWS - 1:
			# Keep a distinct cornice even where the underlying wall is
			# stretched over a large drop. Chips only affect its outer edge.
			var brow := top - (1.0 - plate) * minf(2.6, 0.27 * drop)
			var base := brow - thickness
			if row < 6:
				height = lerpf(toe, base, minf(sample.y * 1.35, 0.91))
			else:
				distance *= 0.71 + 0.29 * plate
				height = lerpf(base, brow, CAP_HEIGHTS[row - 6])
		elif not crest and row > 0 and row < ROWS - 1:
			# Pin the hard lip and undercut to the two mineral bands in
			# badlands_sandstone.gdshaderinc. Only the foot stretches with
			# the slope. The chipped leading edge keeps its real thickness.
			if row == LIP:
				distance += (1.0 - sample.x) * reach * 0.48
			var datum := level - dip(p + downhill * distance) + 0.53 * grain
			var seam := datum - 1.85
			if row < 6:
				height = lerpf(toe, seam, sample.y * 1.5)
			elif row == 6:
				height = seam
			elif row == 7:
				height = seam + 0.57
			elif row == LIP:
				height = datum - 0.44
			else:
				height = datum + 0.8 * (sample.y - 0.91)
		var at := p + downhill * distance
		if row == 0 or row == ROWS - 1:
			var root := toe - 4.0 if row == 0 else back - 3.0
			# Both workers must use the same triangle arithmetic at a border.
			height = minf(root, _field.rock_support(at, not edge) - 1.5)
		var v := Vector3(at.x, height, at.y)
		# Recompute section normals after stretching to the local drop.
		if row >= 2:
			var rise := v - vertices[-2]
			var up := -(rise.x * downhill.x + rise.z * downhill.y) / maxf(rise.y, 0.01)
			normals[-1] = Vector3(downhill.x, clampf(up, -1.2, 4.0), downhill.y).normalized()
		vertices.append(v)
		normals.append(Vector3.UP if row == ROWS - 1 else Vector3(downhill.x, 0.0, downhill.y))
		tones.append(Color(1.0, 0.0, 1.0, sample.z * 0.92))
	return start


func _span(a: int, b: int, level: float, family: int) -> void:
	if a < 0 or b < 0:
		return
	# Give the exposed skyline a finer silhouette than the lower wall.
	# Only subdivide inside a cell, leaving its shared edges unchanged.
	if family == CROWN:
		var left := _anchors[a / ROWS]
		var right := _anchors[b / ROWS]
		if absf(vertices[a + ROWS - 2].y - vertices[b + ROWS - 2].y) > 5.0:
			return
		if left.distance_squared_to(right) > 25.0:
			var mid := _profile(left.lerp(right, 0.5), level, false, family)
			if mid >= 0:
				_join(a, mid)
				_join(mid, b)
			return
	_join(a, b)


func _join(a: int, b: int) -> void:
	var axis := vertices[b + LIP] - vertices[a + LIP]
	var outward := normals[a] + normals[b]
	if axis.length_squared() > 225.0 or normals[a].dot(normals[b]) < 0.1:
		return
	if Vector3.UP.cross(axis).dot(outward) < 0:
		var temp := a
		a = b
		b = temp
	_links[a / ROWS] += 1
	_links[b / ROWS] += 1
	for i in ROWS - 1:
		indices.append_array(PackedInt32Array([a + i, b + i, b + i + 1, a + i, b + i + 1, a + i + 1]))


# Reuse the terrain draw and shadow passes. Keep the regular lattice intact
# for the board's height sampler. Physics follows the same ledges as the mesh.
func append_to_ground(payload: Dictionary) -> void:
	if indices.is_empty():
		return
	var arrays: Array = payload.mesh_arrays
	payload.height_grid = arrays[Mesh.ARRAY_VERTEX]
	var ground: PackedVector3Array = payload.height_grid.duplicate()
	var offset := ground.size()
	for i in indices.size():
		indices[i] += offset
	ground.append_array(vertices)
	arrays[Mesh.ARRAY_VERTEX] = ground
	arrays[Mesh.ARRAY_NORMAL].append_array(normals)
	arrays[Mesh.ARRAY_COLOR].append_array(tones)
	arrays[Mesh.ARRAY_INDEX].append_array(indices)
	var faces: PackedVector3Array = payload.collision_faces
	var base := faces.size()
	faces.resize(base + indices.size())
	for i in indices.size():
		faces[base + i] = ground[indices[i]]
	payload.collision_faces = faces
