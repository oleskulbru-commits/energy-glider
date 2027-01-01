extends "res://scripts/test/badlands_rocks.gd"

## Local +Z faces downhill. The rim variants have
## broader shoulders than the outcrops partway down a slope.
const FIRST := ARCH + 1
const VARIANTS := 6
const FOOT_REACH := 1.32
const SIDE_INSET := 0.46
const FRONT := 40
const BACK := 8

# Height and downhill reach of the sandstone beds, from buried foot to crown.
# Each pair of steps retains the major breaks on the collision mesh.
const BEDS := [
	Vector2(-0.60, FOOT_REACH), Vector2(-0.24, FOOT_REACH), Vector2(-0.05, FOOT_REACH),
	Vector2(0.03, 1.21), Vector2(0.12, 1.09), Vector2(0.17, 1.05),
	Vector2(0.21, 0.95), Vector2(0.25, 0.94), Vector2(0.27, 1.03),
	Vector2(0.33, 1.03), Vector2(0.40, 0.91), Vector2(0.45, 0.87),
	Vector2(0.48, 0.98), Vector2(0.54, 0.96), Vector2(0.61, 0.81),
	Vector2(0.65, 0.81), Vector2(0.67, 0.91), Vector2(0.735, 0.89),
	Vector2(0.80, 0.77), Vector2(0.84, 0.76), Vector2(0.87, 0.87),
	Vector2(0.93, 0.85), Vector2(0.965, 0.69), Vector2(0.99, 0.43), Vector2(1.0, 0.08),
]

var footprints: Array[AABB] = []
var base_ring := PackedVector3Array()


class CliffBuilder extends Builder:
	var skyline := PackedInt32Array()
	var shadow := PackedInt32Array()
	var profiles: Array[PackedVector3Array]
	var fitted := false

	func build(rings: Array[PackedVector3Array], shades: PackedFloat32Array) -> void:
		profiles = rings
		sweep(rings, shades, 0.0, true)
		_connect(skyline, 0, rings[0].size(), rings.size(), true, 4, 3)
		# The smaller bedding ledges now cast their own shadows from the ground
		# mesh. Keep a lighter outline for the large rock masses in each cascade.
		if fitted:
			_connect(shadow, 0, rings[0].size(), rings.size(), true, 8, 6)
		else:
			_connect(shadow, 0, rings[0].size(), rings.size(), true, 6, 4)

	func _lods(error_m: float) -> Dictionary:
		var lods := {error_m: _distant, error_m * 4.0: skyline}
		if fitted:
			lods[error_m * 8.0] = shadow
		return lods

	func _cap(ring: PackedVector3Array, reverse: bool, tone: Vector2) -> void:
		var center := _points.size()
		super._cap(ring, reverse, tone)
		if fitted and not reverse:
			# Averaging in the sloping ends would leave a hollow in the roof.
			_points[center].y = ring[(ring.size() - BACK) / 2].y


func _init(weather_crests := false) -> void:
	# Build once before streaming. Workers need only the immutable footprints.
	for variant in VARIANTS:
		var model := _build_face(variant)
		var id := FIRST + variant
		# Keep the original physical shell. Only the combat course reshapes
		# the exposed sandstone, its shadow and its render LODs.
		_faces[id] = model.silhouette()
		if weather_crests:
			_weather_crest(model, variant)
			model = _eroded_face(variant, model)
		# These large cliffs still occupy much of the view across a valley.
		var mesh := _finish_rock(id, model, null, 0.12 if weather_crests else 0.22)
		_meshes[id] = mesh
		_shadows[id] = model.silhouette(model.shadow)
		var footprint := mesh.get_aabb()
		if weather_crests:
			_inset_shadow(_shadows[id])
			# The fitting pass must clear the solid shell as well as the
			# exposed face, including the centre of its buried cap.
			for point in _faces[id]:
				footprint = footprint.expand(point)
		footprints.append(footprint)
	footprints.make_read_only()


