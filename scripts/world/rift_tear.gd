extends Node3D

## A shared terrain patch. Local rows can run in either direction along either
## terrain axis. Every outer edge stays on the original chunk grid.
const STEP := 4
const TRAIL := 28.0
enum Pattern { SPLIT, SERPENT, FRACTURE, MAW, FORK, LIGHTNING }
# Weights follow Pattern order. The outer lanes have their own crossing rate.
const LEVELS := [
	{weights = [25, 20, 20, 15, 10, 10], width = 1.0, cap = 25.0, island = 0.45,
		paired = 0.62, crossing = 0.18, outer = 0.25, collapse = 0.45, branch_width = 1.0, reach = 1.0},
	{weights = [18, 17, 17, 20, 15, 13], width = 1.30, cap = 33.0, island = 0.70,
		paired = 0.75, crossing = 0.32, outer = 0.39, collapse = 0.65, branch_width = 1.25, reach = 1.2},
	{weights = [6, 8, 9, 50, 15, 12], width = 2.4, cap = 76.0, island = 1.0,
		paired = 0.90, crossing = 0.48, outer = 0.55, collapse = 0.85, branch_width = 1.5, reach = 1.4},
]
var difficulty := 1
const ISLAND_STRIDE := 11
var pattern: Pattern
class Branch:
	var root: int
	var bank: int
	var gap: float
	var width: float

var _branches: Array[Branch] = []
var _branch_end := 0.0
var pending := 0.0
var priority := 0.0
var finished := false
var _cross_centres := PackedFloat32Array()
var _cross_widths := PackedVector2Array()
var _cross_speed := 0.0
var _cross_front := 0.0
var _collapse := 0.0
var _island_radius := PackedFloat32Array()
var _island_offset := PackedFloat32Array()
var _island_sand := PackedVector3Array()
var _island_stone := PackedVector3Array()
var _island_top: ArrayMesh
var _island_sides: ArrayMesh
var _first: int
var _last: int
const LAYERS := [0.0, 0.45, 1.4, 3.8, 7.0, 12.0, 19.0, 29.0, 43.0]

var _area: Rect2i
var _origin: Vector2
var _along: Vector2
var _across: Vector2
var _length: int
var _span: int
var _stride: int
var _speed: float
var _front: float
var _source := 0
var _height := PackedFloat32Array()
var _normals := PackedVector3Array()
var _centres := PackedFloat32Array()
var _widths := PackedVector2Array()
var _entry_scale := PackedFloat32Array()
var _surface := ArrayMesh.new()
var _cliffs := ArrayMesh.new()
var _sand := PackedVector3Array()
var _stone := PackedVector3Array()
# One texel per bank and row. XYZ is the live sand lip, W is opening progress.
var _lips: Image
var _lip_texture: ImageTexture
var _falls := MultiMesh.new()
const FALL_SPACING := 4


