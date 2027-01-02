extends RefCounted

## Shared meshes for the F6 basin. Each family starts at the index below.
## Horizontal sizes are radii, vertical sizes are heights above the sand.
enum { OUTCROP, BOULDER = 4, SLAB = 9, PILLAR = 13, RUBBLE = 16, FIN = 19, ARCH = 21 }

const Builder := preload("res://scripts/test/badlands_rock_mesh.gd")

# Pairs of height and width relative to each piece. The small reversals
# form ledges of resistant sandstone above softer, recessed beds.
const LEDGES := [-0.53, 1.05, 0.12, 1.0, 0.22, 0.92, 0.26, 0.95, 0.32, 0.91, 0.37, 0.76,
	0.42, 0.84, 0.47, 0.87, 0.58, 0.81, 0.64, 0.70, 0.72, 0.69, 0.75, 0.77,
	0.87, 0.75, 0.94, 0.69, 1.0, 0.58]
const BUTTRESS := [-0.39, 1.15, 0.11, 1.04, 0.18, 0.84, 0.24, 0.90, 0.28, 0.87,
	0.39, 0.81, 0.43, 0.64, 0.46, 0.73, 0.59, 0.71, 0.66, 0.67, 0.76, 0.60,
	0.81, 0.49, 0.85, 0.56, 0.92, 0.52, 0.98, 0.39, 1.0, 0.28]
const SPIRE := [-0.35, 1.28, 0.12, 1.07, 0.19, 0.84, 0.23, 0.92, 0.36, 0.72,
	0.47, 0.69, 0.51, 0.79, 0.54, 0.75, 0.60, 0.67, 0.72, 0.49, 0.75, 0.48,
	0.80, 0.56, 0.83, 0.54, 0.86, 0.44, 0.94, 0.38, 1.0, 0.4]
const CAPROCK := [-0.8, 0.58, -0.42, 0.81, -0.15, 0.97, 0.06, 1.0, 0.26, 0.84,
	0.36, 0.93, 0.63, 0.80, 0.95, 0.51, 1.0, 0.36]
const BLOCK := [-0.7, 0.93, 0.13, 1.0, 0.34, 0.96, 0.58, 0.90, 0.72, 0.77, 0.91, 0.66, 1.0, 0.45]
const PLATE := [-0.85, 0.97, 0.21, 1.0, 0.51, 0.94, 0.59, 0.86, 0.65, 0.96, 0.86, 0.91, 1.0, 0.76]
const BLADE := [-0.44, 1.0, 0.13, 0.89, 0.21, 0.76, 0.26, 0.82, 0.33, 0.77,
	0.54, 0.66, 0.62, 0.5, 0.69, 0.53, 0.74, 0.49, 0.89, 0.36, 0.95, 0.23, 1.0, 0.13]
const SHARD := [-1.15, 1.02, 0.33, 0.96, 0.76, 0.77, 1.0, 0.46]

var _meshes: Dictionary[int, ArrayMesh] = {}
var _faces: Dictionary[int, PackedVector3Array] = {}
var _shadows: Dictionary[int, PackedVector3Array] = {}
# Optional per-vertex transfer for biomes that bake this kit.
var _irradiance: Array[PackedByteArray] = []


static func is_large(id: int) -> bool:
	return id < BOULDER or (id >= PILLAR and id < RUBBLE) or id >= FIN


func _finish_rock(id: int, model: Builder, material: Material, error: float) -> ArrayMesh:
	model.prepare_surface(error)
	if not _irradiance.is_empty():
		# Smoothing splits corners. Attach the bake only once the render
		# vertices are final, leaving all collision and LOD indices intact.
		model._surface[Mesh.ARRAY_CUSTOM0] = _irradiance[id]
	return model.upload(material)