func _weather_crest(source: CliffBuilder, variant: int) -> void:
	var phase := variant * 2.4
	var rim := variant < 3
	var peak := -INF
	for point in source.profiles[-1]:
		peak = maxf(peak, point.y)
	# Retain half of each outcrop's original height variation.
	var rise := (peak - 1.0) * 0.5 - (0.014 if rim else 0.028)
	# The two sides of a thin outcrop meet on one bedding plane. Running
	# the vertical joints up onto the roof creates teeth when scaled tall.
	for row in BEDS.size():
		var h: float = BEDS[row].x
		if h <= 0.61:
			continue
		var blend := smoothstep(0.61, 0.965, h)
		var bevel := smoothstep(0.87, 1.0, h)
		var ring := source.profiles[row]
		for i in ring.size():
			var u := _across(i)
			var p := ring[i]
			var shoulder := smoothstep(0.51 if rim else 0.41, 1.05, absf(u + 0.065 * sin(phase)))
			var tilt := 0.021 * u * cos(phase) + 0.010 * sin(4.5 * u + phase)
			var chip := joint(variant, u, 1.0)
			var height := h + rise + tilt - 0.009 * chip - shoulder * (0.11 if rim else 0.17)
			p.y = lerpf(p.y, height, blend)
			# Round the leading edge into a broad shelf. Leave the foot
			# and maximum reach intact so all existing clearances hold.
			p.x *= 1.0 + 0.065 * bevel
			if i <= FRONT:
				p.z += ((0.29 if rim else 0.22) - 0.05 * chip) * bevel * sqrt(1.0 - u * u)
			ring[i] = p


static func _inset_shadow(shadow: PackedVector3Array) -> void:
	# The coarse shadow triangles span the vertical cuts. Keep them
	# behind the face to avoid diamond-shaped patches of self-shadow.
	for i in shadow.size():
		var p := shadow[i]
		var inset := 1.0 - smoothstep(0.78, 1.0, p.y)
		p.x *= 1.0 - 0.06 * inset
		p.z = lerpf(p.z, -SIDE_INSET, 0.19 * inset)
		shadow[i] = p


static func _across(i: int) -> float:
	return 1.0 - 2.0 * i / FRONT if i <= FRONT else 2.0 * (i - FRONT) / BACK - 1.0


func mesh_for(id: int, material: Material) -> ArrayMesh:
	if id < FIRST:
		return super.mesh_for(id, material)
	var mesh := _meshes[id]
	if mesh.surface_get_material(0) != material:
		mesh.surface_set_material(0, material)
	return mesh


# At the base this is also the curve sampled by the terrain placement pass.
static func contour(u: float, depth: float = FOOT_REACH) -> Vector2:
	return Vector2(1.12 * u, lerpf(-SIDE_INSET, depth, sqrt(1.0 - u * u)))


# The talus pass uses the same fractures to locate the heads of debris fans.
static func joint(variant: int, u: float, h: float) -> float:
	var phase := variant * 2.4
	var fault := cos((9.0 + variant * 1.5) * u + phase + 0.35 * h + sin(4.5 * u + phase))
	return pow(maxf(fault, 0.0), 3.0)


