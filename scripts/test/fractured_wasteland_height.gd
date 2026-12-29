extends "res://scripts/test/badlands_height.gd"

## Use the same world-space blend and approach dunes as the other F6 course.
## Keep the uncut terrain as a reference for the plateau and its spires.
const CHASM_DEPTH := 200.0
const TOWER_BASE := Vector2(MIDDLE_X, 46.0)



func _init(seed_value: int = 0) -> void:
	super(seed_value)
	_dunes = DuneHeight.new(seed_value)


func lip_height(x: float, z: float) -> float:
	return crust_height(z, sample_height(x, z), badlands_weight(x, z))


func crust_height(z: float, bed: float, weight: float) -> float:
	# Elevation of the lips. This is not evidence of solid ground.
	var depth := 1.55 + smoothstep(18.0, 65.0, absf(z)) * 2.25
	depth += smoothstep(65.0, 185.0, absf(z)) * 4.0
	var coverage := smoothstep(0.17, 0.86, weight) * (1.0 - smoothstep(20.0, 37.0, bed))
	return bed + maxf(0.0, lerpf(-1.35, depth, coverage))


func excavation(point: Vector3, weight: float) -> float:
	# Let the sand fill the seams at the two approaches. Leave an uncut
	# foundation beneath the middle tower and the roots of the spires.
	var cut := smoothstep(0.60, 0.88, weight)
	cut *= 1.0 - smoothstep(17.0, 26.0, point.y)
	cut *= smoothstep(23.0, 32.0, Vector2(point.x, point.z).distance_to(TOWER_BASE))
	return CHASM_DEPTH * cut


func _terrain_height(x: float, z: float) -> float:
	var lateral := _wash_z(z)
	var blend := badlands_weight(x, z)
	if blend <= 0.0:
		return _dunes.sample_height(x, lateral)

	var basin := 12.0 + 2.4 * sin(0.014 * x) + 2.6 * _warp_noise.get_noise_2d(x, lateral)
	var shoulder := smoothstep(20.0, 175.0, absf(z))
	if shoulder > 0.0:
		var weather := _erosion.get_noise_2d(x, z)
		basin += shoulder * (_shelf.get_noise_2d(x, z) * 12.0 - 3.0)
		# Wind-carved needles on opposite sides of the westbound crossing.
		basin += _spire(x + 1470.0, z + 190.0, 126.0, 150.0, weather)
		basin += _spire(x + 1110.0, z - 276.0, 182.0, 36.0, weather)
		basin += _spire(x + 1640.0, z - 370.0, 141.0, 60.0, weather)
	if blend >= 1.0:
		return basin
	return lerpf(_dunes.sample_height(x, lateral), basin, blend)


func _spire(dx: float, dz: float, radius: float, elevation: float, erosion: float) -> float:
	var p := Vector2(dx + dz * 0.31, dz * 1.12) / radius
	if p.length_squared() >= 1.0:
		return 0.0
	# Offset the summit from the windward buttress and split its lower ridge.
	var r := clampf(p.length() * (1.0 + 0.41 * erosion), 0.0, 1.0)
	var foot := 0.32 * pow(1.0 - r, 1.65)
	var ridge := (p + Vector2(0.04, -0.07)) * Vector2(1.1, 0.75)
	var neck := 0.32 * (1.0 - smoothstep(0.04, 0.30, ridge.length() + 0.09 * erosion))
	var crown := (p + Vector2(0.10, -0.15)) * Vector2(1.0, 1.5)
	var tip := 0.46 * (1.0 - smoothstep(0.012, 0.18, crown.length()))
	var spur := 0.14 * (1.0 - smoothstep(0.035, 0.19, (p - Vector2(0.13, -0.09)).length()))
	var relief := (foot + neck + tip + spur) * (1.0 + erosion * 0.23)
	return elevation * relief * (1.0 - smoothstep(0.76, 1.0, p.length()))
