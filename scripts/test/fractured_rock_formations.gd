extends "res://scripts/test/badlands_rock_mesh.gd"

## Each chunk owns a builder. Reuse the canyon cross sections, but expose
## the beds all the way around a block and let displaced pieces settle
## on the same inclined surface. Local X runs along the fault.
const Canyon := preload("res://scripts/test/canyons_rocks.gd")
const FLAKE := [-1.6, 1.08, 0.13, 1.02, 0.79, 0.93, 1.0, 0.75]
var _wear := FastNoiseLite.new()
var _skyline := PackedInt32Array()
var _horizon := PackedInt32Array()
var span := PackedVector3Array()


func _lods(error_m: float) -> Dictionary:
	return {error_m: _distant, error_m * 3.0: _skyline, error_m * 7.0: _horizon}


func contact_faces() -> PackedVector3Array:
	return silhouette(_skyline)


func add_site(placement: Transform3D, site_seed: int, tall: bool, ground: Callable) -> void:
	_rng.seed = hash(Vector2i(site_seed, 1357))
	_wear.seed = site_seed
	_wear.frequency = 1.0
	_wear.fractal_octaves = 2
	var first := _points.size()
	var variant := _rng.randi_range(0, 5)
	var side := -1.0 if _rng.randf() < 0.5 else 1.0
	var dip := Vector2(_rng.randf_range(-0.32, -0.06), _rng.randf_range(-0.23, 0.19))
	var width := placement.basis.x.length()
	var columns := clampi(8 * roundi(width * 0.82), 40, 96)
	var center := Vector3(-0.12, 0, -0.17 * side)
	var span := Vector3(0.79, 1.0, 0.77)
	if variant == 0 or variant == 3:
		# A tilted slab runs back into the sand at one end.
		dip.x -= 0.24
		span = Vector3(0.97, 0.74, 0.66)
		center.x = 0.0
	elif variant == 1 or variant == 4:
		# A through-going fault has dropped one side of the bed.
		center.x = -0.35
		span.x = 0.52
		_block(Vector3(0.45, 0.0, 0.06), Vector3(0.51, _rng.randf_range(0.40, 0.83), 0.76),
				dip * 0.6, variant, 40, 3)
	_block(center, span, dip, variant, columns, 5 if tall else 3)

	# Slipped lengths of the exposed face settle at different heights.
	var heel := _rng.randf_range(-0.48, 0.08)
	_block(Vector3(heel, 0, side * 0.65), Vector3(0.54, _rng.randf_range(0.22, 0.52), 0.49),
			Vector2(dip.x, -side * 0.44), (variant + 2) % 6, 28, 2)
	_talus(placement, ground, side)
	_transform_block(first, placement)


# A narrow surviving bed between two matching lips. Flare the feet into
# the cliffs and let the softer underside recede in the middle. The upper
# edge stays intact in the shadow, collision and distant meshes.
func add_span(a: Vector3, b: Vector3) -> void:
	span = PackedVector3Array([a, b])
	_rng.seed = hash(span)
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.UP).normalized()
	var width := _rng.randf_range(4.2, 6.3)
	var profile := PackedVector2Array([Vector2(1, -0.16), Vector2(0.91, -0.025),
			Vector2(0.73, 0.0), Vector2(0.17, 0.01), Vector2(-0.65, 0.0),
			Vector2(-0.95, -0.06), Vector2(-1.0, -0.22), Vector2(-0.76, -0.4),
			Vector2(-0.85, -0.7), Vector2(-0.55, -0.95), Vector2(0, -1),
			Vector2(0.74, -0.88), Vector2(0.79, -0.56), Vector2(0.7, -0.34)])
	var rings: Array[PackedVector3Array] = []
	var shades := PackedFloat32Array()
	var bend := _rng.randf_range(-2.2, 2.2)
	for i in range(-2, 15):
		var t := i / 12.0
		var crown := 4.0 * t * (1.0 - t)
		var center := a.lerp(b, t) + side * (bend * crown)
		center.y += 0.83 * crown + 0.14
		var foot := pow(1.0 - crown, 1.6)
		var depth := 3.4 + 8.4 * foot + _rng.randf_range(-0.48, 0.62)
		var shoulder := width * (1.0 + 0.37 * foot) * _rng.randf_range(0.89, 1.09)
		var ring := PackedVector3Array()
		for point in profile:
			var x := point.x * shoulder * _rng.randf_range(0.91, 1.09)
			var y := point.y * depth * _rng.randf_range(0.88, 1.12)
			ring.append(center + side * x + Vector3.UP * y)
			shades.append(lerpf(0.31, 1.0, smoothstep(-0.98, -0.1, point.y)))
		rings.append(ring)
	var start := _points.size()
	sweep(rings, shades, 0.0, true)
	_connect(_skyline, start, profile.size(), rings.size(), true, 1, 1)
	_connect(_horizon, start, profile.size(), rings.size(), true, 2, 2)


