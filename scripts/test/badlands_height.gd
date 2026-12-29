extends DuneHeight

const CampaignBand := preload("res://scripts/terrain/campaign_band.gd")
var _dunes: DuneHeight
var campaign_band: CampaignBand:
	set(value):
		campaign_band = value
		# The home summit belongs at the hangar, not at every local grid
		# origin. The canyon deliberately uses its crest for the descent.
		if value and value.layout.biome != CampaignBand.Spec.Biome.CANYONS:
			_dunes.set_run_origin(Vector2(value.anchor_m, 0.0))

## Standalone course, measured west from the starting ridge. The same function
## drives the board probes, tower bases, visible mesh and collision vertices.
const MIDDLE_X := -1250.0
const CORE_M := 245.0
const EDGE_M := 745.0
const FLANK_M := 760.0
const LEFT_LIP := Vector3(-1128.0, 0.0, 156.0)
const RIGHT_LIP := Vector3(-1416.0, 0.0, -184.0)
const LEFT_CLIMB := 320.0
const RIGHT_CLIMB := 392.0

# West increases towards the next tower. Each approach, crown and runout
# also defines a clear path for the rock scatter and a playable checkpoint.
class Plateau:
	var foot: float
	var crest: float
	var lip: float
	var z: float
	var half_width: float
	var rise: float

	func _init(start: float, top: float, end: float, center: float, radius: float, height: float) -> void:
		foot = start
		crest = top
		lip = end
		z = center
		half_width = radius
		rise = height

	func approach() -> Vector3:
		return Vector3(52.0 - foot, 0.0, z)

	func climb(west: float) -> float:
		# Ease only the first and last 15%. A full smoothstep concentrates
		# the grade in the middle and takes too much speed out of the board.
		var t := clampf((west - foot) / (crest - foot), 0.0, 1.0)
		const EASE := 0.15
		if t < EASE:
			return 0.5 * t * t / (EASE * (1.0 - EASE))
		if t > 1.0 - EASE:
			return 1.0 - 0.5 * (1.0 - t) * (1.0 - t) / (EASE * (1.0 - EASE))
		return (t - 0.5 * EASE) / (1.0 - EASE)


# Shared read-only layout for the live sampler and chunk workers. Stagger the
# inner shelves so the wash never has a pair of cliffs pinching it shut.
static var plateaus: Array[Plateau] = [
	Plateau.new(916, 1004, 1059, 66, 25, 14),
	Plateau.new(1156, 1275, 1333, -78, 34, 20),
	Plateau.new(1170, 1430, 1556, 266, 67, 35),
	Plateau.new(1516, 1668, 1750, 106, 61, 20),
]

var extra_plateaus := false
var width_scale := 1.0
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
	return along * (1.0 - smoothstep(FLANK_M - 180.0, FLANK_M, absf(z) / width_scale))


func _wash_z(z: float) -> float:
	# Keep westbound undulation but ease the cross-slope near the centerline.
	return z * smoothstep(6.0, 70.0, absf(z))


func _grid_weight(z: float) -> float:
	return smoothstep(12.0, 24.0, absf(z))


func sample_height(x: float, z: float) -> float:
	# Only the live sampler has these grids. On steep ledges the procedural
	# function can rise several meters above the triangle between two samples.
	# Follow the same triangle as the collider to avoid false hover impulses.
	if not cliff_grids.is_empty() and _grid_weight(z) > 0.0:
		var chunk := Vector2i(floori(x / ChunkBuilder.CHUNK_SIZE), floori(z / ChunkBuilder.CHUNK_SIZE))
		if cliff_grids.has(chunk):
			var influence := _grid_weight(z) * smoothstep(0.0, 0.1, badlands_weight(x, z))
			if influence >= 1.0:
				return _triangle_height(x, z, chunk)
			if influence > 0.0:
				return lerpf(graded_height(x, z), _triangle_height(x, z, chunk), influence)
	return graded_height(x, z)


