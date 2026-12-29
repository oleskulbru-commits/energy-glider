extends RefCounted

## Sediment at the foot of the combat course cliffs. Trace downhill from
## actual placements so a change of seed or wall variant moves the fans too.
const Field := preload("res://scripts/test/badlands_combat_height.gd")
const Beds := preload("res://scripts/test/badlands_cliff_beds.gd")
const Rocks := preload("res://scripts/test/badlands_mesa_rocks.gd")
const Scatter := preload("res://scripts/test/badlands_combat_scatter.gd")
const COLS := 11
const ROWS := Beds.ROWS
const SIZE := ChunkBuilder.CHUNK_SIZE

var _field: Field
var _origin: Vector2
var _grid: PackedVector3Array
var _stride: int
var _rng := RandomNumberGenerator.new()
var _sites := PackedVector2Array()


func build(field: Field, key: Vector2i, seed_value: int, payload: Dictionary, beds: Beds,
		masks: PackedVector2Array, clear: Callable) -> void:
	_field = field
	_origin = Vector2(key) * SIZE
	_grid = field.cliff_grids[key]
	_stride = ChunkBuilder.verts_per_side_for_chunk(key.x)
	_rng.seed = hash(Vector3i(key.x, seed_value + 4103, key.y))
	var bounds := Rect2(_origin, Vector2.ONE * SIZE)
	for id: int in payload.formations:
		var wall := id >= Rocks.Cliffs.FIRST and id < Rocks.SPLIT_RIM
		if not wall and id != Rocks.BENCH and id != Rocks.ROCKSLIDE:
			continue
		for placement: Transform3D in payload.formations[id]:
			var base := placement.origin
			if base.y > 44.0:
				continue
			var down := Vector2(placement.basis.z.x, placement.basis.z.z).normalized()
			var toe := Vector2(base.x, base.z) + down * (placement.basis.z.length() * 1.03 if wall else 4.0)
			if not bounds.grow(-9.0).has_point(toe):
				continue
			# A bedding plane can end halfway up a wall. Only deposit on a
			# ground contact, and bend the runout towards the local fall line.
			for step in 4:
				var next := toe + down * 3.0
				if not bounds.has_point(next) or _field.rock_support(toe) - _field.rock_support(next) < 1.45:
					break
				toe = next
			if not bounds.grow(-5.0).has_point(toe):
				continue
			var height := _field.rock_support(toe)
			if height > base.y + (0.46 * placement.basis.y.y if wall else 4.0):
				continue
			if not _separate(toe):
				continue
			var cross_slope := down.orthogonal() * 4.0
			var fall := _field.rock_support(toe - cross_slope) - _field.rock_support(toe + cross_slope)
			down = (down + cross_slope * clampf(fall / 36.0, -0.12, 0.12)).normalized()
			_sites.append(toe)
			var width := _rng.randf_range(8.0, 13.0)
			var length := _rng.randf_range(13.0, 20.0)
			var bend := _rng.randf_range(-0.48, 0.48)
			_paint(toe, down, width, length, bend, masks)
			# Keep the whole bank off ramps and their approaches, reserved
			# washes and graded outlets, including both ends of its skirt.
			var center := toe + down * (0.35 * length)
			var radius := Vector2(width, 0.65 * length).length() + 0.5
			if bounds.grow(-radius).has_point(center) and clear.call(center, radius, -INF) \
					and absf(height - _field.rock_support(toe + down * length)) < 6.0:
				_bank(toe, down, width, length, bend, beds, masks)
			_fragments(toe, down, width, length, bend, payload.stones, bounds, clear)


func _separate(p: Vector2) -> bool:
	for other in _sites:
		if p.distance_squared_to(other) < 19.0 * 19.0:
			return false
	return true


# Positive values carry sand. The narrow negative core exposes dark gravel.
# Leave a clean border where the neighbouring terrain changes resolution.
func _paint(toe: Vector2, down: Vector2, width: float, length: float, bend: float,
		masks: PackedVector2Array) -> void:
	var cell := SIZE / (_stride - 1)
	var side := down.orthogonal()
	var center := toe + down * 0.55 * length
	var r := ceili(1.35 * length / cell)
	var at := Vector2i(((center - _origin) / cell).round())
	for z in range(maxi(1, at.y - r), mini(_stride - 1, at.y + r + 1)):
		for x in range(maxi(1, at.x - r), mini(_stride - 1, at.x + r + 1)):
			var i := z * _stride + x
			var offset := Vector2(_grid[i].x, _grid[i].z) - toe
			var t := offset.dot(down) / length
			if t < -0.58 or t > 1.77:
				continue
			var u := offset.dot(side) / width - bend * sin(3.4 * t)
			var span := 1.12 + 0.42 * t
			var feather := 1.0 - smoothstep(0.18, 1.0, u * u / (span * span) + pow((t - 0.42) / 1.26, 2.0))
			var channel := 1.0 - smoothstep(0.04, 0.23 + t * 0.09, absf(u))
			var weight := feather * (1.0 - 1.94 * channel)
			if absf(weight) > absf(masks[i].x):
				masks[i].x = weight


