extends RefCounted

## Sweep a succession of irregular cross sections. All sections in a piece
## have the same vertex order, so the ridges can be followed through the beds.
var _points := PackedVector3Array()
var _tones := PackedVector2Array()
var _indices := PackedInt32Array()
var _distant := PackedInt32Array()
var _rng := RandomNumberGenerator.new()
var _surface: Array = []
var _levels: Dictionary = {}


func _init(id: int) -> void:
	_rng.seed = 9011 + id * 157


func finish(material: Material, error_m: float) -> ArrayMesh:
	prepare_surface(error_m)
	return upload(material)


# Streamed formations prepare their normals on the terrain worker. Keep the
# source indices unchanged for collision, placement and shadow outlines.
func prepare_surface(error_m: float) -> void:
	_surface.resize(Mesh.ARRAY_MAX)
	_surface[Mesh.ARRAY_VERTEX] = _points
	_surface[Mesh.ARRAY_TEX_UV] = _tones
	_surface[Mesh.ARRAY_INDEX] = _indices
	_levels = _lods(error_m)
	preload("res://scripts/materials/smooth_normals.gd").smooth_surface(_surface, _levels)


func upload(material: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _surface, [], _levels)
	mesh.surface_set_material(0, material)
	return mesh


func _lods(error_m: float) -> Dictionary:
	return {error_m: _distant}


func silhouette(indices: PackedInt32Array = _distant) -> PackedVector3Array:
	var faces := PackedVector3Array()
	faces.resize(indices.size())
	for i in faces.size():
		faces[i] = _points[indices[i]]
	return faces


## Profile pairs are (relative height, radius). Cut vertical fissures into
## the same columns on every layer, varying their depth as the rock wears.
func rock(center: Vector3, size: Vector3, profile: Array, sides: int,
		lean: float, tilt: float, basalt := 0.0, yaw := 0.0) -> void:
	var outline := PackedVector2Array()
	var joints := PackedFloat32Array()
	var phase := _rng.randf_range(0.0, TAU)
	var corner := _rng.randf_range(0.42, 0.89)
	var cuts := maxi(1, sides / 6)
	var first_cut := _rng.randi_range(0, sides - 1)
	# A deep seam on a thin blade can fold all the way back on itself.
	var joint_scale := minf(1.0, 1.5 * minf(size.x, size.z) / maxf(size.x, size.z))
	for i in sides:
		var angle := (i + _rng.randf_range(-0.20, 0.20)) * TAU / sides
		var edge := Vector2.from_angle(angle)
		var r := _rng.randf_range(0.89, 1.06) + 0.07 * sin(3.0 * angle + phase)
		var point := edge * r / pow(maxf(absf(edge.x), absf(edge.y)), corner)
		if sides >= 10 and (i + first_cut) % (sides / cuts) == 0:
			# Two shoulders and a recessed spine give a narrow chipped seam.
			outline.append(point.rotated(-1.92 / sides))
			joints.append(0.0)
			outline.append(point)
			joints.append(_rng.randf_range(0.12, 0.24) * joint_scale * joint_scale)
			outline.append(point.rotated(1.75 / sides) * 0.96)
		else:
			outline.append(point)
		joints.append(0.0)

	var drift := _rng.randf_range(-0.18, 0.18)
	var dip := _rng.randf_range(-0.11, 0.11)
	var value := _rng.randf_range(0.84, 1.17)
	var rings: Array[PackedVector3Array] = []
	var shades := PackedFloat32Array()
	for layer in range(0, profile.size(), 2):
		var h: float = profile[layer]
		var radius: float = profile[layer + 1]
		var ring := PackedVector3Array()
		var notch := 1.0
		if layer > 0 and layer < profile.size() - 2:
			var inset := minf(profile[layer - 1], profile[layer + 3]) - radius
			notch -= clampf(inset * 3.5, 0.0, 0.45)
		for i in outline.size():
			var edge := outline[i]
			var wear := 0.048 * sin(6.1 * h + 3.2 * edge.x + phase) + _rng.randf_range(-0.042, 0.042)
			var depth := joints[i] * (0.76 + 0.24 * sin(phase + 4.7 * h)) * smoothstep(0.04, 0.51, radius)
			var p := edge * radius * (1.0 + wear - depth)
			# Use the local bedding plane, even on leaning blocks. Keep the
			# bottom ring below grade on the uphill edge of a broken slab.
			var y := h + (tilt * p.x + dip * p.y) * smoothstep(-0.52, 0.1, h)
			var cut := 0.034 * sin(2.8 * p.x + 1.9 * p.y + phase) + _rng.randf_range(-0.01, 0.01)
			y += cut * smoothstep(0.0, 0.64, radius) * (1.0 - smoothstep(0.91, 1.0, h))
			var xz := (Vector2(p.x + lean * h, p.y + drift * h) * Vector2(size.x, size.z)).rotated(yaw)
			ring.append(center + Vector3(xz.x, y * size.y, xz.y))
			shades.append(value * notch * (1.0 - 1.76 * depth) * lerpf(0.64, 1.0, smoothstep(-0.1, 0.42, h)))
		rings.append(ring)
	sweep(rings, shades, basalt, center.y > 0.0)