func graded_height(x: float, z: float) -> float:
	var y := _terrain_height(x, z)
	return campaign_band.grade(x, z, y) if campaign_band else y


func _terrain_height(x: float, z: float) -> float:
	var wash_z := _wash_z(z)
	var dune := super.sample_height(x, wash_z)
	# Sample the rock formations in the original layout coordinates.
	# The surrounding dunes, tower pads and collision grids stay in world metres.
	if absf(x - MIDDLE_X) > EDGE_M + 72.0 or absf(z) > FLANK_M * width_scale:
		return dune
	var weight := badlands_weight(x, z)
	if weight <= 0.0:
		return dune

	z /= width_scale
	var wash := 5.0 + dune * 0.32 + 1.6 * _shelf.get_noise_2d(x, wash_z)
	var across := absf(z)
	if across < 32.0:
		return lerpf(dune, wash, weight)

	# Keep long, shallow undulations across the basin and on the mesa tops.
	# The smaller erosion noise belongs on the edges, never on a takeoff.
	var bed := _shelf.get_noise_2d(x * 0.53, z * 0.65)
	wash = lerpf(wash, 7.5 + 4.0 * bed, smoothstep(32.0, 115.0, across))
	var erosion := _erosion.get_noise_2d(x, z)
	var rock := _shelf.get_noise_2d(x, z)
	var rise := _split_mesa(x, z, rock, erosion)
	# Cut the outline before terracing so the crowns stay broad and the
	# valleys open to the sides. Leave room to circle behind the near ridges.
	var relief := bed + 0.17 * rock + 0.12 * erosion - (1.0 - smoothstep(232.0, 390.0, across))
	var outer := 14.0 * smoothstep(-0.18, 0.08, relief)
	outer += 21.0 * smoothstep(0.02, 0.12, relief)
	outer += 33.0 * smoothstep(0.16, 0.24, relief)
	outer += 24.0 * smoothstep(0.31, 0.39, relief)
	rise = maxf(rise, outer * smoothstep(232.0, 300.0, across))
	if extra_plateaus:
		# The final shelf straddles the dune blend. Keep its crown level
		# by building all four shelves on the blended floor.
		return lerpf(dune, wash, weight) + _plateau_relief(-x, z, rock, erosion, rise * weight)
	return lerpf(dune, wash + rise, weight)


func _plateau_relief(west: float, z: float, rock: float, erosion: float, relief: float) -> float:
	for shelf in plateaus:
		var offset := z - shelf.z
		if west < shelf.foot or west > shelf.lip + 32.0 or absf(offset) > shelf.half_width + 54.0:
			continue
		# Erode the shoulders and round off the corners while keeping a
		# predictable takeoff along the middle of each cap.
		var ramp := shelf.climb(west)
		var wear := smoothstep(14.0, shelf.half_width, absf(offset))
		var edge := shelf.half_width - absf(offset) + wear * clampf(34.0 * rock + 17.0 * erosion, -22.0, 22.0)
		var end := shelf.lip - west + wear * minf(0.0, 0.32 * offset + 28.0 * rock - 0.60 * absf(offset))
		var rim := minf(edge, end)
		var wall := 0.65 * smoothstep(-7.0, 2.0, rim)
		wall += 0.35 * smoothstep(-19.0, -7.0, rim + 8.0 * erosion)
		# Cut a saddle into the old shoulder where the two landforms meet.
		# Fade to the unmodified sand on the approach and along the wash.
		var blend := smoothstep(0.0, 0.65, ramp) * smoothstep(-32.0, -12.0, rim)
		var cap := shelf.rise * ramp * wall * smoothstep(32.0, 44.0, absf(z))
		relief = maxf(relief * (1.0 - blend), cap)
	return relief