func prepare(area: Rect2i, terrain: TerrainManager, rock: Material, rng: RandomNumberGenerator,
		across_route: bool, reverse: bool, delay: float, flank: int,
		intersect := false, simultaneous := false) -> void:
	_area = area
	_length = area.size.y if across_route else area.size.x
	_span = area.size.x if across_route else area.size.y
	_stride = 2 * (_span / STEP + 1)
	var speed_roll := rng.randf()
	if speed_roll < 0.15:
		_speed = rng.randf_range(16.0, 35.0)
	elif speed_roll < 0.85:
		_speed = rng.randf_range(55.0, 120.0)
	else:
		_speed = rng.randf_range(240.0, 420.0)
	_front = -delay * _speed
	_along = Vector2.DOWN if across_route else Vector2.RIGHT
	if reverse:
		_along = -_along
	_across = Vector2(-_along.y, _along.x)
	_origin = Vector2(area.get_center()) - (_along * _length + _across * _span) * 0.5
	for x in range(area.position.x, area.end.x + 1, STEP):
		for z in range(area.position.y, area.end.y + 1, STEP):
			# Every chunk density shares the 8 m grid. Straighten boundary
			# midpoints to match neighbouring patches and the cut terrain.
			var h := terrain.sample_height(-x, z)
			if (x == area.position.x or x == area.end.x) and z % 8 != 0:
				h = (terrain.sample_height(-x, z - STEP) + terrain.sample_height(-x, z + STEP)) * 0.5
			elif (z == area.position.y or z == area.end.y) and x % 8 != 0:
				h = (terrain.sample_height(-x - STEP, z) + terrain.sample_height(-x + STEP, z)) * 0.5
			_height.append(h)
			_normals.append(terrain.sample_normal(-x, z))

	_shape(rng, flank)
	# Forks and islands already use the inner strip for their own banks.
	if intersect and _island_sand.is_empty():
		_plan_crossing(rng, delay, simultaneous)
	_sand.resize((_length + 1) * _stride)
	_stone.resize((_length + 1) * LAYERS.size() * 2)
	_lips = Image.create(4, _length + 1, false, Image.FORMAT_RGBAF)
	_write_rows(0, _length)
	_lip_texture = ImageTexture.create_from_image(_lips)
	var wall := rock.duplicate() as ShaderMaterial
	wall.set_shader_parameter("lips", _lip_texture)
	wall.set_shader_parameter("across", Vector2(-_across.x, _across.y))
	_build_mesh(_surface, _sand, _stride, terrain.sand_material, true)
	_build_mesh(_cliffs, _stone, LAYERS.size() * 2, wall, false)
	var curtain := QuadMesh.new()
	curtain.subdivide_depth = 12
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://shaders/rift_cascade.gdshader")
	shader.set_shader_parameter("lips", _lip_texture)
	shader.set_shader_parameter("across", Vector2(-_across.x, _across.y))
	shader.set_shader_parameter("spacing", FALL_SPACING)
	curtain.material = shader
	_falls.transform_format = MultiMesh.TRANSFORM_3D
	_falls.mesh = curtain
	_falls.instance_count = 2 * (_length / FALL_SPACING + 1)
	for slot in _falls.instance_count:
		_falls.set_instance_transform(slot, Transform3D.IDENTITY)
	_falls.custom_aabb = _cliffs.custom_aabb
	var streams := MultiMeshInstance3D.new()
	streams.multimesh = _falls
	# The shader fades the last stream at 280 m. Include the whole patch.
	streams.visibility_range_end = 280.0 + _falls.custom_aabb.size.length() * 0.5
	streams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(streams)
	if not _island_sand.is_empty():
		_island_top = ArrayMesh.new()
		_island_sides = ArrayMesh.new()
		_build_mesh(_island_top, _island_sand, ISLAND_STRIDE, terrain.sand_material, true)
		_build_mesh(_island_sides, _island_stone, LAYERS.size() * 2, wall, false)


static func pattern_for_roll(roll: int, level := 1) -> Pattern:
	var weights: Array = LEVELS[level - 1].weights
	for i in weights.size():
		roll -= weights[i]
		if roll < 0:
			return i as Pattern
	return Pattern.LIGHTNING


