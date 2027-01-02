extends "res://scripts/test/badlands_height.gd"

## The salt pan lies between the two dune towers. Keep a broad, level run
## through the middle, with wind-shaped dunes on the dry shores.
const Banks := preload("res://scripts/test/dune_banks.gd")
const FLOOR_M := 8.0
const HIGH_WATER_M := FLOOR_M + 3.65
const TOWER := Vector2(MIDDLE_X, 46.0)
const RADII := Vector2(810.0, 414.0)


func _init(seed_value: int = 0) -> void:
	super(seed_value)
	_dunes = Banks.new(seed_value, seed_value)


func _radius(x: float, z: float) -> float:
	var p := Vector2(x - MIDDLE_X, z)
	p.y += 96.0 * _warp_noise.get_noise_2d(x * 2.2, z * 1.3)
	return (p / RADII).length() + 0.084 * _shelf.get_noise_2d(x, z)


func badlands_weight(x: float, z: float) -> float:
	return 1.0 - smoothstep(0.74, 1.03, _radius(x, z))


# Two dry feeder channels enter from opposite shores and fan out into silt.
func _channels(x: float, z: float) -> float:
	var bend := 76.0 * _shelf.get_noise_2d(x * 0.67, z * 0.91)
	var a := absf(z + 0.68 * (x + 990.0) + bend)
	var b := absf(z - 0.49 * (x + 1540.0) + bend)
	return maxf((1.0 - smoothstep(4.0, 64.0, a)) * smoothstep(-105.0, 210.0, z),
		(1.0 - smoothstep(3.0, 86.0, b)) * (1.0 - smoothstep(-180.0, 98.0, z)))


# Let individual crests reach the strandline. Keep the east and west
# approaches open even where the shoreline curves across the route.
func _shore_dunes(edge: float, z: float) -> float:
	return smoothstep(0.96, 1.24, edge) * smoothstep(148.0, 260.0, absf(z))


func _terrain_height(x: float, z: float) -> float:
	var lateral := _wash_z(z)
	var dx := absf(x - MIDDLE_X)
	if dx >= 980.0 or absf(z) >= 720.0:
		return _dunes.sample_height(x, lateral)
	var r := _radius(x, lateral)
	var fan := _channels(x, lateral)
	var erosion := _erosion.get_noise_2d(x, lateral)
	var relief := _shelf.get_noise_2d(x, lateral)
	var pad := smoothstep(36.0, 78.0, Vector2(x, z).distance_to(TOWER))
	# The polygon rims only affect the material. Gentle undulations and
	# broad, shallow washes are large enough for the board to actually feel.
	var bed := FLOOR_M + pad * (0.39 * relief + 0.06 * erosion - 0.31 * fan)
	var edge := r + 0.017 * erosion - 0.06 * fan
	bed += 0.48 * smoothstep(0.62, 0.86, edge) + 1.25 * smoothstep(0.84, 1.04, edge)
	var shore := _shore_dunes(edge, z)
	var blend := (1.0 - smoothstep(810.0, 980.0, dx)) * (1.0 - smoothstep(545.0, 720.0, absf(z)))
	if shore <= 0.0 and blend >= 1.0:
		return bed
	var dune := _dunes.sample_height(x, lateral)
	return lerpf(dune, lerpf(bed, FLOOR_M + dune, shore), blend)


## Interpolated over the 4 m mesh grid. Keep sediment and tide lines in
## world space so the two copies of each streaming seam agree.
func deposits(x: float, z: float) -> Color:
	var r := _radius(x, z)
	var fan := _channels(x, z)
	var silt := _erosion.get_noise_2d(x, z)
	var edge := r + 0.018 * silt - 0.06 * fan
	var lake := 1.0 - smoothstep(0.87, 1.06, edge)
	var salt := 1.0 - smoothstep(0.49, 0.92, edge)
	var strand := 1.0 - smoothstep(0.005, 0.034, absf(edge - 0.87))
	salt = maxf(salt, strand * 0.86)
	# Large, irregular mineral beds. Interpolate this slow variation on the
	# terrain grid so it survives the fine texture mips at the horizon.
	var mineral := _shelf.get_noise_2d(x * 1.14 + 319.0, z * 2.85 + 0.86 * x)
	return Color(lake, salt, clampf(0.18 + fan * 0.59 + silt * 0.33, 0.0, 1.0),
		clampf(0.5 + mineral * 0.86, 0.0, 1.0))


func powder_at(position: Vector3) -> float:
	var soil := deposits(position.x, position.z)
	# Use the same broad crust and silt masks as the surface, averaging out
	# individual grains under the deck. The strandline lifts white dust too.
	return soil.r * smoothstep(0.12, 0.82, soil.g + 0.21 - 1.09 * soil.b)


## UV2 carries shallow brine and crust maturity. The glider samples the same
## fields as the chunk workers. A raised seam never changes collision height.
func surface_at(p: Vector3, soil: Color) -> Vector2:
	if soil.g <= 0.0:
		return Vector2.ZERO
	# A few centimetres of variation in the water table separate neighbouring
	# pools. The old shoreline and sand-filled channels stay dry.
	var seep := _erosion.get_noise_2d(p.x * 0.62 + 71.0, p.z * 0.93 + 83.0)
	var depth := FLOOR_M - 0.157 + 0.185 * seep - p.y
	var salt := smoothstep(0.55, 0.87, soil.g) * (1.0 - smoothstep(0.32, 0.60, soil.b))
	var wet := salt * clampf(0.5 + depth * 7.5, 0.0, 1.0)
	var age := _erosion.get_noise_2d(p.x * 0.36 + 33.0, p.z * 0.61 + 33.0)
	return Vector2(wet, clampf(0.5 + age * 0.98 + (soil.a - 0.5) * 0.35, 0.0, 1.0))
