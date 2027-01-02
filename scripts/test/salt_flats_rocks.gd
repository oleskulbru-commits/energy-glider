extends RefCounted

## Hard salt caps over softer lake mud. A few surveyed islands and remnants
## of the shore, each with its own skirt of buckled plates and broken crust.
const Field := preload("res://scripts/test/salt_flats_height.gd")
const Builder := preload("res://scripts/test/badlands_rock_mesh.gd")
const Talus := preload("res://scripts/test/badlands_talus.gd")
const Light := preload("res://scripts/test/salt_flats_light.gd")
enum { CHIP, CRUST, BUCKLE, KNOB, SPUR, ISLAND, BANK, SPLIT_ISLAND, BROKEN_BANK }
const NAMES := ["Chips", "Crust", "Buckles", "Knobs", "Spires", "Islands", "Banks",
	"SplitIslands", "BrokenBanks"]
const PLATE := [-1.6, 0.88, 0.17, 0.89, 0.51, 0.97, 0.84, 1.0, 1.0, 0.89]
const CAP := [-0.80, 1.1, 0.05, 1.0, 0.21, 0.81, 0.44, 0.64, 0.60, 0.67,
	0.64, 0.79, 0.80, 0.94, 0.95, 0.90, 1.0, 0.66]
const FLORETS := [-0.47, 1.0, 0.15, 0.89, 0.36, 0.78, 0.52, 0.58,
	0.63, 0.67, 0.78, 0.46, 0.84, 0.50, 0.96, 0.36, 1.0, 0.22]
# Height, core radius and maximum surviving overhang in each bed.
const SHELF := [
	Vector3(-0.55, 1.0, 0), Vector3(0.04, 0.99, 0), Vector3(0.24, 0.78, 0.09),
	Vector3(0.32, 0.74, 0.17), Vector3(0.44, 0.69, 0.06), Vector3(0.57, 0.63, 0),
	Vector3(0.65, 0.63, 0.19), Vector3(0.71, 0.66, 0.15), Vector3(0.78, 0.61, 0),
	Vector3(0.85, 0.59, 0.08), Vector3(0.9, 0.65, 0.33), Vector3(0.96, 0.64, 0.31),
	Vector3(1.0, 0.53, 0.2),
]
const CLEAR_M := 32.0
const TOWER_CLEAR_M := 55.0
# X, Z, family, scale, yaw. Leave long gaps and a clear line through the
# middle. Small pieces trail off each group rather than filling the floor.
const SITES := [
	[-610, -110, BANK, 0.84, 0.8], [-617, 78, KNOB, 1.14, 0.4],
	[-710, 192, ISLAND, 0.76, 1.1], [-773, -190, SPUR, 1.1, 0.2],
	[-902, -46, BUCKLE, 1.1, -0.57], [-973, 127, SPUR, 0.87, 1.22],
	[-950, -297, BROKEN_BANK, 1.15, 0.11], [-1083, 74, KNOB, 1.4, -0.26],
	[-1091, 333, BANK, 0.89, 0.0], [-1162, -203, SPLIT_ISLAND, 1.21, 0.22],
	[-1205, -64, BUCKLE, 1.08, -1.0], [-1281, -364, BANK, 1.23, -0.17],
	[-1294, 172, ISLAND, 1.0, -0.72], [-1312, 183, SPUR, 0.83, -0.6],
	[-1374, 294, SPUR, 1.38, 0.63], [-1409, -92, KNOB, 0.98, 1.24],
	[-1515, -267, SPUR, 1.52, -0.1], [-1580, 52, BUCKLE, 1.0, -0.65],
	[-1671, 284, BROKEN_BANK, 1.06, -0.68], [-1744, 99, SPLIT_ISLAND, 0.81, 0.67],
	[-1834, -184, BROKEN_BANK, 0.92, -1.1], [-1917, -58, KNOB, 1.12, 0.9],
]

var _meshes: Dictionary[int, ArrayMesh] = {}
var _faces: Dictionary[int, PackedVector3Array] = {}


