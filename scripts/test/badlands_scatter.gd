extends RefCounted

## One worker-local scatter pass per resident chunk, using its final triangles.
## Routes and landmarks use the full-width layout. Scale their centres, keeping
## rock sizes, landing clearances and the tower's exclusion radius in metres.
const Rocks := preload("res://scripts/test/badlands_rocks.gd")
const Heights := preload("res://scripts/test/badlands_height.gd")
const ARCH := Vector2(-970, -67)
const ARCH_RUN := Vector3(-818, 0, ARCH.y)
const TOWER := Vector2(Heights.MIDDLE_X, 46)
# Reserve space for the board, drift and the chase camera. These are route
# envelopes, not paths the player must follow.
const RUNS := [
	[Vector2(-750, 156), Vector2(-1495, 156), 28.0],
	[Vector2(-960, -184), Vector2(-1800, -184), 28.0],
	[Vector2(-842, 4), Vector2(-959, 156), 22.0],
	[Vector2(-1072, -4), Vector2(-1208, -184), 22.0],
	[Vector2(-1144, 0), Vector2(-1144, 280), 15.0],
	[Vector2(-1436, 0), Vector2(-1436, -265), 15.0],
	[Vector2(-1085, 156), Vector2(-1085, 0), 17.0],
	[Vector2(-1190, 156), Vector2(-1190, 0), 17.0],
	[Vector2(-1365, -184), Vector2(-1365, 0), 17.0],
	[Vector2(-1450, 156), Vector2(-1580, 0), 24.0],
	[Vector2(-785, ARCH.y), Vector2(-1090, ARCH.y), 15.0],
]
# Drop from each ridge onto its inside shelf, or cut diagonally from the
# outer plateau to the last climb. Leave room to choose the takeoff point.
const TRANSFERS := [
	[Vector2(-1034, 156), Vector2(-1034, 0), 18.0],
	[Vector2(-1303, -184), Vector2(-1303, 0), 21.0],
	[Vector2(-1485, 266), Vector2(-1645, 106), 29.0],
]
# A few landmarks break the skyline at the entrances and frame the optional
# arch run. The rest follows the local relief and the course seed.
const LANDMARKS := [
	[Vector2(-840, -116), Rocks.FIN, 0.74, -0.32],
	[Vector2(-864, -98), Rocks.SLAB + 3, 0.92, 0.52],
	[Vector2(-897, -39), Rocks.BOULDER + 3, 1.1, 0.75],
	[Vector2(-937, -106), Rocks.OUTCROP + 2, 0.98, -0.48],
	[Vector2(-942, -38), Rocks.SLAB, 1.14, -0.21],
	[Vector2(-1010, -111), Rocks.PILLAR, 0.91, 0.27],
	[Vector2(-1020, 48), Rocks.OUTCROP + 2, 0.83, -0.17],
	[Vector2(-1116, 69), Rocks.OUTCROP, 0.68, 0.63],
	[Vector2(-1115, 36), Rocks.BOULDER + 2, 1.28, 0.15],
	[Vector2(-1166, 56), Rocks.SLAB + 1, 0.90, -0.33],
	[Vector2(-1174, -39), Rocks.BOULDER + 1, 1.15, 0.6],
	[Vector2(-1204, 259), Rocks.OUTCROP + 3, 1.12, 0.29],
	[Vector2(-1226, -66), Rocks.FIN + 1, 1.07, 0.38],
	[Vector2(-1260, -241), Rocks.PILLAR + 1, 0.84, -0.18],
	[Vector2(-1290, -90), Rocks.OUTCROP + 1, 1.16, 0.56],
	[Vector2(-1338, 54), Rocks.OUTCROP + 3, 0.97, -0.21],
	[Vector2(-1399, -72), Rocks.PILLAR + 2, 0.89, -0.4],
	[Vector2(-1500, -50), Rocks.OUTCROP + 2, 0.94, -0.46],
]
# The right pillar's original position is in a landing zone in the expanded
# layout. Its alternate site marks the high rim above the diagonal transfer.
const PLATEAU_LANDMARKS := [
	[Vector2(-1428, 307), Rocks.PILLAR + 2, 0.91, -0.4],
	[Vector2(-1524, 302), Rocks.OUTCROP + 3, 0.79, 0.29],
	[Vector2(-1676, 61), Rocks.FIN + 1, 0.86, -0.52],
]