func mesh_for(id: int, material: Material) -> ArrayMesh:
	if _meshes.has(id):
		return _meshes[id]
	var model := Builder.new(id)
	if id < BOULDER:
		_outcrop(model, id)
	elif id < SLAB:
		_boulder(model, id - BOULDER)
	elif id < PILLAR:
		_slab(model, id - SLAB)
	elif id < RUBBLE:
		_pillar(model, id - PILLAR)
	elif id < FIN:
		_rubble(model, id - RUBBLE)
	elif id < ARCH:
		_fin(model, id - FIN)
	else:
		_arch(model)
	var error := 0.34 if is_large(id) else 0.11
	if id >= RUBBLE and id < FIN:
		error = 0.04
	var mesh := _finish_rock(id, model, material, error)
	_meshes[id] = mesh
	if id < RUBBLE or id >= FIN:
		_faces[id] = mesh.get_faces()
		# Keep the full arch silhouette for the shadow across the rideable opening.
		_shadows[id] = _faces[id] if id == ARCH else model.silhouette()
	return mesh


func append_geometry(id: int, placement: Transform3D, faces: PackedVector3Array,
		shadows: PackedVector3Array) -> void:
	if _faces.has(id):
		faces.append_array(placement * _faces[id])
		shadows.append_array(placement * _shadows[id])


func _outcrop(m: Builder, i: int) -> void:
	match i:
		0: # Long, stepped bench
			m.rock(Vector3(-2, 0, 0), Vector3(9, 9.2, 6), LEDGES, 20, -0.28, 0.03)
			m.rock(Vector3(6, 0, -1), Vector3(6.3, 5.6, 5.4), LEDGES, 14, -0.1, -0.13)
			m.rock(Vector3(3, 0, 5), Vector3(6, 2.6, 2.6), PLATE, 12, 0.15, -0.35)
			m.rock(Vector3(-8, 0, 4), Vector3(3.2, 6.5, 3.6), BUTTRESS, 12, 0.1, -0.09)
		1: # Fault separating two unequal towers
			m.rock(Vector3(-3, 0, -1), Vector3(6, 14, 7), BUTTRESS, 18, -0.33, 0.06)
			m.rock(Vector3(4, 0, 0), Vector3(4.2, 11.7, 5.3), LEDGES, 16, 0.14, -0.18)
			m.rock(Vector3(7, 0, -4), Vector3(4.5, 4.8, 4.4), BLOCK, 10, -0.2, -0.21)
			m.rock(Vector3(-2, 0, 5), Vector3(6, 6.7, 3.2), BLADE, 12, -0.5, 0.09)
			m.rock(Vector3(4, 0, 5), Vector3(4.8, 3.9, 3.3), PLATE, 11, 0.15, 0.15)
		2: # Low inclined shelves, exposing the ends of the beds
			m.rock(Vector3(-2, 0, -1), Vector3(10.7, 5.1, 5.5), LEDGES, 18, 0.17, 0.34)
			m.rock(Vector3(8, 0, 0), Vector3(4.2, 6.6, 4.1), BLOCK, 13, -0.17, 0.18)
			m.rock(Vector3(-5, 0, 3), Vector3(8.5, 2.3, 3.7), PLATE, 12, 0.1, 0.4)
			m.rock(Vector3(4, 0, 4.7), Vector3(5.1, 3.3, 2.1), PLATE, 9, 0.11, 0.39)
		3: # Cluster of narrow, vertically fluted buttresses
			m.rock(Vector3(1, 0, -1), Vector3(6.7, 11.8, 6.4), LEDGES, 17, -0.2, 0.06)
			for j in 5:
				var a := 1.14 * j + 0.16
				var center := Vector3(6.4 * cos(a), 0, 5.1 * sin(a))
				var h: float = [5.3, 8.2, 6.1, 9.8, 4.3][j]
				m.rock(center, Vector3(3.1, h, 3.4), BUTTRESS, 10, -0.24, 0.11)