func _shape(rng: RandomNumberGenerator, flank: int) -> void:
	var tuning: Dictionary = LEVELS[difficulty - 1]
	pattern = pattern_for_roll(rng.randi_range(0, 99), difficulty)
	var branching := pattern in [Pattern.FORK, Pattern.LIGHTNING]
	var trim := rng.randf_range(0.0, 0.18 if _length >= 180 or flank != 0 else 0.46)
	if branching:
		trim *= 0.4
	_first = roundi(_length * trim * rng.randf())
	_last = _length - roundi(_length * trim) + _first
	_source = _first
	var start := rng.randf_range(0.2, 0.8) * _span
	var end := _span - start + rng.randf_range(-8.0, 8.0)
	if flank != 0:
		start = 21.0 if flank > 0 else _span - 21.0
		end = rng.randf_range(0.32, 0.68) * _span
	var phase := rng.randf_range(0.0, TAU)
	var turns := rng.randf_range(0.85, 1.6) + _length / 260.0
	var amplitude := minf(_span * 0.23, 28.0)
	var width := rng.randf_range(4.0, 19.0)
	var bias := rng.randf_range(-0.18, 0.18)
	var kink := rng.randf_range(0.22, 0.78)
	var shift := rng.randf_range(-amplitude, amplitude) if rng.randf() < 0.24 else 0.0
	var maw_peak := rng.randf_range(0.36, 0.64)
	var island_min_length := 40 if difficulty == 3 else 58
	var island: bool = pattern == Pattern.MAW and _last - _first >= island_min_length and rng.randf() < tuning.island
	if island or branching:
		_island_sand.resize((_length + 1) * ISLAND_STRIDE)
		_island_stone.resize((_length + 1) * LAYERS.size() * 2)
	var corners := PackedFloat32Array()
	for j in rng.randi_range(4, 7):
		corners.append(amplitude * rng.randf_range(0.42, 1.0) * (-1 if j % 2 else 1))
	var jitter := 0.0
	for i in _length + 1:
		var t := clampf(float(i - _first) / (_last - _first), 0.0, 1.0)
		var centre := lerpf(start, end, t)
		var diameter := width * (1.0 + 0.21 * sin(phase + i * 0.13))
		var belly := smoothstep(0.0, maw_peak, t) * (1.0 - smoothstep(maw_peak, 1.0, t))
		match pattern:
			Pattern.SPLIT:
				centre += sin(phase + i * 0.17) * 1.6
			Pattern.SERPENT:
				centre = lerpf(centre, _span * 0.5, 0.6) + amplitude * sin(phase + t * TAU * turns)
			Pattern.FRACTURE:
				var u := t * (corners.size() - 1)
				var j := mini(floori(u), corners.size() - 2)
				centre = lerpf(centre, _span * 0.5, 0.65) + lerpf(corners[j], corners[j + 1], u - j)
			Pattern.MAW:
				# Keep the shoulders broad enough for a chain of landing spots.
				diameter = 7.0 + 25.0 * sqrt(belly) if difficulty == 3 else 3.0 + 22.0 * belly
				centre += 3.0 * sin(phase + t * TAU)
			Pattern.FORK:
				centre = lerpf(centre, _span * 0.5, 0.65) + 2.0 * sin(phase + i * 0.13)
				diameter = lerpf(14.0, 8.0, smoothstep(0.3, 0.65, t))
			Pattern.LIGHTNING:
				var zig := absf(fmod(phase + i * 0.105, 2.0) - 1.0)
				centre = lerpf(centre, _span * 0.5, 0.7) + (zig - 0.5) * 9.0
				diameter = 6.0 + 1.8 * sin(phase + i * 0.32)
		jitter = jitter * 0.6 + rng.randf_range(-1.1, 1.1)
		centre += shift * smoothstep(kink - 0.06, kink + 0.06, t) + jitter
		var share := clampf(0.5 + bias + 0.1 * sin(i * 0.19) + rng.randf_range(-0.06, 0.06), 0.23, 0.77)
		var taper := smoothstep(0.0, 9.0, mini(i - _first, _last - i))
		diameter = clampf(diameter * rng.randf_range(0.91, 1.09) * tuning.width, 3.0, minf(tuning.cap, _span - 4.0)) * taper
		var banks := Vector2(share, 1.0 - share) * diameter
		var margin := minf(10.0, _span - maxf(banks.x, banks.y) - 2.0)
		centre = clampf(centre, maxf(margin, banks.x + 2.0), _span - maxf(margin, banks.y + 2.0))
		_centres.append(snappedf(centre, STEP) if i == 0 or i == _length else centre)
		_widths.append(banks)
		if island:
			var radius := 4.5 * (1.0 - smoothstep(0.025, 0.15, absf(t - maw_peak)))
			_island_radius.append(minf(radius, diameter * 0.23))
	if island and difficulty == 3:
		_plan_maw_islands(rng.state, maw_peak)
	if branching:
		_plan_branches(rng)