var _field: Heights
var _layout_scale := Vector2.ONE
var _rng := RandomNumberGenerator.new()
var _batches: Dictionary[int, Array] = {}
var _centers := PackedVector2Array()


func scatter(field: Heights, key: Vector2i, seed_value: int) -> Dictionary:
	_field = field
	_layout_scale.y = field.width_scale
	_rng.seed = hash(Vector3i(key.y, seed_value + 199, key.x))
	var bounds := Rect2(Vector2(key) * ChunkBuilder.CHUNK_SIZE, Vector2.ONE * ChunkBuilder.CHUNK_SIZE)
	_place_landmarks(bounds)
	_scatter_slopes(bounds)
	return _batches


func _place_arch(bounds: Rect2, arch: Vector2) -> void:
	if bounds.has_point(arch):
		_add(Rocks.ARCH, Transform3D(Basis.IDENTITY, Vector3(arch.x, _height(arch) - 0.5, arch.y)))
		_centers.append(arch)
		for side in [-1, 1]:
			_debris(arch + Vector2(0, side * 26), 12.0, 14)


func _place_landmarks(bounds: Rect2) -> void:
	_place_arch(bounds, ARCH * _layout_scale)
	var landmarks := LANDMARKS + PLATEAU_LANDMARKS if _field.extra_plateaus else LANDMARKS
	for mark: Array in landmarks:
		var at: Vector2 = mark[0] * _layout_scale
		if not bounds.has_point(at) or _cluster(at, mark[1], mark[2], mark[3]):
			continue
		# A full-size pillar can overlap the route after compression. Try
		# the outer shoulder of the same chunk without relaxing clearances.
		if _field.width_scale < 1.0 and Rocks.is_large(mark[1]):
			for metres in [6.0, 12.0, 18.0]:
				var shoulder := at + Vector2(0, signf(at.y) * metres)
				if bounds.has_point(shoulder) and _cluster(shoulder, mark[1], mark[2], mark[3]):
					break


func _scatter_slopes(bounds: Rect2) -> void:
	# Look for the low side of a break in elevation. Sparse on flat mesa
	# tops, sparse in the wash, concentrated below exposed cliff faces.
	for attempt in 74:
		var p := bounds.position + Vector2(_rng.randf(), _rng.randf()) * bounds.size
		var weight := _field.badlands_weight(p.x, p.y)
		if weight < 0.12 or _rng.randf() > weight or not _clear(p, 3.0):
			continue
		var y := _height(p)
		var rise := 0.0
		var fall := 0.0
		for offset: Vector2 in [Vector2(24, 0), Vector2(-24, 0), Vector2(0, 24), Vector2(0, -24)]:
			var delta := _height(p + offset) - y
			rise = maxf(rise, delta)
			fall = maxf(fall, -delta)
		var foot := smoothstep(4.0, 21.0, rise) * (1.0 - smoothstep(3.0, 10.0, fall))
		var chance := 0.17 + 0.81 * foot
		if y > 26.0 or fall > 6.0:
			chance *= 0.42
		if _rng.randf() > chance:
			continue
		var id := _rng.randi_range(Rocks.BOULDER, Rocks.PILLAR - 1)
		if absf(p.y) > 78.0 and _rng.randf() < 0.22 + 0.28 * foot:
			id = _rng.randi_range(Rocks.OUTCROP, Rocks.BOULDER - 1)
			if _rng.randf() < 0.28 and weight > 0.65:
				id = _rng.randi_range(Rocks.PILLAR, Rocks.RUBBLE - 1)
				if _rng.randf() > 0.55:
					id = _rng.randi_range(Rocks.FIN, Rocks.ARCH - 1)
		var scale := _rng.randf_range(0.65, 1.29) * smoothstep(0.0, 0.76, weight)
		if scale > 0.36:
			_cluster(p, id, scale, _rng.randf_range(-0.65, 0.65))