func _boulder(m: Builder, i: int) -> void:
	match i:
		0:
			m.rock(Vector3.ZERO, Vector3(3.6, 3.7, 2.6), BLOCK, 15, -0.24, 0.33)
			m.rock(Vector3(2.6, 0, 0.7), Vector3(1.45, 1.4, 1.6), SHARD, 8, -0.36, -0.24)
		1:
			m.rock(Vector3.ZERO, Vector3(2.9, 4.8, 2.5), BLADE, 13, 0.39, -0.22)
			m.rock(Vector3(-1.7, 0, 1.6), Vector3(1.4, 2.7, 1.1), BLOCK, 8, 0.24, 0.28)
		2:
			m.rock(Vector3.ZERO, Vector3(3.9, 2.6, 3.0), PLATE, 15, 0.14, -0.22)
			m.rock(Vector3(-2.5, 0, 1.9), Vector3(1.8, 1.4, 1.4), PLATE, 8, 0.22, 0.34)
		3: # Dark basalt with a split crest
			m.rock(Vector3(-0.9, 0, -0.4), Vector3(2.6, 4.0, 2.7), BLOCK, 12, -0.19, -0.34, 1.0)
			m.rock(Vector3(1.9, 0, 0.7), Vector3(1.5, 2.9, 2.2), BLOCK, 10, 0.3, 0.16, 0.93)
		4:
			m.rock(Vector3.ZERO, Vector3(4.1, 3.1, 2.2), BLOCK, 13, 0.16, 0.47, 1.0, 0.25)
			m.rock(Vector3(2.1, 0, 2), Vector3(2, 1.36, 1.1), PLATE, 9, -0.21, -0.16, 0.8)
			m.rock(Vector3(-2.8, 0, 1), Vector3(1.7, 0.92, 0.72), SHARD, 7, 0.18, 0.25, 1.0)


func _slab(m: Builder, i: int) -> void:
	# Break a tabletop along a different fault each time. Both halves follow
	# the same fracture line, with an air gap, displacement and independent dip.
	var a: float = [-1.8, 1.3, -0.7, 1.9][i]
	var b: float = [0.9, -0.3, 0.0, -1.0][i]
	var h: float = [1.3, 1.8, 1.1, 2.1][i]
	var tilt: Vector2 = [Vector2(0.19, -0.05), Vector2(-0.22, -0.20),
		Vector2(-0.06, 0.13), Vector2(0.32, -0.11)][i]
	var cut := (a + b) * 0.5 + 0.41
	m.slab(PackedVector2Array([
		Vector2(-4.4, -1.2), Vector2(-3.2, -2.4), Vector2(a, -2.3), Vector2(cut, -0.46),
		Vector2(cut - 0.46, 0.18), Vector2(b, 2.5), Vector2(-3.5, 1.94), Vector2(-4.8, 0.6),
	]), h, tilt)
	m.slab(PackedVector2Array([
		Vector2(a + 0.26, -2.35), Vector2(3.1, -2.37), Vector2(4.25, -1.4), Vector2(4.0, 1.3),
		Vector2(2.5, 2.3), Vector2(b + 0.24, 2.57), Vector2(cut - 0.18, 0.19), Vector2(cut + 0.2, -0.43),
	]), h * (0.62 if i % 2 else 1.18), Vector2(-tilt.x, tilt.y))
	if i == 1 or i == 2:
		m.rock(Vector3(-1.7, 0, 2.6), Vector3(2.5, 0.8, 1.1), PLATE, 8, 0.1, 0.28, 0, 0.11)
	if i >= 2:
		m.rock(Vector3(1.97, 0, -2.47), Vector3(2.6, 1.9, 1.25), PLATE, 10, 0.2, 0.44, 0, -0.45)


func _pillar(m: Builder, i: int) -> void:
	match i:
		0: # Offset cap and a shorter, unroofed spur
			m.rock(Vector3.ZERO, Vector3(6.5, 17.7, 5.2), SPIRE, 22, 0.31, -0.08)
			m.rock(Vector3(2.4, 17.0, 0.5), Vector3(5.9, 2.6, 5.6), CAPROCK, 18, -0.12, -0.37)
			m.rock(Vector3(-1.3, 0, 5.7), Vector3(3.2, 12, 3.4), BUTTRESS, 13, -0.45, 0.11)
			m.rock(Vector3(1, 0, -4.8), Vector3(5.3, 6.4, 3.5), LEDGES, 12, 0.24, 0.05)
		1: # A lone shelf remnant with a leaning neck
			m.rock(Vector3.ZERO, Vector3(5.8, 23.2, 5.8), BUTTRESS, 23, -0.42, 0.068)
			m.rock(Vector3(-2.4, 22.5, 0), Vector3(3.8, 2.9, 4.7), CAPROCK, 15, 0.18, 0.28)
			m.rock(Vector3(2.3, 0, -3.1), Vector3(4.1, 12.7, 3.9), BLADE, 12, -0.53, -0.16)
			m.rock(Vector3(-3, 0, 3), Vector3(5.2, 4.1, 4.3), LEDGES, 12, -0.15, 0.01)
		2: # A pair split along the strike, the lower bed still joining them
			m.rock(Vector3(0, 0, -1.8), Vector3(5.7, 28.6, 4.7), SPIRE, 22, 0.31, 0.05)
			m.rock(Vector3(1.6, 27.8, -1.9), Vector3(4.1, 3.3, 4.5), CAPROCK, 15, 0.12, 0.26)
			m.rock(Vector3(-1, 0, 5.6), Vector3(3.9, 19.6, 3.1), SPIRE, 16, -0.32, -0.051)
			m.rock(Vector3(-2.3, 18.9, 5.7), Vector3(3.2, 1.6, 2.8), CAPROCK, 12, 0.14, -0.22)
			m.rock(Vector3(2, 0, 2), Vector3(6, 6.9, 5.3), LEDGES, 14, 0.16, -0.08)


