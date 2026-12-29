extends "res://scripts/test/badlands_height.gd"

## Continuous east/west biome blend. The streamed cliffs use the original
## Badlands triangle sampler for hover, collision and rock placement.
const Plan := preload("res://scripts/test/procedural_badlands_plan.gd")
const Passes := preload("res://scripts/test/badlands_passes.gd")
var passes: Passes
var _bedding: Transform2D
var _plans: Dictionary[int, Plan] = {}
var _rows: Dictionary[int, Array] = {}


func _init(seed_value: int = 0) -> void:
	super(seed_value)
	_dunes = DuneHeight.new(seed_value)
	# Rotate and stretch the sandstone beds in world space. The same
	# geological grain shapes the visible cliffs and the path search.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 319
	_shelf.frequency = rng.randf_range(0.0032, 0.0071)
	var angle := rng.randf_range(-PI, PI)
	_bedding = Transform2D(angle, Vector2.ZERO).scaled(Vector2(1.0, rng.randf_range(0.48, 1.0)))


func badlands_weight(x: float, z: float) -> float:
	var bend := _warp_noise.get_noise_2d(x * 1.75, z * 1.75) * 72.0
	return 1.0 - smoothstep(485.0, 780.0, absf(x - MIDDLE_X + bend))


func _grid_weight(_z: float) -> float:
	# There can be a cliff across z = 0 on this course.
	return 1.0


func plan_at(z: float) -> Plan:
	var index := floori(z / Plan.SPAN + 0.5)
	if not _plans.has(index):
		_plans[index] = Plan.new(world_seed, index, width_scale, _natural_relief)
	return _plans[index]


func _natural_relief(p: Vector2) -> float:
	var q := _bedding * p
	var bed := _shelf.get_noise_2d(q.x * 0.45, q.y * 0.48)
	var rock := _shelf.get_noise_2d(q.x, q.y)
	return _terraces(bed, rock, _erosion.get_noise_2d(p.x, p.y)) + 4.0 * bed + 1.2 * rock


func _terraces(bed: float, rock: float, erosion: float) -> float:
	var strata := 0.82 * rock + 0.57 * bed + 0.11 * erosion
	var relief := 12.0 * smoothstep(-0.04, 0.10, strata)
	relief += 18.0 * smoothstep(0.12, 0.20, strata)
	relief += 24.0 * smoothstep(0.24, 0.32, strata)
	relief += 31.0 * smoothstep(0.39, 0.49, strata)
	return relief


func _mesas_at(z: float) -> Array:
	# A shoulder can spill across a section boundary. Both workers must
	# evaluate the same features at the shared edge, in world coordinates.
	var row := floori(z / ChunkBuilder.CHUNK_SIZE)
	if not _rows.has(row):
		var lo := row * ChunkBuilder.CHUNK_SIZE
		var hi := lo + ChunkBuilder.CHUNK_SIZE
		var sources := [plan_at(lo - 128.0), plan_at(hi + 128.0)]
		var sites: Array[Plan.Mesa] = []
		if sources[0] == sources[1]:
			sources.pop_back()
		for section: Plan in sources:
			for mesa in section.mesas:
				if mesa.bounds.position.y <= hi and mesa.bounds.end.y >= lo:
					sites.append(mesa)
		_rows[row] = sites
	return _rows[row]


func _terrain_height(x: float, z: float) -> float:
	var ground := _height_at(x, z, false)
	return passes.surface_height(Vector2(x, z), ground) if passes else ground


func relief_at(p: Vector2) -> float:
	# Survey the rock above the rolling floor, before any outlets are cut.
	return _height_at(p.x, p.y, true)


func _height_at(x: float, z: float, survey: bool) -> float:
	var weight := badlands_weight(x, z)
	if weight <= 0.0:
		return 0.0 if survey else _dunes.sample_height(x, _wash_z(z))

	var p := Vector2(x, z)
	var q := _bedding * p
	var bed := _shelf.get_noise_2d(q.x * 0.45, q.y * 0.48)
	var rock := _shelf.get_noise_2d(q.x, q.y)

	# Wind-cut terraces continue in both lateral directions. Break the
	# ridgelines around the approaches, leaving room to switch elevations.
	var erosion := _erosion.get_noise_2d(x, z)
	var relief := _terraces(bed, rock, erosion)
	var section := plan_at(z)
	var arch := section.arch
	# Leave intermittent openings between the projecting cliff faces.
	# The pass winds between them, with the higher shelves reachable from
	# either side. Lower the shoulders only, keeping the launch pads intact.
	var wash := section.wash_distance(p)
	var passage := smoothstep(20.0, 54.0 + 20.0 * rock + 9.0 * erosion, wash)
	relief *= smoothstep(23.0, 99.0 + 60.0 * bed, wash)
	for spur in section.spurs:
		relief = maxf(relief, spur.height(p, rock, erosion))
	var approach := maxf(absf(z - arch.y), absf(x - arch.x) - 135.0)
	relief *= smoothstep(29.0, 82.0, approach)
	var ledge := 0.0
	for mesa: Plan.Mesa in _mesas_at(z):
		if mesa.bounds.has_point(p):
			var clearance := mesa.clearance(p)
			relief *= mesa.bank_weight(p, clearance)
			var shoulder := lerpf(1.0, passage, smoothstep(17.0, 36.0, clearance))
			ledge = maxf(ledge, shoulder * _cap(mesa, p, rock, erosion))
	var pad := smoothstep(38.0, 82.0, p.distance_to(Plan.TOWER))
	var rise := weight * pad * maxf(ledge, relief * passage)
	if survey:
		return rise
	var base := 7.5 + 4.0 * bed + 1.2 * rock
	if weight < 1.0:
		base = lerpf(_dunes.sample_height(x, _wash_z(z)), base, weight)
	return base + (passes.height(p, rise) if passes else rise)


func _cap(mesa: Plan.Mesa, p: Vector2, rock: float, erosion: float) -> float:
	var relative := p - mesa.lip
	var along := relative.dot(mesa.direction)
	var across := absf(relative.cross(mesa.direction))
	# Keep an even takeoff across the middle. Weather the two outer rims
	# independently and let the gap widen towards the shoulders.
	var wear := smoothstep(17.0, mesa.half_width, across)
	var edge := mesa.half_width - across + wear * (29.0 * rock + 17.0 * erosion + 12.0 * sin(along * 0.036))
	var side := 0.65 * smoothstep(-9.0, 3.0, edge)
	side += 0.35 * smoothstep(-21.0, -8.0, edge + 6.0 * erosion)
	var flare := wear * (0.38 * across + 15.0 * rock)
	var ramp := mesa.rise * smoothstep(-mesa.foot, -mesa.cap, along)
	ramp *= 1.0 - smoothstep(0.0, 9.0, along + flare)
	if mesa.gap > 0.0:
		var landing := (mesa.rise - 7.0) * smoothstep(mesa.gap - 9.0, mesa.gap, along - flare)
		ramp += landing * (1.0 - smoothstep(mesa.gap + 92.0, mesa.gap + 245.0, along))
	return side * ramp