func _clear(p: Vector2, radius: float) -> bool:
	if absf(p.y) < 25.0 + radius or p.distance_to(TOWER) < 38.0 + radius:
		return false
	if _field.extra_plateaus:
		for shelf in Heights.plateaus:
			if (absf(p.y - shelf.z * _layout_scale.y) < 19.0 + radius and -p.x >= shelf.foot - 60.0 - radius
					and -p.x <= shelf.lip + 96.0 + radius):
				return false
		if _near_route(p, radius, TRANSFERS):
			return false
	return not _near_route(p, radius, RUNS)


func _near_route(p: Vector2, radius: float, routes: Array) -> bool:
	for route: Array in routes:
		var nearest := Geometry2D.get_closest_point_to_segment(p, route[0] * _layout_scale, route[1] * _layout_scale)
		if p.distance_to(nearest) < route[2] + radius:
			return true
	return false


func _height(p: Vector2) -> float:
	return _field.sample_height(p.x, p.y)


func _cluster(p: Vector2, id: int, scale: float, yaw: float) -> bool:
	var large := Rocks.is_large(id)
	var radius := (18.0 if large else 7.0) * scale
	if not _clear(p, radius):
		return false
	for other in _centers:
		if p.distance_to(other) < 18.0 + radius:
			return false
	if not _seat(p, id, scale, yaw):
		return false
	_centers.append(p)
	_debris(p, radius * 0.7, 10 if large else 5)
	return true


func _debris(p: Vector2, radius: float, count: int) -> void:
	var direction := _rng.randf_range(-PI, PI)
	for j in count:
		var angle := direction + _rng.randf_range(-1.95, 1.95)
		var at := p + Vector2.from_angle(angle) * (radius + _rng.randf_range(0.5, 12.0))
		var id := _rng.randi_range(Rocks.RUBBLE, Rocks.FIN - 1)
		if j < count / 2:
			id = _rng.randi_range(Rocks.BOULDER, Rocks.PILLAR - 1)
		var scale := _rng.randf_range(0.43, 0.91) * (1.0 - 0.3 * j / count)
		if _clear(at, 7.0 * scale):
			_seat(at, id, scale, angle)


func _seat(p: Vector2, id: int, scale: float, yaw: float) -> bool:
	# Fit the small fragments to the slope. The beds in tall stacks stay
	# nearly level. Sink the low edge and reject placements spanning a drop.
	var large := Rocks.is_large(id)
	var r := (10.0 if large else 3.6) * scale
	var y := _height(p)
	var dx := _height(p + Vector2(r, 0)) - _height(p - Vector2(r, 0))
	var dz := _height(p + Vector2(0, r)) - _height(p - Vector2(0, r))
	var slope := Vector2(dx, dz) / (2.0 * r)
	if slope.length() > 0.48:
		return false
	if large:
		slope = slope.limit_length(0.10)
	var up := Vector3(-slope.x, 1.0, -slope.y).normalized()
	var basis := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, yaw)
	var low := y
	var samples := 16 if large else 8
	var footprint := 14.0 * scale if large else r
	for i in samples:
		var offset := Vector2.from_angle(i * TAU / samples) * footprint
		low = minf(low, _height(p + offset) - slope.dot(offset))
	if y - low > (1.9 if large else 0.46) * scale:
		return false
	var sink := 0.30 if large else 0.09
	var origin := Vector3(p.x, low - sink * scale, p.y)
	_add(id, Transform3D(basis.scaled(Vector3.ONE * scale), origin))
	return true


func _add(id: int, placement: Transform3D) -> void:
	if not _batches.has(id):
		_batches[id] = []
	_batches[id].append(placement)
