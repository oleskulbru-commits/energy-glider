extends "res://scripts/test/badlands_scatter.gd"

const Field := preload("res://scripts/test/badlands_combat_height.gd")
const Cliffs := preload("res://scripts/test/badlands_cliff_rocks.gd")
const BANDS := [18.0, 33.0, 51.0, 72.0, 94.0, 116.0]
const STEP := 8
const CELLS := int(ChunkBuilder.CHUNK_SIZE) / STEP
const BASE_SCALE := 1.5
const LARGE_SCALE := 2.0

var _footprints: Array[AABB]
var _base_ring: PackedVector3Array
var _anchors := PackedVector3Array()
var _rim_style: int
var _wall_style: int


func _init(footprints: Array[AABB], base_ring := PackedVector3Array()) -> void:
	_footprints = footprints
	_base_ring = base_ring


func _place_landmarks(bounds: Rect2) -> void:
	var layout := (_field as Field).course
	for arch in layout.arches:
		_place_arch(bounds, arch)
	for mesa in layout.mesas:
		var at := mesa.lip - mesa.direction * 0.55 * mesa.cap
		at += mesa.direction.orthogonal() * signf(mesa.lip.y) * (mesa.half_width + 32)
		if bounds.has_point(at):
			_cluster(at, _rng.randi_range(Rocks.PILLAR, Rocks.RUBBLE - 1), 0.93, mesa.direction.angle())


func _clear(p: Vector2, radius: float) -> bool:
	return _clear_at(p, radius, -INF)


func _clear_at(p: Vector2, radius: float, bottom: float) -> bool:
	if _field.campaign_band and _field.campaign_band.blocks_rock(p, radius):
		return false
	var layout := (_field as Field).course
	return layout.passes.clear_for_rock(p, radius, bottom) and layout.clear_of_landmarks(p, radius)


func scatter(field: Heights, key: Vector2i, seed_value: int) -> Dictionary:
	# Finish the existing loose rock pass first so its random sequence is unchanged.
	super.scatter(field, key, seed_value)
	var vertices := field.cliff_grids[key]
	_rng.seed = hash(Vector3i(key.x, key.y, seed_value + 732))
	# Two cap types and two wall types per chunk bound the extra draw calls.
	_rim_style = posmod(key.x + key.y + seed_value, 3)
	_wall_style = posmod(key.x - key.y + seed_value, 3)
	var masses := FastNoiseLite.new()
	masses.seed = seed_value + 100
	masses.frequency = 0.012
	masses.fractal_octaves = 2
	var hits := _contours(vertices, key.x, seed_value)
	# Visit the contours in seed order to avoid a regular procession of pillars.
	for i in range(hits.size() - 1, -1, -1):
		var j := _rng.randi_range(0, i)
		var point := hits[j]
		hits[j] = hits[i]
		var mass := masses.get_noise_2d(point.x, point.y)
		if mass >= -0.31 and field.badlands_weight(point.x, point.y) > 0.55:
			_place_face(point, mass)
	return _batches


func _contours(vertices: PackedVector3Array, column: int, seed_value: int) -> PackedVector2Array:
	# Every terrain resolution shares this lattice. Each chunk owns just the
	# two outgoing edges at each sample, including along its incoming borders.
	var stride := ChunkBuilder.verts_per_side_for_chunk(column)
	var step := (stride - 1) / CELLS
	var tilt := FastNoiseLite.new()
	tilt.seed = seed_value + 27
	tilt.frequency = 0.004
	tilt.fractal_octaves = 2
	var levels := PackedFloat32Array()
	levels.resize((CELLS + 1) * (CELLS + 1))
	for row in CELLS + 1:
		for col in CELLS + 1:
			var v := vertices[(row * stride + col) * step]
			levels[row * (CELLS + 1) + col] = v.y + 8.0 * tilt.get_noise_2d(v.x, v.z)
	var hits := PackedVector2Array()
	for row in CELLS:
		for col in CELLS:
			var v := vertices[(row * stride + col) * step]
			var p := Vector2(v.x, v.z)
			var i := row * (CELLS + 1) + col
			var a := levels[i]
			for axis in [1, CELLS + 1]:
				var b := levels[i + axis]
				if absf(b - a) < 0.2:
					continue
				for band: float in BANDS:
					if (a >= band) != (b >= band):
						var edge := Vector2.RIGHT if axis == 1 else Vector2.DOWN
						hits.append(p + edge * STEP * inverse_lerp(a, b, band))
	return hits