func _plan_maw_islands(seed_value: int, peak: float) -> void:
	# Keep a single island unless the broad centre can fit two landing pads
	# and a genuinely open channel between them.
	const MIN_WIDTH := 26.0
	const ISLAND_SCALE := 3.0
	const BANK_GAP := 4.0
	const MIN_LENGTH := 10
	const CHANNEL := 6
	var first := _first + roundi((_last - _first) * peak)
	var last := first
	while first > _first and _widths[first - 1].x + _widths[first - 1].y >= MIN_WIDTH:
		first -= 1
	while last < _last and _widths[last + 1].x + _widths[last + 1].y >= MIN_WIDTH:
		last += 1
	var capacity := mini(7, (last - first + CHANNEL) / (MIN_LENGTH + CHANNEL))
	if capacity < 2:
		return
	# Local randomness keeps the rest of the field unchanged.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var count := rng.randi_range(maxi(2, capacity - 1), capacity)
	# Let the larger islands extend into the shoulders.
	while first > _first and _widths[first - 1].x + _widths[first - 1].y >= 18.0:
		first -= 1
	while last < _last and _widths[last + 1].x + _widths[last + 1].y >= 18.0:
		last += 1
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	var generous := rng.randi_range(0, count - 1)
	_island_radius.fill(0.0)
	_island_offset.resize(_length + 1)
	for n in count:
		var begin := first + n * (last - first + CHANNEL) / count
		var end := first + (n + 1) * (last - first + CHANNEL) / count - CHANNEL
		var half_length := minf((end - begin) * 0.5, ISLAND_SCALE * rng.randf_range(6.0, 11.0))
		var center := rng.randf_range(begin + half_length, end - half_length)
		var radius := rng.randf_range(5.0, 6.5) if n == generous else rng.randf_range(2.6, 4.8)
		var offset := side * rng.randf_range(3.0, 6.0)
		var phase := rng.randf_range(0.0, TAU)
		# Anchor each island independently of the jagged bank noise.
		var anchor := 0.0
		for row in range(roundi(center) - 2, roundi(center) + 3):
			anchor += (_centres[row] + (_widths[row].y - _widths[row].x) * 0.5) / 5.0
		for i in range(begin, end + 1):
			var u := (i - center) / half_length
			if absf(u) >= 1.0:
				continue
			var envelope := sqrt(1.0 - u * u)
			var available := (_widths[i].x + _widths[i].y) * 0.5 - BANK_GAP
			var width := minf(available, ISLAND_SCALE * radius * envelope * (1.0 + 0.10 * sin(phase + 7.0 * u)))
			var room := available - width
			_island_radius[i] = width
			var midpoint := _centres[i] + (_widths[i].y - _widths[i].x) * 0.5
			var target := anchor + offset + 0.7 * sin(phase + u * 3.0)
			_island_offset[i] = clampf(target - midpoint, -room, room)
		side = -side


func _plan_crossing(rng: RandomNumberGenerator, delay: float, simultaneous: bool) -> void:
	_island_sand.resize((_length + 1) * ISLAND_STRIDE)
	_island_stone.resize((_length + 1) * LAYERS.size() * 2)
	_cross_speed = rng.randf_range(48.0, 145.0)
	_cross_front = -_cross_speed * (delay + (0.0 if simultaneous else rng.randf_range(0.18, 0.85)))
	_collapse = rng.randf_range(3.0, 7.5) if rng.randf() < LEVELS[difficulty - 1].collapse else 0.0
	var meet := roundi(lerpf(_first, _last, rng.randf_range(0.38, 0.62)))
	var side := 1.0 if _centres[_last] < _centres[_first] else -1.0
	var angle := side * rng.randf_range(0.72, 1.45)
	var radius := rng.randf_range(3.0, 8.5)
	var phase := rng.randf_range(0.0, TAU)
	var jitter := 0.0
	for i in _length + 1:
		# Approach from the opposite end, sweeping through the primary path.
		var d := float(i - meet)
		var z := _centres[meet] + angle * d
		jitter = jitter * 0.58 + rng.randf_range(-1.0, 1.0)
		var bend := sin(phase + i * 0.094) * 4.5 + jitter
		z = lerpf(z, clampf(z, 14.0, _span - 14.0) + bend, smoothstep(0.0, 10.0, absf(d)))
		z = clampf(z, 10.0, _span - 10.0)
		_cross_centres.append(snappedf(z, STEP) if i == 0 or i == _length else z)
		var width := radius * smoothstep(0.0, 12.0, mini(i, _length - i))
		_cross_widths.append(Vector2(rng.randf_range(0.78, 1.14), rng.randf_range(0.78, 1.14)) * width)


