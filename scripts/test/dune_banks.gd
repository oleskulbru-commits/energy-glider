extends DuneHeight

## Crescent dunes for the F6 course. Physics, streaming and the camera
## sample the same surface. Only mesh workers record material weights.
const WIND := Vector2(0.94, -0.341)
const CROSSWIND := Vector2(0.341, 0.94)
var _offset: Vector2
var _scour := FastNoiseLite.new()
var _next_weight := 0
var _weights := PackedColorArray()


func _init(seed_value: int, field_seed: int) -> void:
	super(seed_value)
	var rng := RandomNumberGenerator.new()
	rng.seed = field_seed
	_offset = Vector2(rng.randf(), rng.randf()) * 4096.0
	_scour.seed = field_seed
	_scour.frequency = 0.009
	_scour.fractal_octaves = 2


func build(key: Vector2i) -> Dictionary:
	# Only the first grid of samples describes vertices. The extra height
	# probes for shared edge normals must not append material weights.
	var side := ChunkBuilder.verts_per_side_for_chunk(key.x)
	_weights.resize(side * side)
	_next_weight = 0
	var result := ChunkBuilder.build(self, key.x, key.y)
	assert(_next_weight == result.mesh_arrays[Mesh.ARRAY_VERTEX].size())
	result.mesh_arrays[Mesh.ARRAY_COLOR] = _weights
	return result


func sample_height(x: float, z: float) -> float:
	var ground := super.sample_height(x, z)
	var p := Vector2(x, z)
	var along := p.dot(WIND) + _offset.x
	var across := p.dot(CROSSWIND) + _offset.y
	# Leave the central run, tower pads and the spawn dome intact.
	var reach := smoothstep(14.0, 85.0, absf(z)) * smoothstep(180.0, 520.0, -x)
	var bank := Vector3.ZERO
	if reach > 0.0:
		bank = _crescent(along, across) * reach
	if _next_weight < _weights.size():
		# Slivers of rock are most exposed between the sand banks.
		var wear := _scour.get_noise_2d(along * 1.28, across * 0.73)
		var rock := smoothstep(0.06, 0.58, wear) * (1.0 - smoothstep(0.0, 1.6, bank.x))
		_weights[_next_weight] = Color(bank.y, bank.z, rock)
		_next_weight += 1
	return ground + bank.x


## Height, lee face and lip. Long gentle backs curve into short slip
## faces. Both horns taper out before the adjacent staggered row begins.
static func _crescent(along: float, across: float) -> Vector3:
	along += 14.0 * sin(across * 0.022) + 6.0 * sin(across * 0.047 + 0.008 * along)
	var row := floori((along + 90.0) / 180.0)
	across += 83.0 * sin(row * 2.38) + 12.0 * sin(0.018 * along)
	var col := floori((across + 105.0) / 210.0)
	var bits := hash(Vector2i(row, col))
	var size := float(bits & 255) / 255.0
	var span := 53.0 + 44.0 * size
	var v := (across - col * 210.0) / span
	if absf(v) >= 1.0 or size < 0.13:
		return Vector3.ZERO
	var lean := float((bits >> 8) & 255) / 255.0 - 0.5
	var lip := (27.0 + size * 22.0) * v * v + 17.0 * lean * v + 2.5 * sin(6.3 * v + row)
	var u := along - row * 180.0 - lip
	var peak := 4.5 + 4.3 * size
	var run := (48.0 + 19.0 * size) if u < 0.0 else 3.2 * peak
	var wing := 1.0 - smoothstep(0.04, 1.0, v * v)
	var height := peak * wing * (1.0 - smoothstep(0.0, run, absf(u)))
	var lee := smoothstep(-1.5, 7.0, u) * (1.0 - smoothstep(0.69 * run, run, u))
	var rim := 1.0 - smoothstep(0.0, 7.5, absf(u + 1.2))
	return Vector3(height, lee * wing, rim * wing)


## Scatter low, tilted sheets in broken rows in the same scoured patches
## as the exposed bedrock. Anchor each chip on its actual rendered triangle.
func outcrops(result: Dictionary, key: Vector2i, seed_value: int) -> Array[Transform3D]:
	var pieces: Array[Transform3D] = []
	var points: PackedVector3Array = result.mesh_arrays[Mesh.ARRAY_VERTEX]
	var weights: PackedColorArray = result.mesh_arrays[Mesh.ARRAY_COLOR]
	var side: int = result.verts_per_side
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, seed_value, key.y))
	for i in 320:
		var center := rng.randi_range(0, points.size() - 1)
		if weights[center].b < 0.52:
			continue
		var angle := rng.randf_range(-0.3, 0.45)
		var run := Vector2.from_angle(-angle)
		for j in rng.randi_range(6, 14):
			var size := rng.randf_range(0.52, 1.6) if j < 3 else rng.randf_range(0.09, 0.48)
			var offset := run * rng.randfn(0.0, 3.2) + run.orthogonal() * rng.randfn(0.0, 1.4)
			var grid := offset * float(side - 1) / ChunkBuilder.CHUNK_SIZE
			var col := center % side + floori(grid.x)
			var row := center / side + floori(grid.y)
			if col < 0 or col >= side - 1 or row < 0 or row >= side - 1:
				continue
			var k := row * side + col
			if weights[k].b < 0.32:
				continue
			var uv := grid - grid.floor()
			var a := points[k]
			var b := points[k + 1]
			var c := points[k + side]
			if uv.x + uv.y > 1.0:
				a = points[k + side + 1]
				uv = Vector2.ONE - uv
				b = points[k + side]
				c = points[k + 1]
			var normal := (c - a).cross(b - a).normalized()
			if normal.y < 0.97:
				continue
			var point := a + uv.x * (b - a) + uv.y * (c - a)
			var basis := Basis(Quaternion(Vector3.UP, normal)) * Basis(Vector3.UP, angle + rng.randf_range(-0.3, 0.3))
			var thickness := minf(0.34, size * rng.randf_range(0.22, 0.58))
			var scale := Vector3(size, thickness, size * rng.randf_range(0.32, 0.75))
			# The continuous hover surface can dip below a coarse triangle.
			# Leave clearance for the board even on a convex lip.
			if point.y + thickness > sample_height(point.x, point.z) + 0.5:
				continue
			pieces.append(Transform3D(basis * Basis.from_scale(scale), point - normal * thickness * 0.15))
	return pieces