static func scatter(field: Field, key: Vector2i, world_seed: int, sites: Array = SITES) -> Dictionary:
	var groups := {}
	var rng := RandomNumberGenerator.new()
	for site in sites:
		var center := Vector2(site[0], site[1])
		if Vector2i((center / ChunkBuilder.CHUNK_SIZE).floor()) != key:
			continue
		rng.seed = world_seed + int(center.x) * 1013 + int(center.y)
		var kind: int = site[2]
		var size: float = site[3]
		var yaw: float = site[4]
		_place(groups, field, center, kind, size, yaw)
		var reach := size * (11.0 if kind >= ISLAND else 4.0)
		for i in (23 if kind >= SPUR else 12):
			# An asymmetric fan of fragments, with a few overturned slabs.
			var along := rng.randf_range(-0.7, 1.8) * reach
			var across := rng.randf_range(-1.0, 1.0) * reach * 0.75
			var point := center + Vector2(along, across).rotated(-yaw)
			var piece := CHIP if i % 3 != 0 else CRUST
			if i < 3 and kind >= SPUR:
				piece = KNOB if i == 0 else BUCKLE
			_place(groups, field, point, piece, rng.randf_range(0.55, 1.28) * size,
				yaw + rng.randf_range(-0.85, 0.85))
	return groups


static func _place(groups: Dictionary, field: Field, p: Vector2, kind: int, size: float, yaw: float) -> void:
	if absf(p.y) < CLEAR_M + 3.0 * size or p.distance_to(Field.TOWER) < TOWER_CLEAR_M:
		return
	var base := Vector3(p.x, field.sample_height(p.x, p.y), p.y)
	if not groups.has(kind):
		groups[kind] = [] as Array[Transform3D]
	groups[kind].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), base))