func _plan_branches(rng: RandomNumberGenerator) -> void:
	var tuning: Dictionary = LEVELS[difficulty - 1]
	_branches.resize(_length + 1)
	var fork := pattern == Pattern.FORK
	var count := 1 if fork else clampi((_last - _first) / 20, 3, 6)
	var bank := rng.randi_range(0, 1)
	var start := _first + roundi((_last - _first) * (rng.randf_range(0.3, 0.5) if fork else 0.1))
	for n in count:
		var root := start + n * (_last - start) / count
		var stop := start + (n + 1) * (_last - start) / count
		var tip := stop - (1 if fork else maxi(3, roundi((stop - root) * 0.22)))
		var reach := minf(_span * 0.42, rng.randf_range(28.0, 48.0) if fork else rng.randf_range(11.0, 26.0))
		reach *= tuning.reach
		var side := bank * 2 - 1
		var phase := rng.randf_range(0.0, TAU)
		for i in range(root, stop):
			var t := minf(1.0, float(i - root) / (tip - root))
			var branch := Branch.new()
			branch.root = root
			branch.bank = bank
			# Let the main arm peel away from the second one to form a Y.
			if fork:
				var shift := reach * 0.48 * t
				var left := maxf(11.0, _widths[i].x + 1.5) if difficulty > 1 else 11.0
				var right := maxf(11.0, _widths[i].y + 1.5) if difficulty > 1 else 11.0
				_centres[i] = clampf(_centres[i] - side * shift, left, _span - right)
			var space := (_centres[i] if bank == 0 else _span - _centres[i]) - _widths[i][bank] - 1.5
			var zigzag := sin(phase + i * 0.57) * (1.2 if fork else 2.2)
			branch.width = (8.5 if fork else 3.6) * rng.randf_range(0.84, 1.12) * (1.0 - smoothstep(0.56, 1.0, t))
			branch.width = minf(branch.width * tuning.branch_width, space * 0.65)
			branch.gap = clampf(reach * t + zigzag * smoothstep(0.0, 0.3, t), 0.0, space - branch.width)
			# Close each tip fully before folding the intact strip back into the bank.
			branch.gap *= 1.0 - smoothstep(tip, stop, i)
			_branches[i] = branch
		bank = 1 - bank


func protect_entry(entry: Vector2, exit: Vector2) -> void:
	# Project the board's initial path into this patch's axes. Include the
	# neighbouring metre samples so interpolated lips cannot cut the runway.
	var a := entry - _origin
	var b := exit - _origin
	var along := Vector2(a.dot(_along), b.dot(_along))
	var across := Vector2(a.dot(_across), b.dot(_across))
	var low := minf(across.x, across.y)
	var high := maxf(across.x, across.y)
	_entry_scale.resize(_length + 1)
	_entry_scale.fill(1.0)
	for i in range(maxi(0, floori(minf(along.x, along.y)) - 10),
			mini(_length, ceili(maxf(along.x, along.y)) + 10) + 1):
		var reach := _widths[i]
		var branch: Branch = null if _branches.is_empty() else _branches[i]
		if branch != null:
			reach[branch.bank] += branch.gap + branch.width
		var left := _centres[i] - reach.x
		var right := _centres[i] + reach.y
		if not _cross_centres.is_empty():
			left = minf(left, _cross_centres[i] - _cross_widths[i].x)
			right = maxf(right, _cross_centres[i] + _cross_widths[i].y)
		var distance := maxf(maxf(low - right, left - high),
				maxf(minf(along.x, along.y) - i, i - maxf(along.x, along.y)))
		_entry_scale[i] = smoothstep(4.0, 10.0, distance)


func start_ahead(rider: Vector3, velocity: Vector3, offset: float) -> void:
	# Start the first transverse crack near the projected line, then let it
	# spread independently. Avoid the tapered ends of the preview mesh.
	var best := INF
	for i in range(_first + 9, _last - 8):
		var point := _origin + _along * i + _across * _centres[i]
		var seconds := (-point.x - rider.x) / velocity.x
		var error := absf(point.y - (rider.z + velocity.z * seconds + offset))
		if error < best:
			best = error
			_source = i


func start_beside(rider: Vector3) -> void:
	# The two flanking tears run west. Split outward from the rider's row.
	_source = clampi(roundi(-rider.x - _origin.x), _first + 5, _last - 5)


func _branch_distance(i: int) -> float:
	var branch := _branches[i]
	return absi(_source - branch.root) + Vector2(i - branch.root, branch.gap).length()


