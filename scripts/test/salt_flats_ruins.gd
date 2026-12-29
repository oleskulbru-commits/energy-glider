extends RefCounted

## Place the baked waterworks and build only their low-detail solid shapes.
## Deck seams, rails, cables and pipe fittings never catch the board.
const Field := preload("res://scripts/test/salt_flats_height.gd")
const SITES := {
	"PumpStation": Vector2(-1037, -123),
	"BrokenPier": Vector2(-1495, 252),
	"EastGauge": Vector2(-885, 37),
	"WestGauge": Vector2(-1640, -59),
}

# Collision and hover probes share this profile. The course test checks the
# model at the same stations along the incline and flat deck.
# Lip Y is measured from the same site foundation as the rest of the ruin.
class Ramp:
	const BURIED_M := 2.5
	var site: Vector2
	var lip: Vector3
	var uphill: Vector3
	var run: float
	var width: float
	var deck: float
	var grade: float
	var frame: Basis

	func _init(base: Vector2, top: Vector3, direction: Vector3, length: float,
			span: float, platform: float) -> void:
		site = base
		lip = top
		uphill = direction
		run = length
		width = span
		deck = platform
		grade = lip.y / run
		frame = Basis.looking_at(uphill + Vector3.UP * grade)

	func crest() -> Vector3:
		return Vector3(site.x, 0.0, site.y) + lip

	func approach() -> Vector3:
		return crest() - uphill * (run + 44.0)

	func contains(offset: Vector3) -> bool:
		var along := offset.dot(uphill)
		return along >= -run - BURIED_M and along <= deck and absf(offset.dot(frame.x)) <= width * 0.5

	func height_offset(along: float) -> float:
		return minf(0.0, along) * grade


static var pier := Ramp.new(SITES.BrokenPier, Vector3(0, 5.745, 4.97), Vector3.FORWARD, 19.0, 4.7, 6.34)
static var pump := Ramp.new(SITES.PumpStation, Vector3(0, 2.95, 15), Vector3.LEFT, 13.0, 5.2, 2.6)


# One placement drives the visible model, its solids and the hover profile.
class Site:
	var label: String
	var point: Vector2
	var basis: Basis

	func _init(model: String, at: Vector2, angle := 0.0) -> void:
		label = model
		point = at
		basis = Basis(Vector3.UP, angle)

	func walkway(profile: Ramp) -> Ramp:
		return Ramp.new(point, basis * profile.lip, basis * profile.uphill,
				profile.run, profile.width, profile.deck)


static func showcase() -> Array[Site]:
	var sites: Array[Site] = []
	for label: String in SITES:
		sites.append(Site.new(label, SITES[label]))
	return sites


var _faces := PackedVector3Array()
var _box: PackedVector3Array
var _tube: PackedVector3Array


static func primitives() -> Array:
	var pipe := CylinderMesh.new()
	pipe.radial_segments = 12
	pipe.rings = 0
	pipe.top_radius = 0.5
	pipe.bottom_radius = 0.5
	pipe.height = 1.0
	return [_triangles(BoxMesh.new()), _triangles(pipe)]


static func _triangles(shape: PrimitiveMesh) -> PackedVector3Array:
	# Preserve the original cylinder coordinates. The render mesh can quantize them.
	var arrays := shape.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var faces := PackedVector3Array()
	for index in arrays[Mesh.ARRAY_INDEX]:
		faces.append(vertices[index])
	return faces


static func build(key: Vector2i, field: Field, shapes: Array, collision: PackedVector3Array,
		placements: Array[Site]) -> Dictionary:
	var sites := {}
	for placement in placements:
		var p := placement.point
		if Vector2i((p / ChunkBuilder.CHUNK_SIZE).floor()) != key:
			continue
		var label := placement.label
		var site := new()
		site._box = shapes[0]
		site._tube = shapes[1]
		match label:
			"PumpStation":
				site._station()
			"BrokenPier":
				site._pier()
			_:
				site._gauge(Vector3.ZERO, -0.11 if label == "EastGauge" else 0.39)
		var base := Vector3(p.x, field.sample_height(p.x, p.y), p.y)
		var pose := Transform3D(placement.basis, base)
		sites[placement] = pose
		collision.append_array(pose * site._faces)
	return sites


func _block(p: Vector3, size: Vector3, frame := Basis.IDENTITY) -> void:
	_faces.append_array(Transform3D(frame * Basis.from_scale(size), p) * _box)


func _pipe(a: Vector3, b: Vector3, radius: float) -> void:
	var basis := Basis(Quaternion(Vector3.UP, a.direction_to(b)))
	var scale := Vector3(2.0 * radius, a.distance_to(b), 2.0 * radius)
	_faces.append_array(Transform3D(basis * Basis.from_scale(scale), (a + b) * 0.5) * _tube)