func _place_face(p: Vector2, mass: float) -> void:
	var dx := Vector2.RIGHT * 6.0
	var dz := Vector2.DOWN * 6.0
	var slope := Vector2(_height(p - dx) - _height(p + dx), _height(p - dz) - _height(p + dz)) / 12.0
	if slope.length() < 0.70:
		return
	var downhill := slope.normalized()
	var top := p
	for i in 4:
		var next := top - downhill * 4.0
		if _height(next) - _height(top) < 1.65:
			break
		top = next
	var rim := _height(top - downhill * 5.0) - _height(top) < 2.8
	top = top + downhill * 0.4 if rim else p
	var peak := _height(top)
	var anchor := Vector3(top.x, peak, top.y)
	var width := clampf(12.0 + 4.0 * mass + _rng.randf_range(-3.5, 4.5), 7.5, 18.0)
	var spacing := width * 1.34
	for other in _anchors:
		if anchor.distance_squared_to(other) < spacing * spacing:
			return
	var depth := clampf((peak - _height(top + downhill * 15.0)) * 0.235 + 2.5, 4.5, 8.0)
	var drop := peak - _height(top + downhill * depth * 1.18)
	if drop < 3.55:
		return
	var bottom := peak - clampf(drop * 1.12, 6.0, 30.0)
	var crest := peak + (_rng.randf_range(0.05, 2.3) if rim else _rng.randf_range(0.6, 3.0))
	var style := _rim_style if rim else _wall_style
	var variant := (style + _rng.randi_range(0, 1)) % 3 + (0 if rim else 3)
	# Follow the broader contour even where the centre sample hits a small spur.
	var arm := Vector2(downhill.y, -downhill.x) * width
	var rise := _height(top + arm) - _height(top - arm)
	var turn := clampf(atan2(rise, 2.0 * width * slope.length()), -0.32, 0.32)
	var facing := downhill.rotated(turn + _rng.randf_range(-0.07, 0.07))
	var size := Vector3(width, crest - bottom, depth)
	var large := (rim or drop >= 13.0) and peak >= 32.0 and _rng.randf() < 0.20
	var origin := Vector3(top.x, bottom, top.y)
	if (large and _fit(variant, origin, facing, size, LARGE_SCALE)) \
			or _fit(variant, origin, facing, size, BASE_SCALE):
		_anchors.append(anchor)


func _fit(variant: int, origin: Vector3, facing: Vector2, size: Vector3, factor: float) -> bool:
	# Extend along the contour only. Keep the old footprint as a fallback
	# where a bend, cross-slope or protected launch rules out a wider face.
	var extra := (0.60 if variant < 3 else 0.35) * smoothstep(42.0, 68.0, origin.y + size.y)
	if extra > 0.0 and not _base_ring.is_empty():
		var wide := Vector3(size.x * (1.0 + extra), size.y, size.z)
		if _seat_face(variant, origin, facing, wide, factor):
			return true
	return _seat_face(variant, origin, facing, size, factor)


func _seat_face(variant: int, origin: Vector3, facing: Vector2, size: Vector3, factor: float) -> bool:
	var frame := Basis(Vector3(facing.y, 0, -facing.x), Vector3.UP, Vector3(facing.x, 0, facing.y))
	origin -= frame * Vector3(0, size.y * 0.61, size.z * 0.17) * (factor - 1.0)
	var span := size * factor
	# Fit the apron to the low side of the contour without moving the crown.
	# Skip steep cross-drops where stretching it would create a long exposed wall.
	var low := origin.y
	for i in range(-4, 5):
		var toe := Cliffs.contour(i * 0.25)
		var point := origin + frame * Vector3(toe.x * span.x, 0, toe.y * span.z)
		low = minf(low, _height(Vector2(point.x, point.z)))
	var extension := origin.y - low
	if extension > span.y * 0.78 + 2.0:
		return false
	origin.y = low
	span.y += extension
	var placement := Transform3D(frame * Basis.from_scale(span), origin)
	if not _footprint_clear(_footprints[variant], placement, span):
		return false
	# The nine footprint samples can miss a narrow slot, especially behind
	# a wide corner. Check every vertex against the actual buried ring.
	for vertex in _base_ring:
		var base := placement * vertex
		if base.y > (_field as Field).rock_support(Vector2(base.x, base.z)) - 0.5:
			return false
	_add(Cliffs.FIRST + variant, placement)
	return true


func _footprint_clear(box: AABB, placement: Transform3D, span: Vector3) -> bool:
	# Three overlapping discs cover the rotated footprint more closely than
	# one bounding sphere, particularly along a long, narrow ledge.
	var strip := Vector2(box.size.x / 3.0, box.size.z)
	var radius := (strip * Vector2(span.x, span.z)).length() * 0.5
	var bottom := placement.origin.y + box.position.y * span.y
	for i in 3:
		var center := Vector2(box.position.x, box.position.z) + strip * Vector2(i + 0.5, 0.5)
		var at := placement * Vector3(center.x, 0.0, center.y)
		if not _clear_at(Vector2(at.x, at.z), radius, bottom):
			return false
	return true