func _build_face(variant: int) -> CliffBuilder:
	var model := CliffBuilder.new(439 + variant)
	var wear := FastNoiseLite.new()
	wear.seed = 641 + variant
	wear.frequency = 1.0
	wear.fractal_octaves = 2
	var phase := variant * 2.4
	var rim := variant < 3
	var rings: Array[PackedVector3Array] = []
	var shades := PackedFloat32Array()
	# One unbroken surface. Spend most of the vertices on the exposed face
	# and wrap a short arc through the hill to close the uphill side.
	for bed: Vector2 in BEDS:
		var ring := PackedVector3Array()
		var h := bed.x
		var exposed := smoothstep(-0.05, 0.28, h)
		var shoulder := smoothstep(0.87, 1.0, h)
		var slope := 1.10 - 0.38 * h
		var reach := (0.08 if rim else -0.04) * smoothstep(0.2, 0.8, h)
		var strength := exposed * (1.0 - shoulder)
		for i in FRONT + BACK:
			var front := i <= FRONT
			var u := _across(i)
			var arc := sqrt(1.0 - u * u)
			# Shallow tilted beds run across the deeper, mostly vertical joints.
			var split := joint(variant, u, h)
			var rib := wear.get_noise_2d(u * 3.2, h * 0.48)
			var chip := wear.get_noise_2d(u * 10.0, h * 6.5)
			var dip := 0.045 * u * cos(phase) + 0.019 * sin(5.0 * u + phase) + 0.041 * sin(6.0 * h + phase)
			var crown := 0.055 * rib - 0.048 * split - (0.13 if rim else 0.22) * u * u
			var y := h + exposed * (dip + 0.009 * chip) + smoothstep(0.3, 1.0, h) * crown
			var depth := -SIDE_INSET - (0.58 - 0.24 * shoulder)
			if front:
				# Vary ledge depth along the beds so they peter out into unbroken rock.
				var hard := smoothstep(-0.45, 0.60, wear.get_noise_2d(u * 1.75, h * 3.0))
				var ledge := lerpf(bed.y, slope, (0.20 + 0.63 * hard) * strength)
				var dent := (0.30 * rib - (0.20 + 0.16 * hard) * split + 0.055 * chip) * strength
				depth = minf(ledge + reach + dent, FOOT_REACH)
			var xz := contour(u, depth)
			xz.x *= 1.0 - exposed * (0.10 - 0.022 * rib) - 0.12 * shoulder
			ring.append(Vector3(xz.x, y, xz.y))
			shades.append(lerpf(0.78, 1.0, exposed) - 0.23 * split * arc * (1.0 - shoulder) + 0.06 * chip)
		rings.append(ring)
	# Carry the weight of each projecting bed into the one below. Keep small
	# lips but avoid a deeply undercut ledge on a narrow stem.
	for row in range(rings.size() - 2, 1, -1):
		for i in FRONT + 1:
			var lip := rings[row + 1][i].z - 0.055
			if rings[row][i].z < lip:
				rings[row][i].z = lip
	# All six variants share the bottom ring. Keep it available to worker
	# threads without reading back a mesh for each placement.
	if variant == 0:
		base_ring = rings[0]
	model.build(rings, shades)
	return model


# Six samples per course retain the lip, recess and slab in both coarser
# index buffers (every second and third row). X height, Y reach, Z shade.
static func _courses(variant: int) -> PackedVector3Array:
	var rows := PackedVector3Array([
		Vector3(-0.60, FOOT_REACH, 0.72), Vector3(-0.12, FOOT_REACH, 0.78),
		Vector3(0.0, 1.25, 0.86)
	])
	var bottom := 0.0
	for bed in 5:
		var top := (bed + 1) * 0.19 + 0.054 * sin(bed * 2.8 + variant * 1.6)
		if bed == 4:
			top = 0.95
		var span := top - bottom
		var projection := 1.09 - top * 0.24 + 0.035 * cos(variant + bed * 2.4)
		var notch := 0.055 + 0.032 * sin(bed * 4.1 + variant)
		if variant >= 3 and bed == variant - 1:
			notch += 0.21
		rows.append(Vector3(bottom + span * 0.18, projection, 0.97))
		rows.append(Vector3(bottom + span * 0.31, projection - notch, 0.58))
		rows.append(Vector3(bottom + span * 0.38, projection + notch * 0.34, 0.93))
		rows.append(Vector3(bottom + span * 0.45, projection + notch * 0.45, 1.10))
		rows.append(Vector3(bottom + span * 0.87, projection + 0.01, 1.0))
		rows.append(Vector3(top, projection - 0.012, 0.99))
		bottom = top
	rows.append(Vector3(0.972, 0.68, 1.07))
	rows.append(Vector3(0.986, 0.49, 1.05))
	rows.append(Vector3(0.996, 0.15, 1.0))
	rows.append(Vector3(1.0, -0.08, 1.0))
	return rows