## Fault blocks use the two matching edges of an actual split polygon.
func slab(outline: PackedVector2Array, height: float, slope: Vector2, basalt := 0.0) -> void:
	var middle := Vector2.ZERO
	for corner in outline:
		middle += corner
	middle /= outline.size()
	var value := _rng.randf_range(0.9, 1.15)
	var rings: Array[PackedVector3Array] = []
	var shades := PackedFloat32Array()
	for band: Vector3 in [Vector3(-1.3, 0.99, 0.5), Vector3(0.32, 0.96, 0.85),
			Vector3(0.48, 0.91, 0.63), Vector3(0.58, 1.0, 0.94),
			Vector3(0.84, 0.99, 1.0), Vector3(1.0, 0.86, 1.13)]:
		var ring := PackedVector3Array()
		for point in outline:
			var p := middle.lerp(point, band.y * _rng.randf_range(0.975, 1.018))
			var y := height * band.x + _rng.randf_range(-0.038, 0.038)
			if band.x > 0.0:
				y += (p - middle).dot(slope)
			ring.append(Vector3(p.x, y, p.y))
			shades.append(value * band.z)
		rings.append(ring)
	sweep(rings, shades, basalt)


func sweep(rings: Array[PackedVector3Array], shades: PackedFloat32Array, basalt: float,
		close_start := false) -> void:
	var start := _points.size()
	var sides := rings[0].size()
	for row in rings.size():
		var ring := rings[row]
		for i in sides:
			_points.append(ring[i])
			_tones.append(Vector2(shades[row * sides + i], basalt))
	_cap(rings[-1], false, _tones[-1])
	if close_start:
		_cap(rings[0], true, _tones[start])

	# Reuse the same vertex buffer at distance. Preserve the crown, foot
	# and arch clearance while omitting smaller ledges and peripheral chips.
	_connect(_indices, start, sides, rings.size(), close_start, 1, 1)
	_connect(_distant, start, sides, rings.size(), close_start,
		2 if sides >= 12 else 1, 2 if rings.size() >= 4 else 1)


func _cap(ring: PackedVector3Array, _reverse: bool, tone: Vector2) -> void:
	var mid := Vector3.ZERO
	for p in ring:
		mid += p
	mid /= ring.size()
	_points.append(mid)
	_tones.append(tone)
	for point in ring:
		_points.append(point)
		_tones.append(tone)


static func _connect(indices: PackedInt32Array, start: int, sides: int, rows: int,
		close_start: bool, stride: int, step: int) -> void:
	var cap := start + rows * sides
	for i in range(0, sides, stride):
		var j := i + stride if i + stride < sides else 0
		for row in range(0, rows - 1, step):
			var lower := start + row * sides
			var upper := start + mini(row + step, rows - 1) * sides
			indices.append_array(PackedInt32Array([lower + i, lower + j, upper + j,
				lower + i, upper + j, upper + i]))
		indices.append_array(PackedInt32Array([cap + 1 + i, cap + 1 + j, cap]))
		if close_start:
			var base := cap + sides + 1
			indices.append_array(PackedInt32Array([base + 1 + j, base + 1 + i, base]))