# Start at fractures in the large meshes and follow the slope down to a
# shelf. Use separate randomness so debris never changes the cliff layout.
func scatter_footings(key: Vector2i, seed_value: int, payload: Dictionary) -> void:
	_rng.seed = hash(Vector3i(key.x, key.y, seed_value + 1917))
	var bounds := Rect2(Vector2(key) * ChunkBuilder.CHUNK_SIZE, Vector2.ONE * ChunkBuilder.CHUNK_SIZE)
	var stone := Rocks.BOULDER + _rng.randi_range(0, 2)
	var slab := Rocks.SLAB + _rng.randi_range(0, 3)
	var colors: PackedColorArray = payload.mesh_arrays[Mesh.ARRAY_COLOR]
	var stride := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var ground := _field.cliff_grids[key]
	var stones: Array[Transform3D] = payload.stones
	for id: int in _batches.keys():
		if id < Cliffs.FIRST:
			continue
		for cliff: Transform3D in _batches[id]:
			var forward := Vector2(cliff.basis.z.x, cliff.basis.z.z).normalized()
			var side := Vector2(forward.y, -forward.x)
			var u := _rng.randf_range(-0.62, 0.62)
			for sample in 4:
				var candidate := _rng.randf_range(-0.68, 0.68)
				if Cliffs.joint(id - Cliffs.FIRST, candidate, 0.4) > Cliffs.joint(id - Cliffs.FIRST, u, 0.4):
					u = candidate
			var toe := Cliffs.contour(u, 1.05)
			var root := cliff * Vector3(toe.x, 0.0, toe.y)
			var p := Vector2(root.x, root.z)
			for j in 6:
				if _height(p) - _height(p + forward * 4.0) < 2.0:
					break
				p += forward * 4.0
			if not bounds.has_point(p) or _height(p) > root.y + 0.45 * cliff.basis.y.y:
				continue
			_drift(colors, stride, p - bounds.position, side)
			# Partly buried slabs and fallen blocks retain normal rock collision.
			var yaw := atan2(forward.x, forward.y) + _rng.randf_range(-0.75, 0.75)
			for j in 3:
				var at := p + forward * (1.0 + 2.4 * j) + side * _rng.randf_range(-5.0, 5.0)
				var scale := _rng.randf_range(0.65, 1.02) * (1.0 - 0.21 * j)
				if bounds.has_point(at) and _clear(at, 7.0 * scale):
					_seat(at, slab if _rng.randf() < 0.47 else stone, scale, yaw + j * 0.61)
			# Low chips share the existing talus batch. Fans widen and thin
			# away from the wall, always below the glider on rideable ground.
			for j in 12:
				var t := _rng.randf()
				var at := p + forward * (1.0 + 15.0 * t * t) + side * _rng.randf_range(-6.5, 6.5)
				if not bounds.has_point(at):
					continue
				var point := _ground_point(ground, stride, bounds.position, at)
				if point.basis.y.y < 0.62 or not _clear_at(at, 1.5, point.origin.y - 1.0):
					continue
				var r := _rng.randf_range(0.44, 1.22) * (1.0 - 0.80 * t)
				var size := Vector3(r, minf(0.42, 0.58 * r), r * 0.71)
				point.basis *= Basis(Vector3.UP, _rng.randf() * TAU) * Basis.from_scale(size)
				stones.append(point)
	payload.mesh_arrays[Mesh.ARRAY_COLOR] = colors


# Use the triangle actually under the chip, including near cuts where the
# procedural height may differ from the surface seen by the player.
static func _ground_point(ground: PackedVector3Array, stride: int, origin: Vector2, at: Vector2) -> Transform3D:
	var cell := (at - origin) * ((stride - 1) / ChunkBuilder.CHUNK_SIZE)
	var ij := Vector2i(cell).min(Vector2i.ONE * (stride - 2))
	var i := ij.y * stride + ij.x
	var diagonal := cell.x + cell.y - ij.x - ij.y > 1.0
	var a := ground[i + stride + 1] if diagonal else ground[i]
	var n := (ground[i + stride] - a).cross(ground[i + 1] - a).normalized()
	if diagonal:
		n = -n
	var height := a.y - (n.x * (at.x - a.x) + n.z * (at.y - a.z)) / n.y
	return Transform3D(Basis(Quaternion(Vector3.UP, n)), Vector3(at.x, height - 0.06, at.y))


# Green marks the fan of coarse scree and finer windblown sand below each
# exposure. Fade to zero on tile edges shared with the next worker.
static func _drift(colors: PackedColorArray, stride: int, p: Vector2, side: Vector2) -> void:
	var step := ChunkBuilder.CHUNK_SIZE / (stride - 1)
	var radius := ceili(22.0 / step)
	var center := Vector2i((p / step).round())
	var down := -side.orthogonal()
	for row in range(maxi(1, center.y - radius), mini(stride - 1, center.y + radius + 1)):
		for col in range(maxi(1, center.x - radius), mini(stride - 1, center.x + radius + 1)):
			var offset := Vector2(col, row) * step - p
			var along := down.dot(offset)
			var across := side.dot(offset) / (8.0 + clampf(along * 0.53, 0.0, 9.0))
			var reach := (along - 2.0) / (19.0 if along > 2.0 else 10.0)
			var weight := 1.0 - smoothstep(0.0, 1.0, across * across + reach * reach)
			var index := row * stride + col
			colors[index].g = maxf(colors[index].g, weight)