# Canyons can shape the whole wall. The Badlands have solid cliffs, so
# follow the existing shell and limit the extra depth to the exposed face.
func _eroded_face(variant: int, shell: CliffBuilder = null) -> CliffBuilder:
	# Sample the exposed side much more finely than the buried return.
	# Keep the seams on even columns so they survive the first LOD change.
	const COLUMNS := 64
	var model := CliffBuilder.new(804 + variant)
	var wear := FastNoiseLite.new()
	wear.seed = 1201 + variant
	wear.frequency = 1.0
	wear.fractal_octaves = 2
	var phase := variant * 1.79
	var rim := variant < 3
	var rings: Array[PackedVector3Array] = []
	var shades := PackedFloat32Array()
	var lower := 0
	model.fitted = shell != null
	for row in _courses(variant):
		var ring := PackedVector3Array()
		var h := row.x
		while shell and h > BEDS[lower + 1].x:
			lower += 1
		var exposed := smoothstep(-0.08, 0.21, h)
		var crown := smoothstep(0.65, 0.99, h)
		for i in COLUMNS + BACK:
			var front := i <= COLUMNS
			var u := 1.0 - 2.0 * i / COLUMNS if front else 2.0 * (i - COLUMNS) / BACK - 1.0
			# A few continuous joints divide a wall into flat blocks. Chip
			# their shoulders differently in each bed without losing the split.
			var fracture := u + 0.018 * sin(4.2 * h + phase) + 0.007 * sin(11.0 * h + 6.0 * u)
			var seam := 0.0
			var block := 0.0
			for j in 4:
				var cut := -0.66 + j * 0.43 + 0.095 * sin(phase + 4.7 * j)
				var step := fracture - snappedf(cut, 0.0625)
				seam += 1.0 - smoothstep(0.012, 0.062 + 0.018 * cos(phase + j), absf(step))
				block += smoothstep(-0.05, 0.05, step) * sin(phase + j * 2.8 + 0.8)
			var flake := wear.get_noise_2d(19.0 * u, 8.0 * h)
			var rib := wear.get_noise_2d(4.0 * u, 0.74 * h)
			var worn := smoothstep(-0.53, 0.48, wear.get_noise_2d(2.9 * u, 4.5 * h))
			var depth := -1.08
			var tone := 0.83
			if front:
				# Wind cuts back the weak layers, leaving a lip in front of
				# each pocket. Let some beds disappear across a single block.
				var ledge := lerpf(row.y, 1.09 - 0.24 * h, 0.91 * worn * (1.0 - crown))
				var notch := seam * (0.25 + 0.12 * worn if rim else 0.22)
				depth = ledge + exposed * (0.23 * block + 0.17 * rib + 0.058 * flake - notch)
				depth = clampf(depth, -0.38, FOOT_REACH)
				tone = lerpf(row.z, 0.98, 0.78 * worn) * (1.0 + flake * 0.13 - seam * 0.51 * exposed)
			if shell:
				var column := float(i * FRONT) / COLUMNS if front else float(FRONT + i - COLUMNS)
				var p := _on_shell(shell.profiles, column, lower, h)
				if front:
					var relief := exposed * (1.0 - smoothstep(0.84, 0.99, h))
					var arc := sqrt(1.0 - u * u)
					var cut := clampf(depth - (1.09 - 0.24 * h), -0.35, 0.24)
					p.z = minf(p.z + 0.55 * cut * relief * arc, FOOT_REACH)
					p.y += (0.009 * block + 0.004 * flake) * relief * arc
				ring.append(p)
			else:
				var pitch := 0.036 * u * cos(phase) + 0.014 * sin(4.3 * u + 3.0 * h + phase)
				var y := h + exposed * (pitch + 0.006 * flake + 0.018 * block)
				y += crown * (0.026 * rib + 0.055 * block - 0.023 * seam - (0.075 if rim else 0.14) * u * u)
				var xz := contour(u, depth)
				xz.x *= 1.0 - 0.06 * exposed - 0.065 * crown
				ring.append(Vector3(xz.x, y, xz.y))
			shades.append(tone)
		rings.append(ring)
	model.build(rings, shades)
	return model


# Bilinear sampling keeps the crest and buried skirt on the old profile
# when the exposed face goes from 40 to 64 columns.
static func _on_shell(rings: Array[PackedVector3Array], column: float, lower: int, h: float) -> Vector3:
	var i := floori(column)
	var j := (i + 1) % rings[0].size()
	var a := rings[lower][i].lerp(rings[lower][j], column - i)
	var b := rings[lower + 1][i].lerp(rings[lower + 1][j], column - i)
	return a.lerp(b, inverse_lerp(BEDS[lower].x, BEDS[lower + 1].x, h))