func _elbow(center: Vector3, radius: float, start_angle: float) -> void:
	const SIDES := 12
	const STEPS := 5
	var points := PackedVector3Array()
	for i in STEPS + 1:
		var arc := Vector3.UP.rotated(Vector3.RIGHT, start_angle + 0.5 * PI * i / STEPS)
		for j in SIDES:
			var angle := TAU * j / SIDES
			var n := Vector3.RIGHT * cos(angle) + arc * sin(angle)
			points.append(center + radius * arc + n * 0.68)
	for i in STEPS:
		for j in SIDES:
			var a := i * SIDES + j
			var b := i * SIDES + (j + 1) % SIDES
			for index in [a, a + SIDES, b, b, a + SIDES, b + SIDES]:
				_faces.append(points[index])


func _gauge(root: Vector3, tilt: float) -> void:
	_block(root, Vector3(1.38, 1.12, 1.32))
	var frame := Basis(Vector3.RIGHT, tilt)
	_block(root + frame.y * 2.84, Vector3(0.38, 6.0, 0.59), frame)


func _walkway(ramp: Ramp) -> void:
	var length := (ramp.run + Ramp.BURIED_M) * sqrt(1.0 + ramp.grade * ramp.grade)
	var frame := ramp.frame
	var mid := ramp.lip + frame.z * (length * 0.5)
	_block(mid - frame.y * 0.16, Vector3(ramp.width, 0.32, length), frame)
	var deck := ramp.lip + ramp.uphill * (ramp.deck * 0.5)
	_block(deck - Vector3.UP * 0.225, Vector3(ramp.width, 0.45, ramp.deck), Basis.looking_at(ramp.uphill))


func _station() -> void:
	for x in [-2.4, 2.4]:
		for z in [-4.0, 4.0]:
			var foot := Vector3(x, 0, z)
			_block(foot, Vector3(1.5, 1.8, 1.5))
			_pipe(foot, foot + Vector3.UP * 6.8, 0.39)
			_pipe(foot + Vector3.UP * 1.55, Vector3(x, 6.5, -z), 0.135)
	_block(Vector3(0, 6.7, 0), Vector3(6.8, 0.68, 10.1))
	var axis := Vector3(0, 0, -1.63)
	_pipe(axis, axis + Vector3.UP * 10.62, 2.03)
	_pipe(axis + Vector3.UP * 10.58, axis + Vector3.UP * 11.23, 1.28)
	_pipe(Vector3(-1.4, 7, 2.23), Vector3(-1.4, 9.05, 2.23), 0.92)
	_block(Vector3(0, 10.2, 3.96), Vector3(0.46, 6.2, 0.57))
	_pipe(Vector3(0, 4.88, -0.12), Vector3(0, 4.88, 7.4), 0.68)
	_elbow(Vector3(0, 3.51, 7.4), 1.37, 0.0)
	_pipe(Vector3(0, 3.51, 8.77), Vector3(0, 2.0, 8.77), 0.68)
	_elbow(Vector3(0, 2.0, 9.84), 1.07, PI)
	_block(Vector3(0, 0.04, 10.46), Vector3(1.71, 0.74, 1.42))
	_pipe(Vector3(0, 0.93, 9.84), Vector3(0, 0.47, 22), 0.68)
	_pipe(Vector3(-0.75, 0.29, 23.7), Vector3(-3.1, -0.95, 43), 0.68)
	_walkway(pump)
	for side: float in [-1.0, 1.0]:
		var post := pump.lip + pump.frame.x * (side * 2.1) + pump.uphill * 1.8
		var foot := Vector3(post.x, 0.0, post.z)
		_block(foot, Vector3(1.1, 1.32, 1.1))
		_pipe(foot, post - Vector3.UP * 0.3, 0.27)
	_gauge(Vector3(5.8, 0, -8.63), 0.06)


func _pier() -> void:
	_walkway(pier)
	for i in 4:
		for x in [-1.8, 1.8]:
			var foot := Vector3(x, 0, 4 * i)
			_block(foot, Vector3(1.28, 1.7, 1.28))
			var height := pier.lip.y + pier.height_offset((foot - pier.lip).dot(pier.uphill))
			_pipe(foot, foot + Vector3.UP * (height - 0.2), 0.34)
	_block(Vector3(4, 0.1, -7.2), Vector3(1.78, 1.49, 1.69))
	_pipe(Vector3(4, 1.5, -9), Vector3(4, -0.88, 12), 0.68)
	_gauge(Vector3(-3.2, 0, -4.42), -0.16)