func _bank(toe: Vector2, down: Vector2, width: float, length: float, bend: float,
		beds: Beds, masks: PackedVector2Array) -> void:
	var start := beds.vertices.size()
	var side := down.orthogonal()
	# A bank has a gentle fall line of its own. Draping a second grid
	# over a steep wall can bridge a gully and expose triangular seams.
	var h0 := _field.rock_support(toe)
	var drop := clampf(_field.rock_support(toe + down * length) - h0, -4.0, 1.0)
	var crossfall := clampf(_field.rock_support(toe + side * width * 0.5)
		- _field.rock_support(toe - side * width * 0.5), -1.9, 1.9)
	var high := _rng.randf_range(1.9, 3.15)
	for col in COLS:
		var u := 2.0 * col / (COLS - 1) - 1.0
		for row in ROWS:
			var t := 1.3 * row / (ROWS - 1) - 0.3
			var p := toe + side * (width * u) + down * (t * length)
			var groove := absf(u - bend * sin(t * 3.4))
			var flank := (1.0 - u * u) * (0.64 + 0.36 * smoothstep(0.0, 0.33, groove))
			var hill := smoothstep(-0.3, 0.04, t) * (1.0 - smoothstep(0.02, 1.0, t))
			var floor_y := _field.rock_support(p)
			var grade := h0 + t * drop + crossfall * u
			var h := minf(grade, floor_y) + high * hill * flank - 0.45
			var i := beds.vertices.size()
			beds.vertices.append(Vector3(p.x, h, p.y))
			beds.normals.append(Vector3.UP)
			beds.tones.append(Color(1.0, 0.0, 0.0, 1.0))
			masks.append(Vector2((smoothstep(0.01, 0.33, groove) * 1.54 - 0.56)
					* (1.0 - smoothstep(0.5, 1.1, t)), 0.0))
			if col and row:
				var a := i - ROWS - 1
				beds.indices.append_array(PackedInt32Array([a, i - 1, i, a, i, a + 1]))
	for col in range(1, COLS - 1):
		for row in range(1, ROWS - 1):
			var i := start + col * ROWS + row
			var across := beds.vertices[i + ROWS] - beds.vertices[i - ROWS]
			var along := beds.vertices[i + 1] - beds.vertices[i - 1]
			beds.normals[i] = along.cross(across).normalized()


func _fragments(toe: Vector2, down: Vector2, width: float, length: float, bend: float,
		stones: Array, bounds: Rect2, clear: Callable) -> void:
	# The largest pieces settle first. Smaller chips continue down the
	# channel past the sand bank. Reuse the existing decorative talus batch.
	for j in 14:
		var t := _rng.randf_range(0.22, 1.52)
		var u := bend * sin(3.4 * t) + _rng.randf_range(-0.28, 0.28) * (0.5 + t)
		var p := toe + down * length * t + down.orthogonal() * width * u
		if not bounds.has_point(p) or not clear.call(p, 1.6, -INF):
			continue
		var chip := Scatter._ground_point(_grid, _stride, _origin, p)
		if chip.basis.y.y < 0.86:
			continue
		var size := _rng.randf_range(0.6, 1.55) * (1.0 - 0.50 * t)
		var yaw := _rng.randf() * TAU
		chip.basis *= Basis(Vector3.UP, yaw) * Basis.from_scale(
				Vector3(size, minf(0.39, size * 0.42), size * 0.57))
		stones.append(chip)
		# A few slabs break apart together. Keep the parent orientation on
		# the first split, and fan the fines downhill without advancing the
		# site RNG. The bank shapes and placements stay seed-identical.
		if t < 0.62 or size < 0.49 or j % 3 != 0:
			continue
		var side := down.orthogonal() * (1.0 if u > 0.0 else -1.0)
		for k in 3:
			var split := p + size * (down * (1.1 + k * 0.69) + side * cos(yaw + k * 2.1))
			var r := size * (0.67 - 0.16 * k)
			var reach := 1.6 * r
			if not bounds.grow(-reach).has_point(split) or not clear.call(split, reach, -INF):
				continue
			var piece := Scatter._ground_point(_grid, _stride, _origin, split)
			if piece.basis.y.y < 0.86:
				continue
			piece.basis *= Basis(Vector3.UP, yaw + 0.28 * k * k) * Basis.from_scale(
					Vector3(r, r * 0.4, r * 0.53))
			stones.append(piece)