func _split_mesa(x: float, z: float, rock: float, erosion: float) -> float:
	# Two staggered sandstone ridges. Each dips into the sand at one end,
	# breaks across a wash, then descends on the far side. Distances in meters.
	var left := z > 0.0
	var crest := LEFT_LIP if left else RIGHT_LIP
	var along := crest.x - x
	var lateral := absf(z) - absf(crest.z)
	var height := 32.0 if left else 44.0
	var gap := 32.0 if left else 40.0
	var climb := LEFT_CLIMB if left else RIGHT_CLIMB
	if lateral > 260.0 or along < -climb or along > 440.0:
		return 0.0

	# The upper rim and the step below it erode at different rates. Widen
	# the outer step into a second landing shelf around the high traverse.
	var edge := smoothstep(20.0, 58.0, absf(lateral))
	var bend := (26.0 if left else -34.0) * sin(along * 0.017 + 0.8)
	var wear := 37.0 * rock + 19.0 * erosion + 13.0 * sin(along * 0.033)
	var rim := 46.0 - absf(lateral) + edge * (wear + signf(lateral) * bend)
	var step := rim + 21.0 + 16.0 * erosion - 26.0 * rock
	if not left and lateral > 0.0:
		step += 58.0 * (1.0 - smoothstep(24.0, 150.0, absf(along + 60.0)))
	var side := 0.20 * smoothstep(-38.0, -4.0, step)
	side += 0.27 * smoothstep(-9.0, 2.0, step)
	side += 0.53 * smoothstep(-11.0, 2.0, rim)

	# Sand fans climb diagonally out of the open basin. Preserve a way up
	# from the inside even for players who miss the foot of the long slope.
	var across := absf(z)
	side *= smoothstep(42.0, 113.0, across)
	var access := 0.0
	if lateral < 0.0:
		var fan := along + climb * 0.53 - lateral * 0.76
		access = 1.0 - smoothstep(44.0, 115.0, absf(fan))
		side = lerpf(side, smoothstep(32.0, absf(crest.z) - 12.0, across), access)
	if left:
		var tower := Vector2(x - MIDDLE_X, z * width_scale - 46.0)
		side *= smoothstep(30.0, 72.0, tower.length())

	# Keep the opposing lips roughly parallel through the middle of the jump.
	# A missed crossing spills into an open gully with exits on both sides.
	var cut := along - 0.10 * lateral - 6.0 * rock - 3.0 * erosion
	var flare := edge * (0.37 * absf(lateral) + 10.0 * rock + 7.0 * erosion)
	var ramp := height * smoothstep(-climb, -56.0, along)
	ramp *= 1.0 - smoothstep(0.0, 10.0, cut + flare)
	var landing := (height - (5.0 if left else 9.0)) * smoothstep(gap - 10.0, gap, cut - flare)
	if left:
		# A second, open drop beyond the tower, with a long runout below.
		var lip := along + 0.56 * lateral + 20.0 * rock + 9.0 * erosion
		landing *= 1.0 - 0.54 * smoothstep(140.0, 150.0, lip)
	landing *= 1.0 - smoothstep(132.0, 352.0, along + 0.45 * lateral)
	var mesa := side * (ramp + landing)
	# Remnant rock at the shoulders breaks up the long skyline. The open
	# cuts and the smooth middle of each cap remain clear of pinnacles.
	var spurs := _shelf.get_noise_2d(x * 1.78, z * 1.93) + 0.36 * rock + 0.21 * erosion
	var crown := 8.0 * smoothstep(0.13, 0.39, spurs) + 17.0 * smoothstep(0.34, 0.51, spurs)
	crown += 12.0 * smoothstep(0.52, 0.68, spurs)
	# Reserve the same 32 metres of riding room even on a narrower crest.
	crown *= (1.0 - access) * smoothstep(32.0 / width_scale, 71.0, absf(lateral))
	return mesa + crown * smoothstep(1.0, 14.0, mesa)


func _triangle_height(x: float, z: float, key: Vector2i) -> float:
	var vertices := cliff_grids[key]
	# Courses may keep a uniform lattice across all eight legs.
	var stride := roundi(sqrt(vertices.size()))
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