func schedule_eruptions(geology: Node3D) -> void:
	if not _branches.is_empty():
		for i in _length + 1:
			if _branches[i] != null:
				_branch_end = maxf(_branch_end, _branch_distance(i))
	# Sample the same propagation distances as the mesh, after the opening
	# source is locked. Both tips of a bidirectional rupture get their own spray.
	var normal := Vector2(-_across.x, _across.y)
	for i in range(2, _length - 1, 2):
		var row := _origin + _along * i
		if i > _first and i < _last:
			var p := row + _across * _centres[i]
			var time := (absi(i - _source) - _front) / _speed
			var size := clampf((_widths[i].x + _widths[i].y) / 14.0, 0.45, 1.25)
			geology.emit_at(Vector3(-p.x, _ground(p), p.y), normal, time, size)
		if not _cross_centres.is_empty():
			var p := row + _across * _cross_centres[i]
			var time := (_length - i - _cross_front) / _cross_speed
			geology.emit_at(Vector3(-p.x, _ground(p), p.y), normal, time, 0.85)
		if not _branches.is_empty() and _branches[i] != null:
			var b := _branches[i]
			if b.width > 0.5:
				var offset := (_widths[i][b.bank] + b.gap + b.width * 0.5) * (b.bank * 2 - 1)
				var p := row + _across * (_centres[i] + offset)
				geology.emit_at(Vector3(-p.x, _ground(p), p.y), normal, (_branch_distance(i) - _front) / _speed, 0.6)


func distance_to_area(point: Vector2) -> float:
	return point.distance_to(point.clamp(Vector2(_area.position), Vector2(_area.end)))


func advance() -> void:
	var old_front := _front
	var old_cross := _cross_front
	_front += _speed * pending
	_cross_front += _cross_speed * pending
	pending = 0.0
	if _front <= 0.0 and _cross_front <= 0.0:
		return
	var crossing := not _cross_centres.is_empty()
	var finish := maxf(_branch_end, maxi(_source - _first, _last - _source)) + TRAIL
	finished = _front >= finish and (not crossing or _cross_front >= _length + TRAIL)
	if not crossing and _branches.is_empty() and _source == _first:
		var begin := maxi(_first, _first + floori(old_front - TRAIL))
		var end := mini(_last, _first + ceili(_front))
		if begin <= end:
			_refresh_rows(begin, end)
			_lip_texture.update(_lips)
		return
	# Coalesce only rows touched by a moving front since the previous upload.
	var first := -1
	for i in _length + 1:
		var distance := absi(i - _source)
		var dirty := i >= _first and i <= _last and _front > distance and old_front < distance + TRAIL
		if not dirty and crossing:
			dirty = _cross_front > _length - i and old_cross < _length - i + TRAIL
		if not dirty and not _branches.is_empty() and _branches[i] != null:
			var branch_distance := _branch_distance(i)
			dirty = _front > branch_distance and old_front < branch_distance + 12.0
		if dirty:
			if first < 0:
				first = i
		elif first >= 0:
			_refresh_rows(first, i - 1)
			first = -1
	if first >= 0:
		_refresh_rows(first, _length)
	_lip_texture.update(_lips)


func _refresh_rows(first: int, last: int) -> void:
	_write_rows(first, last)
	_upload(_surface, _sand, _stride, first, last)
	if _island_top != null:
		_upload(_island_top, _island_sand, ISLAND_STRIDE, first, last)


func _ground(point: Vector2) -> float:
	var grid := (point - Vector2(_area.position)) / STEP
	var stride := _area.size.y / STEP + 1
	var col := mini(floori(grid.x), _area.size.x / STEP - 1)
	var row := mini(floori(grid.y), stride - 2)
	var dx := grid.x - col
	var dz := grid.y - row
	var a := col * stride + row
	var b := a + stride
	if dx > dz:
		return _height[a] * (1.0 - dx) + _height[b] * (dx - dz) + _height[b + 1] * dz
	return _height[a] * (1.0 - dz) + _height[a + 1] * (dz - dx) + _height[b + 1] * dx


static func _spread(age: float) -> float:
	return 0.16 * smoothstep(0.0, 4.0, age) + 0.84 * smoothstep(1.0, TRAIL, age)