# A hard basalt dyke exposed along the compressed bank. The same rake
# runs through a group, but each column has broken at a different height.
# UV.y marks fresh basalt faces for the shared chunk material.
func add_teeth(placement: Transform3D, site_seed: int, ground: Callable) -> void:
	_rng.seed = hash(Vector2i(site_seed, 1543))
	var first := _points.size()
	var start := _distant.size()
	var rake := _rng.randf_range(0.48, 1.36)
	var crown := _rng.randf_range(-0.46, 0.46)
	var width := _rng.randf_range(0.18, 0.31)
	var profile := [-1.2, 1.28, -0.06, 1.12, 0.12, 1.15, 0.35, 0.98, 0.52, 0.96,
			0.54, 0.79, 0.57, 0.93, 0.76, 0.87, 0.91, 0.78, 1.0, 0.58]
	for row in 2:
		var x := -0.87 + width * row
		while x < 0.91:
			var p := Vector3(x, 0, _rng.randf_range(-0.23, 0.16) + 0.48 * row)
			var foot := placement * p
			var y: float = ground.call(foot)
			var w := width * _rng.randf_range(0.79, 1.23)
			x += w * _rng.randf_range(1.37, 1.82)
			if not is_finite(y):
				continue
			p.y = (y - foot.y) / placement.basis.y.y
			var height := (1.21 - 0.67 * absf(crown - p.x)) * _rng.randf_range(0.66, 1.27)
			height *= 1.0 if row == 0 else 0.47
			var size := Vector3(w, height, w * _rng.randf_range(1.23, 2.07))
			var bevel := _rng.randf_range(0.35, 0.83)
			profile[-1] = bevel
			profile[-3] = bevel + 0.12
			rock(p, size, profile, _rng.randi_range(6, 8), rake * height,
					_rng.randf_range(-0.21, 0.11), 1.0, _rng.randf_range(-0.30, 0.30))
	_skyline.append_array(_distant.slice(start))
	_horizon.append_array(_distant.slice(start))
	_talus(placement, ground, 1.0)
	_transform_block(first, placement)


func _transform_block(first: int, placement: Transform3D) -> void:
	for i in range(first, _points.size()):
		# Before tilt and scale, encode distance below the crown in the
		# fractional part of the basalt flag. Texture projection is world-space.
		_tones[i].y += 0.25 * (1.0 - clampf(_points[i].y / 0.75, 0.0, 1.0))
		_points[i] = placement * _points[i]


# Keep the course lip and its shadow together even on short exposures.
# Each six-row section ends on the upper face of a resistant bed.
static func _beds(variant: int, count: int) -> PackedVector3Array:
	var rows := Canyon._courses(variant)
	if count == 5:
		return rows
	var end := 2 + count * 6
	var factor := 0.95 / rows[end].x
	var profile := rows.slice(0, end + 1)
	for i in range(3, profile.size()):
		var p := profile[i]
		p.x *= factor
		profile[i] = p
	profile.append_array(rows.slice(-4))
	return profile


# Joints stay aligned with columns of both reduced meshes. Each has a
# deep core and broken shoulders, with a different throw across the seam.
func _fractures(cols: int) -> PackedVector2Array:
	var joints := PackedVector2Array()
	joints.resize(cols)
	var interval := 0
	var offset := _rng.randf_range(-0.10, 0.10)
	while interval < cols:
		var length := mini(4 * _rng.randi_range(2, 4), cols - interval)
		var width := _rng.randf_range(1.6, 3.1)
		var depth := _rng.randf_range(0.09, 0.31)
		var ledge := _rng.randf_range(-0.15, 0.09)
		for j in length:
			var groove := 1.0 - smoothstep(0.0, width, float(mini(j, length - j)))
			joints[interval + j] = Vector2(depth * groove, lerpf(offset, ledge, smoothstep(0.0, 2.0, j)))
		offset = ledge
		interval += length
	return joints