func _rubble(m: Builder, i: int) -> void:
	# Low debris lies under the hull. Vary the fall direction, spacing and
	# aspect ratio so a flaked bed, slag pile and scatter fan read differently.
	var rng := RandomNumberGenerator.new()
	rng.seed = 651 + i * 79
	for j in 8 + i:
		var t := float(j) / (7 + i)
		var angle := j * 2.4
		var p := Vector2.from_angle(angle) * (0.25 + t)
		var r := 1.04 - t * 0.73
		var shape := Vector3(r, 0.45 * r, r * 0.7)
		var yaw := rng.randf_range(-0.4, 0.4)
		if i == 0:
			p = Vector2(-2.5 + t * 5.0, sin(angle) * (0.37 + t))
			shape *= Vector3(1.2, 0.8, 0.7)
		elif i == 1:
			p *= Vector2(2.1, 1.45)
			shape *= Vector3(0.91, 1.0, 1.08)
			yaw += angle
		else:
			p *= Vector2(2.78, 1.75)
			yaw += p.angle()
		m.rock(Vector3(p.x, 0, p.y), shape, SHARD, 8 if j < 3 else 6,
			0.17, -0.23, 0.93 if i == 1 else 0.0, yaw)


func _fin(m: Builder, i: int) -> void:
	if i == 0:
		# A wind-carved rake of parallel sandstone blades
		m.rock(Vector3.ZERO, Vector3(10.5, 16.4, 3.4), BLADE, 22, 0.69, 0.17)
		m.rock(Vector3(-4, 0, 3.2), Vector3(7.8, 10.6, 1.95), BLADE, 16, 0.86, 0.07)
		m.rock(Vector3(-6, 0, 5.3), Vector3(6.9, 6.2, 1.34), BLADE, 12, 0.8, 0.12)
		m.rock(Vector3(6, 0, -2.4), Vector3(5, 7.2, 2.7), LEDGES, 12, 0.2, -0.1)
	else:
		# A broken tooth with a separated tip and a talus apron
		m.rock(Vector3(2, 0, 0), Vector3(7.9, 23.3, 3.6), BLADE, 24, 0.52, -0.16)
		m.rock(Vector3(-6, 0, 0.2), Vector3(4.9, 15.3, 3), BUTTRESS, 16, 0.53, 0.13)
		m.rock(Vector3(-6, 0, -3), Vector3(8, 9.7, 2.3), BLADE, 12, 0.69, -0.07)
		m.rock(Vector3(1, 0, 3), Vector3(7.3, 5.1, 3.1), LEDGES, 14, 0.23, 0.28)
		m.rock(Vector3(7.3, 0, 3.6), Vector3(4, 3.8, 2.4), BLOCK, 10, -0.26, -0.19)