func _merge_row(i: int, start: Vector2, main: Vector2, opening: float) -> Vector2:
	var growth := _spread(_cross_front - (_length - i)) * opening
	var second := Vector2.ONE * _cross_centres[i] + Vector2(-1, 1) * _cross_widths[i] * growth
	# Union of two open intervals. Only a positive gap gets a sand cap and walls.
	var left := minf(main.x, second.x)
	var right := maxf(main.y, second.y)
	var inner_left := minf(main.y, second.y)
	var inner_right := maxf(main.x, second.x)
	var gap := inner_right - inner_left
	_write_island(i, start, (inner_left + inner_right) * 0.5, maxf(gap * 0.5, 0.0))
	if gap < 0.0:
		var slump := _collapse * smoothstep(0.0, 6.0, -gap)
		left = maxf(1.5, left - slump)
		right = minf(_span - 1.5, right + slump)
	return Vector2(left, right)


func _rim(vertices: PackedVector3Array, index: int, stride: int, weight: float) -> float:
	var p := vertices[index].lerp(vertices[index + stride], weight)
	return (Vector2(-p.x, p.z) - _origin).dot(_across)


# Use the live mesh so collision follows the opening front and intact strips between cuts.
func gap_at(pos: Vector3) -> Vector3:
	var local := Vector2(-pos.x, pos.z) - _origin
	var d := local.dot(_along)
	if d < 0.0 or d >= _length:
		return Vector3.INF
	var row := floori(d)
	var t := d - row
	var v := local.dot(_across)
	var mid := row * _stride + _stride / 2
	var lo := _rim(_sand, mid - 1, _stride, t)
	var hi := _rim(_sand, mid, _stride, t)
	if not _island_sand.is_empty():
		var base := row * ISLAND_STRIDE
		var left := _rim(_island_sand, base, ISLAND_STRIDE, t)
		var right := _rim(_island_sand, base + ISLAND_STRIDE - 1, ISLAND_STRIDE, t)
		if right - left > 0.001:
			if v < left:
				hi = minf(hi, left)
			else:
				lo = maxf(lo, right)
	if v <= lo + 0.15 or v >= hi - 0.15:
		return Vector3.INF
	var center := _origin + _along * d + _across * (lo + hi) * 0.5
	return Vector3(-center.x, pos.y, center.y)


func _write_rows(first: int, last: int) -> void:
	var initializing := _surface.get_surface_count() == 0
	for i in range(first, last + 1):
		var age := _front - absi(i - _source)
		var opening := 1.0 if _entry_scale.is_empty() else _entry_scale[i]
		var spread := _spread(age) * opening if i >= _first and i <= _last else 0.0
		var start := _origin + _along * i
		var branch: Branch = null if _branches.is_empty() else _branches[i]
		var rims := Vector2.ONE * _centres[i] + Vector2(-1, 1) * _widths[i] * spread
		if not _cross_centres.is_empty():
			rims = _merge_row(i, start, rims, opening)
		elif not _island_radius.is_empty():
			var middle := _centres[i] + (_widths[i].y - _widths[i].x) * spread * 0.5
			if not _island_offset.is_empty():
				middle += spread * _island_offset[i]
			_write_island(i, start, middle, spread * _island_radius[i])
		elif not _branches.is_empty():
			var middle := _centres[i]
			var radius := 0.0
			if branch != null:
				var growth := smoothstep(0.0, 12.0, _front - _branch_distance(i)) * opening
				radius = 0.5 * branch.gap * growth
				rims[branch.bank] += (branch.bank * 2 - 1) * (branch.gap + branch.width) * growth
				middle += (branch.bank * 2 - 1) * (_widths[i][branch.bank] * spread + radius)
			_write_island(i, start, middle, radius)
		for bank in 2:
			var rim := rims[bank]
			var edge := start + _across * rim
			var lip := _ground(edge)
			var vertex := Vector3(-edge.x, lip, edge.y)
			_lips.set_pixel(bank, i, Color(vertex.x, vertex.y, vertex.z, spread))
			var base := i * _stride + bank * (_stride / 2)
			# Banks only widen. Interior grid vertices stay fixed until the lip reaches them.
			if initializing:
				for j in _stride / 2:
					var pos := start + _across * (j * STEP)
					_sand[base + j] = Vector3(-pos.x, _ground(pos), pos.y)
			var low := ceili(rim / STEP) if bank == 0 else 0
			var high := _stride / 2 if bank == 0 else floori(rim / STEP) + 1
			for j in range(low, high):
				_sand[base + j] = vertex
			if initializing:
				for j in LAYERS.size():
					var index := i * LAYERS.size() * 2 + (j if bank == 0 else 2 * LAYERS.size() - 1 - j)
					_stone[index] = vertex - Vector3.UP * LAYERS[j]