static func _shelf(m: Builder, center: Vector3, size: Vector3, seed_value: int, lean: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var rings: Array[PackedVector3Array] = []
	var tones := PackedFloat32Array()
	var phase := rng.randf_range(0.0, TAU)
	var sides := 32
	# The fluting runs up the face. Thin shelves only survive on part of
	# the perimeter and the fracture shifts with each layer.
	for layer: Vector3 in SHELF:
		var ring := PackedVector3Array()
		var h := layer.x
		for i in sides:
			var a := TAU * i / sides
			var flutes := 0.09 * sin(3.0 * a + phase) + 0.055 * cos(9.0 * a - phase)
			var cut := smoothstep(0.42, 1.0, sin(5.0 * a + phase + 1.7 * h))
			var remnant := smoothstep(-0.75, 0.32, cos(3.0 * a + 8.0 * h + phase) - 0.6 * cut)
			var radius := layer.y * (1.0 + flutes - 0.14 * cut) + layer.z * remnant
			var p := Vector2.from_angle(a) * (radius + rng.randf_range(-0.036, 0.036))
			var dip := 0.06 * sin(a + phase) + 0.032 * sin(4.0 * a) - 0.045 * cut
			var y := h + (dip + rng.randf_range(-0.014, 0.014)) * smoothstep(-0.4, 0.36, h)
			ring.append(center + size * Vector3(p.x + lean * h, y, p.y))
			tones.append((0.72 + 0.34 * smoothstep(0.0, 0.2, layer.z)) * (1.0 - 0.23 * cut))
		rings.append(ring)
	m.sweep(rings, tones, 0.57)


# A receding lip with tilted pieces of the same bed lying at its foot.
# Keep them in the parent mesh so they share its draw call and distance LOD.
static func _breakaway(m: Builder, center: Vector3, yaw: float, size: float) -> void:
	var axis := Basis(Vector3.UP, yaw)
	for i in 5:
		var scale := size * (1.0 - i * 0.12)
		var offset := Vector3((i - 2) * 1.12, 0.0, 0.65 * sin(i * 2.4)) * size
		var height := (0.41 + 0.28 * cos(1.8 * i)) * scale
		m.rock(center + axis * offset, Vector3(1.42 * scale, height, 0.86 * scale),
			PLATE, 8, 0.12, -0.83, 0.13, yaw + 0.46 * sin(i * 1.28))


static func _model(kind: int) -> Builder:
	var m := Builder.new(440 + kind)
	match kind:
		CHIP:
			m.rock(Vector3.ZERO, Vector3(0.38, 0.095, 0.18), PLATE, 6, 0.0, 0.5)
		CRUST:
			m.rock(Vector3.ZERO, Vector3(1.14, 0.21, 0.56), PLATE, 8, 0.2, -0.86)
		BUCKLE:
			for i in 5:
				var y := 0.35 + 0.37 * sin(0.8 * i)
				m.rock(Vector3(1.36 * (i - 2), 0, 0.28 * sin(i)), Vector3(1.3, y, 0.81),
					PLATE, 7, -0.14, -0.77, 0.05, 0.21 * i)
		KNOB:
			m.rock(Vector3.ZERO, Vector3(1.7, 1.34, 1.26), CAP, 12, -0.24, 0.25, 0.36)
			m.rock(Vector3(1.18, 0, 0.23), Vector3(1.36, 1.04, 0.88), FLORETS, 10, 0.15, -0.14)
			m.rock(Vector3(-0.68, 0, -0.93), Vector3(1.6, 0.48, 0.93), PLATE, 9, 0.2, 0.56)
		SPUR:
			_shelf(m, Vector3.ZERO, Vector3(2.1, 3.63, 1.59), 231, 0.25)
			m.rock(Vector3(-1.42, 0, 0.15), Vector3(1.61, 2.7, 1.5), FLORETS, 12, -0.24, -0.2)
			m.rock(Vector3(0.53, 0, 1.28), Vector3(1.5, 1.61, 1.05), CAP, 10, -0.17, 0.11, 0.51)
		ISLAND:
			_shelf(m, Vector3.ZERO, Vector3(5.6, 4.34, 4.6), 413, -0.14)
			_shelf(m, Vector3(3.31, 0, -1.2), Vector3(3.48, 5.42, 3.14), 665, 0.34)
			m.rock(Vector3(5.84, 0, 0.24), Vector3(1.23, 2.29, 1.86), FLORETS, 10, -0.27, -0.28)
			m.rock(Vector3(4.85, 0, -3.15), Vector3(2.63, 1.2, 1.34), PLATE, 10, 0.38, -0.65)
			m.rock(Vector3(2.3, 0, -4.04), Vector3(0.99, 2.86, 1.02), CAP, 10, -0.28, 0.24)
			m.rock(Vector3(-4.22, 0, 2.12), Vector3(4.2, 2.18, 3.1), CAP, 17, 0.05, 0.23, 0.25)
			m.rock(Vector3(1.62, 0, 3.31), Vector3(3.71, 1.2, 2.0), PLATE, 13, 0.26, -0.21)
			m.rock(Vector3(4.1, 0, 1.23), Vector3(1.87, 2.79, 1.45), CAP, 14, 0.13, -0.16)
			_breakaway(m, Vector3(5.47, 0, 2.39), 0.96, 1.04)
			_breakaway(m, Vector3(-3.0, 0, 4.8), -0.24, 0.92)
		SPLIT_ISLAND:
			_shelf(m, Vector3(-2.7, 0, 0.42), Vector3(4.73, 3.1, 3.6), 474, -0.17)
			m.rock(Vector3(3.21, 0, -1.3), Vector3(3.39, 4.96, 2.15), CAP, 19, 0.45, 0.2, 0.38)
			_shelf(m, Vector3(3.97, 0, 2.55), Vector3(2.69, 2.71, 1.5), 313, 0.11)
			m.rock(Vector3(0.76, 0, -1.2), Vector3(2.33, 1.48, 2.17), FLORETS, 14, -0.21, 0.12)
			_breakaway(m, Vector3(3.25, 0, -3.6), -0.27, 1.1)
			_breakaway(m, Vector3(-1.81, 0, 3.46), 0.13, 1.24)
		BANK, BROKEN_BANK:
			var broken := kind == BROKEN_BANK
			for i in 5:
				var h := 2.25 + 1.75 * sin(1.68 * i + 0.51 if broken else 0.94 * i)
				var center := Vector3(5.13 * (i - 2), 0, 2.36 * sin(1.6 * i))
				var size := Vector3(6.0, h, 4.9)
				if i % 2 == (0 if broken else 1):
					_shelf(m, center, size, 267 + i, 0.11)
				else:
					m.rock(center, size, CAP, 18, 0.11, -0.17, 0.75, -0.27 * i)
			_breakaway(m, Vector3(4.8, 0, -5.95), 0.46 if broken else -0.22, 1.6)
			_breakaway(m, Vector3(-6.2, 0, 5.08), 0.57, 1.43)
	return m


func add_groups(chunk: Node3D, groups: Dictionary, material: Material, faces: PackedVector3Array,
		light: Light) -> void:
	for kind: int in groups:
		if not _meshes.has(kind):
			var model := _model(kind)
			_meshes[kind] = light.finish(model, material, 0.16 if kind >= SPUR else 0.055, kind)
			if kind >= BUCKLE:
				_faces[kind] = _meshes[kind].get_faces()
		var placements: Array[Transform3D] = groups[kind].poses
		var batch := Talus.instances(_meshes[kind], placements, groups[kind].probes)
		batch.name = "Salt" + NAMES[kind]
		batch.visibility_range_end = 0.0 if kind >= SPUR else (600.0 if kind >= BUCKLE else 220.0)
		if kind >= BUCKLE:
			for placement in placements:
				faces.append_array(placement * _faces[kind])
		elif kind == CHIP:
			batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(batch)
