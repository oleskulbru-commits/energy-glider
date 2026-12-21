extends DuneHeight

## Standalone course, measured west from the starting ridge. The same function
## drives the board probes, tower bases, visible mesh and collision vertices.
const MIDDLE_X := -1250.0
const CORE_M := 245.0
const EDGE_M := 745.0
const FLANK_M := 760.0

var _shelf := FastNoiseLite.new()
var _erosion := FastNoiseLite.new()
var cliff_grids: Dictionary[Vector2i, PackedVector3Array] = {}


func _init(seed_value: int = 0) -> void:
	super(seed_value)
	_shelf.seed = seed_value + 53
	_shelf.frequency = 0.0052
	_shelf.fractal_octaves = 3
	_shelf.fractal_gain = 0.34
	_erosion.seed = seed_value + 71
	_erosion.frequency = 0.025
	_erosion.fractal_octaves = 3


func badlands_weight(x: float, z: float) -> float:
	# Bend the boundaries in world space so a player travelling sideways doesn't
	# see a straight line. Keep one continuous surface across chunk boundaries.
	var bend := _warp_noise.get_noise_2d(x * 2.0, _wash_z(z) * 2.0) * 72.0
	var along := 1.0 - smoothstep(CORE_M, EDGE_M, absf(x - MIDDLE_X + bend))
	return along * (1.0 - smoothstep(FLANK_M - 180.0, FLANK_M, absf(z)))


func _wash_z(z: float) -> float:
	# Keep westbound undulation but ease the cross-slope near the centerline.
	return z * smoothstep(6.0, 70.0, absf(z))


func sample_height(x: float, z: float) -> float:
	# Only the live sampler has these grids. On steep ledges the procedural
	# function can rise several meters above the triangle between two samples.
	# Follow the same triangle as the collider to avoid false hover impulses.
	if not cliff_grids.is_empty() and absf(z) > 12.0:
		var chunk := Vector2i(floori(x / ChunkBuilder.CHUNK_SIZE), floori(z / ChunkBuilder.CHUNK_SIZE))
		if cliff_grids.has(chunk):
			var influence := smoothstep(12.0, 24.0, absf(z)) * smoothstep(0.0, 0.1, badlands_weight(x, z))
			if influence >= 1.0:
				return _triangle_height(x, z, chunk)
			if influence > 0.0:
				return lerpf(_terrain_height(x, z), _triangle_height(x, z, chunk), influence)
	return _terrain_height(x, z)


func _terrain_height(x: float, z: float) -> float:
	var wash_z := _wash_z(z)
	var dune := super.sample_height(x, wash_z)
	if absf(x - MIDDLE_X) > EDGE_M + 72.0 or absf(z) > FLANK_M:
		return dune
	var weight := badlands_weight(x, z)
	if weight <= 0.0:
		return dune

	# A winding sandy wash stays traversable beneath the tall, stepped bluffs.
	var bend := 29.0 * sin(x * 0.009) + 12.0 * sin(x * 0.021)
	var bank := absf(z - bend)
	var shoulder := smoothstep(54.0, 145.0, bank)
	var wash := 5.0 + dune * 0.32 + 1.6 * _shelf.get_noise_2d(x, wash_z)
	if absf(z) < 24.0:
		return lerpf(dune, wash, weight)

	var erosion := _erosion.get_noise_2d(x, z)
	var relief := _shelf.get_noise_2d(x * 0.78, z) + 0.19 * erosion
	# Wide talus skirt, two resistant sandstone ledges and a broken cap.
	var rise := 19.0 * smoothstep(-0.34, 0.24, relief)
	rise += 20.0 * smoothstep(0.04, 0.12, relief)
	rise += 34.0 * smoothstep(0.20, 0.27, relief)
	rise += 13.0 * smoothstep(0.39, 0.47, relief)
	var mass := 1.0 + 0.35 * _macro_noise.get_noise_2d(x * 3.0, z * 3.0)
	var outcrop := 11.0 * smoothstep(0.17, 0.56, erosion + 0.28 * relief)
	var bank_rise := outcrop + shoulder * rise * (mass + 0.08 * erosion)
	return lerpf(dune, wash + bank_rise * smoothstep(24.0, 64.0, absf(z)), weight)


func _triangle_height(x: float, z: float, key: Vector2i) -> float:
	var vertices := cliff_grids[key]
	var stride := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var cell_m := ChunkBuilder.CHUNK_SIZE / (stride - 1)
	var u := (x - key.x * ChunkBuilder.CHUNK_SIZE) / cell_m
	var v := (z - key.y * ChunkBuilder.CHUNK_SIZE) / cell_m
	var col := mini(floori(u), stride - 2)
	var row := mini(floori(v), stride - 2)
	var i := col + row * stride
	u -= col
	v -= row
	var top := vertices[i + 1].y
	var left := vertices[i + stride].y
	if u + v <= 1.0:
		return vertices[i].y * (1.0 - u - v) + top * u + left * v
	return vertices[i + stride + 1].y * (u + v - 1.0) + top * (1.0 - v) + left * (1.0 - u)