func _block(center: Vector3, size: Vector3, dip: Vector2, variant: int, cols: int, beds: int) -> void:
	var profile := _beds(variant, beds)
	var joints := _fractures(cols)
	var outline := PackedVector2Array()
	var phase := _rng.randf_range(-10.0, 10.0)
	var retreat := _rng.randf_range(0.23, 0.61)
	var bank := Vector2.from_angle(phase)
	var rake := Vector2(_rng.randf_range(-0.22, 0.17), _rng.randf_range(-0.14, 0.16))
	for i in cols:
		var v := Vector2.from_angle(TAU * i / cols)
		var radius := 0.92 + 0.13 * sin(phase + 3.0 * TAU * i / cols)
		var p := v * radius / pow(maxf(absf(v.x), absf(v.y)), 0.66)
		p.y += 0.17 * p.x * sin(phase)
		outline.append(p)

	var rings: Array[PackedVector3Array] = []
	var shades := PackedFloat32Array()
	for row in profile:
		var ring := PackedVector3Array()
		var h := row.x
		var exposed := smoothstep(-0.56, 0.12, h)
		var crown := smoothstep(0.95, 1.0, h)
		var top := smoothstep(0.81, 0.99, h)
		var throw_scale := 0.08 * h + 0.64 * smoothstep(0.55, 0.96, h)
		for i in cols:
			var edge := outline[i]
			var q := edge + Vector2(phase, -phase)
			var ribs := _wear.get_noise_3d(q.x * 2.8, q.y * 2.8, h * 0.88)
			var flake := _wear.get_noise_3d(q.x * 13.0, q.y * 13.0, h * 8.0)
			var worn := smoothstep(-0.52, 0.51, _wear.get_noise_3d(q.x * 1.7, q.y * 1.7, h * 4.2))
			var split := joints[i].x * (0.81 + 0.42 * ribs)
			var shift := joints[i].y
			var shoulder := smoothstep(-0.25, 1.10, edge.dot(bank) + 0.29 * ribs) * retreat
			# Cut the soft beds back beneath a harder lip. Erosion gradually
			# takes out a bed across the block, leaving whole sections intact.
			var reach := lerpf(row.y, 1.09 - 0.24 * h, 0.87 * worn)
			reach += exposed * (0.21 * ribs + 0.061 * flake + shift - split)
			# Roll the last four rows onto the roof, retaining a wide cap.
			if h > 0.95:
				reach = 0.33 + 0.52 * row.y + (0.08 * ribs + shift - split * 0.69) * (1.0 - crown)
			reach *= 1.0 - shoulder * smoothstep(0.11, 0.91, h)
			var xz := edge * reach + rake * maxf(0, h)
			var y := h * 1.23 - 0.25 + dip.dot(xz) + 0.031 * ribs + 0.008 * flake
			y += throw_scale * (shift - 0.48 * split) * (1.0 - 0.43 * crown)
			y -= (0.075 * edge.length_squared() + 0.25 * shoulder) * top
			ring.append(center + size * Vector3(xz.x, y if h > -0.5 else -1.65, xz.y))
			var shade := lerpf(row.z, 1.0, 0.65 * worn) * (1.0 + 0.13 * flake - 1.9 * split * (1.0 - crown))
			shades.append(shade)
		rings.append(ring)

	var start := _points.size()
	sweep(rings, shades, 0.0)
	_connect(_skyline, start, cols, rings.size(), false, 4, 3)
	_connect(_horizon, start, cols, rings.size(), false, 8 if cols >= 64 else 4, 6)


func _talus(placement: Transform3D, ground: Callable, side: float) -> void:
	# Loose flakes gather in fans. Large fallen blocks keep their collision
	# and distant silhouette, gravel only appears near the rider.
	var aspect := placement.basis.x.length() / placement.basis.y.y
	for bank: float in [side, -side]:
		var heel := _rng.randf_range(-0.57, 0.57)
		for i in _rng.randi_range(9, 15):
			var large := i < 2
			var x := clampf(heel + _rng.randfn(0, 0.37), -1.14, 1.14)
			var reach := _rng.randf_range(0.86, 1.40) - 0.37 * x * x
			var w := _rng.randf_range(0.18, 0.34) if large else _rng.randf_range(0.036, 0.13)
			var p := Vector3(x, 0.0, bank * (reach - (0.18 if large else 0.0)))
			var anchor := placement * p
			var y: float = ground.call(anchor)
			if not is_finite(y):
				continue
			p.y = (y - anchor.y) / placement.basis.y.y
			var height := w * aspect * _rng.randf_range(0.31, 0.74)
			var start := _distant.size()
			rock(p, Vector3(w, height, w * 0.98), Canyon.PLATE if large else FLAKE,
					10 if large else 6, 0.14, _rng.randf_range(-0.41, 0.41), 0.0, _rng.randf_range(-0.61, 0.61))
			if large:
				_skyline.append_array(_distant.slice(start))
			else:
				_distant.resize(start)