func _arch(m: Builder) -> void:
	# Sweep across the span instead of stacking a lintel on two columns.
	# Each section specifies z, underside, crest and half thickness in metres.
	const SECTIONS := [
		Vector4(-23, -7, 18, 6), Vector4(-17, -6, 23, 8), Vector4(-14, 3, 23, 7),
		Vector4(-13, 8, 24, 7), Vector4(-11, 11, 23, 6), Vector4(-8, 14, 22, 5),
		Vector4(-4, 16, 22.5, 4), Vector4(-2, 16.5, 22, 4.2), Vector4(1, 17, 23, 4.6),
		Vector4(4, 17, 23.5, 5), Vector4(7, 16, 25, 5.7), Vector4(10, 14, 26, 5.8),
		Vector4(12, 11, 27, 6), Vector4(13, 7, 28, 7), Vector4(14, 4, 28, 8),
		Vector4(18, -7, 28, 9), Vector4(23, -7, 21, 7),
	]
	const CROSS := [Vector2(1, 0.28), Vector2(0.83, 0.14), Vector2(0.55, 0.048),
		Vector2(0.21, 0.0), Vector2(-0.41, 0.019), Vector2(-0.86, 0.13),
		Vector2(-0.96, 0.26), Vector2(-0.88, 0.44), Vector2(-1, 0.5),
		Vector2(-0.93, 0.8), Vector2(-0.68, 0.91), Vector2(-0.55, 0.96),
		Vector2(-0.33, 1), Vector2(0.27, 0.98), Vector2(0.64, 0.94),
		Vector2(0.92, 0.83), Vector2(1, 0.67), Vector2(0.84, 0.61),
		Vector2(0.94, 0.54), Vector2(0.91, 0.42)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7124
	var rings: Array[PackedVector3Array] = []
	var shades := PackedFloat32Array()
	for k in (SECTIONS.size() - 1) * 2 + 1:
		var j := k / 2
		var s: Vector4 = SECTIONS[j]
		if k % 2 == 1:
			s = s.cubic_interpolate(SECTIONS[j + 1], SECTIONS[maxi(0, j - 1)],
				SECTIONS[mini(j + 2, SECTIONS.size() - 1)], 0.5)
		var ring := PackedVector3Array()
		for c: Vector2 in CROSS:
			var x := c.x * s.w * rng.randf_range(0.96, 1.05) + 1.4 * cos(s.x * 0.23)
			var y := lerpf(s.y, s.z, c.y) + rng.randf_range(-0.27, 0.27)
			ring.append(Vector3(x, y, s.x + rng.randf_range(-0.07, 0.07)))
			shades.append(lerpf(0.62, 1.03, smoothstep(0.0, 0.46, c.y)))
		rings.append(ring)
	m.sweep(rings, shades, 0.0, true)
	m.rock(Vector3(0, 0, -22), Vector3(11, 24.8, 9.4), BUTTRESS, 23, -0.19, 0.08)
	m.rock(Vector3(1, 0, -32), Vector3(9.3, 15.5, 8), LEDGES, 19, -0.18, 0.11)
	m.rock(Vector3(-1, 0, 23), Vector3(11, 32, 9.3), BUTTRESS, 24, 0.19, -0.085)
	m.rock(Vector3(-2, 0, 29.5), Vector3(7.9, 18, 5.2), LEDGES, 16, -0.14, 0.12)
	m.rock(Vector3(8, 0, 22), Vector3(7.1, 18.4, 6.5), BLADE, 16, -0.5, 0.02)
	m.rock(Vector3(9, 0, -23), Vector3(8, 11, 9.7), LEDGES, 18, -0.3, -0.13)
	m.rock(Vector3(6, 0, 16), Vector3(4.5, 25, 4.1), BUTTRESS, 13, -0.19, -0.12)
	m.rock(Vector3(-9, 0, 23), Vector3(8, 13, 7), LEDGES, 13, 0.22, 0.07)
	m.rock(Vector3(11, 0, 25), Vector3(7, 7, 6), LEDGES, 13, -0.1, -0.09)
	m.rock(Vector3(12, 0, 17), Vector3(5, 3, 4), PLATE, 10, -0.2, 0.19)
	m.rock(Vector3(9, 0, -17), Vector3(4.5, 15.5, 3.9), BUTTRESS, 13, -0.62, 0.04)
	m.rock(Vector3(14.5, 0, -25), Vector3(6.5, 4.0, 8.3), PLATE, 12, -0.26, -0.41)
	m.rock(Vector3(-9, 0, -18), Vector3(6, 10.7, 6.7), BLADE, 13, 0.38, 0.16)