func _write_island(i: int, start: Vector2, middle: float, radius: float) -> void:
	# Keep the cap at dune height. Both inner walls share its outer vertices.
	var base := i * ISLAND_STRIDE
	if radius <= 0.0:
		# All eleven vertices coincide before a fork opens or after a merge.
		var p := start + _across * middle
		var edge := Vector3(-p.x, _ground(p), p.y)
		for j in ISLAND_STRIDE:
			_island_sand[base + j] = edge
	else:
		for j in ISLAND_STRIDE:
			var v := middle + radius * (2.0 * j / (ISLAND_STRIDE - 1) - 1.0)
			var p := start + _across * v
			_island_sand[base + j] = Vector3(-p.x, _ground(p), p.y)
	for bank in 2:
		var lip := _island_sand[base + bank * (ISLAND_STRIDE - 1)]
		_lips.set_pixel(2 + bank, i, Color(lip.x, lip.y, lip.z, radius))
	if _lip_texture != null:
		return
	for j in LAYERS.size() * 2:
		var edge := base if j < LAYERS.size() else base + ISLAND_STRIDE - 1
		var depth: float = LAYERS[mini(j, 2 * LAYERS.size() - 1 - j)]
		var point := _island_sand[edge]
		# Outside the island, collapse the strip on the chasm floor.
		if radius <= 0.0:
			point.y -= 43.0
		else:
			point.y -= depth
		_island_stone[i * LAYERS.size() * 2 + j] = point


func _build_mesh(mesh: ArrayMesh, points: PackedVector3Array, stride: int, material: Material, top: bool) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var indices := PackedInt32Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var wall_data := PackedVector2Array()
	for i in points.size():
		var j := i % stride
		if top:
			var grid := Vector2(-points[i].x - _area.position.x, points[i].z - _area.position.y) / STEP
			var pitch := _area.size.y / STEP + 1
			var x := mini(floori(grid.x), _area.size.x / STEP - 1)
			var z := mini(floori(grid.y), pitch - 2)
			var a := x * pitch + z
			var b := a + pitch
			var left := _normals[a].lerp(_normals[a + 1], grid.y - z)
			var right := _normals[b].lerp(_normals[b + 1], grid.y - z)
			normals.append(left.lerp(right, grid.x - x).normalized())
		else:
			var row := i / stride
			var layer := mini(j, stride - 1 - j)
			var depth: float = LAYERS[layer]
			var bank := int(j >= LAYERS.size())
			var recess := 0.0
			if mesh == _cliffs:
				recess = (bank * 2 - 1) * minf(1.0, depth) * (0.55 * sin(row * 0.7 + layer) + 0.35 * sin(row * 1.71 - layer))
			else:
				bank += 2
			wall_data.append(Vector2(bank, recess))
			uv.append(Vector2(row, depth))
		if i + stride >= points.size() or j == stride - 1 or (mesh == _surface and j == stride / 2 - 1):
			continue
		indices.append_array(PackedInt32Array([i, i + 1, i + stride, i + stride, i + 1, i + stride + 1]))
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = indices
	if top:
		arrays[Mesh.ARRAY_NORMAL] = normals
	else:
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = wall_data
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	mesh.custom_aabb = mesh.get_aabb().grow(16.0) if top else _surface.custom_aabb.expand(_surface.custom_aabb.position - Vector3.UP * 43.0)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	if not top:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.layers |= TerrainManager.GROUND_LIGHT_MASK
	add_child(part)


func _upload(mesh: ArrayMesh, points: PackedVector3Array, stride: int, first: int, last: int) -> void:
	var offset := first * stride
	mesh.surface_update_vertex_region(0, offset * 12, points.slice(offset, (last + 1) * stride).to_byte_array())
