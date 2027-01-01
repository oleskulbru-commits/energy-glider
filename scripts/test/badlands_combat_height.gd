extends "res://scripts/test/procedural_badlands_height.gd"

## Eight-tower Badlands playtest. Share only the planned features across workers.
## Each worker owns its noise generators and its cache of collision triangles.
const Routes := preload("res://scripts/test/procedural_badlands_routes.gd")
const RidgeCaps := preload("res://scripts/test/badlands_ridge_caps.gd")
const Scarp := preload("res://scripts/test/badlands_scarp.gd")
const Route := preload("res://scripts/game/biome_route.gd")
const SURVEY_START := 400
const TOWER_COUNT := 8
const RIDGES := [1430.0, 2490.0, 3090.0, 4250.0, 5460.0, 6350.0, 7540.0,
		8660.0, 9710.0, 10730.0, 11900.0, 12640.0, 13310.0]
const SIZE := ChunkBuilder.CHUNK_SIZE
enum Region { BLUFFS, SPIRES, BASIN, STEPS, CROWN }
const REGION_NAMES := ["Windward Bluffs", "Rust Spires", "Pale Basin", "Painted Steps", "Cinder Crown"]
const BLEND_RADIUS := 485.0


class Cell:
	var mesas: Array[Plan.Mesa] = []
	var spurs: Array[Plan.Spur] = []
	var scarps: Array[Scarp] = []
	var arches: Array[Vector2] = []
	var towers: Array[Vector2] = []


class Course:
	const REFERENCE_PAD_M := 55.0
	var departure_m := 0.0
	var region_edges: Vector4
	var geography: Route.Regions
	var radius := BLEND_RADIUS
	var landmark := Vector2.INF
	var relief_multiplier := 1.0
	var routes: Routes
	var passes: Passes
	var caps := RidgeCaps.new()
	var towers: Array[Vector2] = []
	var arenas: Array[Vector2] = []
	var length_m := 14000.0
	var ridges := PackedFloat32Array(RIDGES)
	var mesas: Array[Plan.Mesa] = []
	var spurs: Array[Plan.Spur] = []
	var scarps: Array[Scarp] = []
	var arches: Array[Vector2] = []
	var cells: Dictionary[Vector2i, Cell] = {}

	func plan_visit(visit: Route.Stretch) -> void:
		departure_m = Route.TOWER_DEPARTURE_M
		length_m = visit.length_m
		region_edges = Vector4(0.175, 0.42, 0.664, 0.85) * length_m
		geography = visit.regions
		if geography:
			region_edges = geography.edges_m(length_m)
			radius = minf(BLEND_RADIUS, length_m * 0.064)
			relief_multiplier = 0.83 + 0.17 * geography.variant
			if geography.landmark_leg >= 0:
				landmark = Vector2(-geography.landmark_west(visit.legs), geography.side * 354.0)
		arenas = visit.boss_sites()
		ridges.clear()
		for leg in visit.legs:
			towers.append(Vector2(-leg.end_m, 0.0))
			# Keep the same physical turning radii on the longer late legs.
			var rng := RandomNumberGenerator.new()
			rng.seed = leg.seed_value
			var start := maxf(leg.start_m + 340.0, 860.0)
			var end := leg.end_m - (640.0 if leg.boss else 320.0)
			if end <= start:
				continue
			var spacing := lerpf(1200.0, 850.0, leg.difficulty)
			var count := 1 + floori((end - start) / spacing)
			for i in count:
				ridges.append(lerpf(start, end, (i + rng.randf_range(0.25, 0.75)) / count))

	func arena_distance(p: Vector2) -> float:
		var nearest := INF
		for arena in arenas:
			nearest = minf(nearest, p.distance_to(arena))
		return nearest

	# Put the transitions in the existing changes in relief. The tower
	# checkpoints land well inside each region, even on the shorter legs.
	func plan_regions() -> void:
		region_edges = -Vector4(
			lerpf(towers[1].x, towers[2].x, 0.30),
			lerpf(towers[3].x, towers[4].x, 0.45),
			lerpf(towers[5].x, towers[6].x, 0.12),
			lerpf(towers[6].x, towers[7].x, 0.16))

	# Match region_weights in badlands_regions.gdshaderinc, in visit-local metres.
	func _regional_west(p: Vector2) -> float:
		return -p.x + 118.0 * sin(0.0068 * p.y - 0.0012 * p.x)

	# Moving surfaces blend continuously across the same bands as the rock.
	# Accumulate by mineral, including shortened visits with coincident cuts.
	func region_weights(p: Vector2) -> Vector4:
		var west := _regional_west(p)
		var weights := Vector4.ZERO
		var next := 0.0
		for i in range(Region.CROWN - 1, -1, -1):
			var passed := smoothstep(-radius, radius, west - region_edges[i])
			var target := geography.targets[i] - 1 if geography else i
			weights[target] += passed - next
			next = passed
		return weights

	# The HUD uses the dominant region. Rock batches sample both sides.
	func region_at(p: Vector2, roll := 0.5) -> int:
		var west := _regional_west(p)
		for i in Region.CROWN:
			var distance := west - region_edges[i]
			if distance < radius and roll >= smoothstep(-radius, radius, distance):
				if geography:
					return geography.order[i]
				return i
		return Region.CROWN

	# The stepped shoulders of a pair of eroded buttes. Survey and carve
	# them with the rest of the rock, before fitting washes and ramp banks.
	func buttes(p: Vector2, rock: float, erosion: float) -> float:
		var q := p - landmark
		var d := Vector2(absf(q.x) - 55.0, q.y * 1.3 + q.x * 0.23).length()
		d += 12.0 * rock + 6.0 * erosion
		var skirt := 1.0 - smoothstep(26.0, 100.0, d)
		var cap := 1.0 - smoothstep(17.0, 45.0, d)
		return skirt * 44.0 + cap * (57.0 + 15.0 * sin(q.x * 0.026) + 7.0 * rock)

	func wash_distance(p: Vector2) -> float:
		return minf(absf(p.y - routes.offset(-p.x)), absf(p.y - routes.offset(-p.x, true)))

	func cell_at(p: Vector2) -> Cell:
		return cells.get(Vector2i(floori(p.x / SIZE), floori(p.y / SIZE)))

	# The tower menu releases the board west of the base, facing west.
	# Give it room to turn toward either fork before the banks rise.
	func pad_distance(p: Vector2, tower: Vector2) -> float:
		var end := tower + Vector2.LEFT * maxf(REFERENCE_PAD_M, departure_m)
		var nearest := Geometry2D.get_closest_point_to_segment(p, tower, end)
		return p.distance_to(nearest)

	# Apply the same setback to cap edges, full cliff faces and loose rock.
	func clear_of_landmarks(p: Vector2, radius: float) -> bool:
		if wash_distance(p) < 24 + radius or arena_distance(p) < 300 + radius:
			return false
		var cell := cell_at(p)
		if cell != null:
			for mesa in cell.mesas:
				if not mesa.clear_for_rock(p, radius):
					return false
			for arch in cell.arches:
				if absf(p.x - arch.x) < 172 + radius and absf(p.y - arch.y) < 17 + radius:
					return false
			for tower in cell.towers:
				if pad_distance(p, tower) < 48 + radius:
					return false
		return true

	# Index the footprint, not just the centre, so neighbouring chunks agree.
	func index_features() -> void:
		for column in range(floori((towers.back().x - 1200.0) / SIZE), 1):
			for row in range(-5, 5):
				var key := Vector2i(column, row)
				var box := Rect2(Vector2(key) * SIZE, Vector2.ONE * SIZE)
				var cell := Cell.new()
				for m in mesas:
					if m.bounds.intersects(box):
						cell.mesas.append(m)
				for spur in spurs:
					if spur.bounds.intersects(box):
						cell.spurs.append(spur)
				for scarp in scarps:
					if scarp.bounds.intersects(box):
						cell.scarps.append(scarp)
				for arch in arches:
					if box.grow(221).has_point(arch):
						cell.arches.append(arch)
				var pads := box.grow(120.0).grow_side(SIDE_RIGHT, maxf(REFERENCE_PAD_M, departure_m))
				for tower in towers:
					if pads.has_point(tower):
						cell.towers.append(tower)
				cells[key] = cell


var course: Course
# Local to a chunk worker. Many buried roots land on the same triangles
# beyond its grid. Only the three procedural corners need reconstructing.
var _support_heights: Dictionary[float, Dictionary] = {}
# These values depend on westward distance only. Each sampler belongs
# to one worker, so keeping its last column requires no shared writes.
var _last_west := INF
var _high: float
var _shelf_band: float
var _bowl: float
var _grain: float
var _relief_scale: float
var _wash_west := INF
var _primary: float
var _alternate: float
var _trend := FastNoiseLite.new()
var _massif := FastNoiseLite.new()


func _init(seed_value: int, shared: Course = null, visit: Route.Stretch = null,
		band: CampaignBand = null) -> void:
	super(seed_value)
	campaign_band = band
	width_scale = 0.75
	_trend.seed = seed_value + 415
	_trend.frequency = 0.00107
	_trend.fractal_octaves = 2
	_massif.seed = seed_value + 74
	_massif.frequency = 0.00235
	_massif.fractal_octaves = 3
	if shared != null:
		course = shared
		passes = course.passes
		return
	course = Course.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 37 + 87
	if visit:
		course.plan_visit(visit)
	else:
		for x in LevelRun.tower_x_offsets_from_origin().slice(0, TOWER_COUNT):
			course.towers.append(Vector2(x, 0))
		course.plan_regions()
		course.arenas.append(Vector2(BossDirector.spawn_x_for_tower(course.towers[-1].x), 0))
	for west in course.ridges:
		var side := -1.0 if rng.randi() % 2 else 1.0
		if west == 7540.0:
			side = 1.0
		course.spurs.append(Plan.Spur.new(rng, Vector2(-west, 0), side))
	for i in roundi(course.length_m * 24.0 / 14000.0):
		var side := 1.0 if rng.randi() % 2 else -1.0
		var west := rng.randf_range(830, maxf(830, course.length_m - 500))
		var reference := west * 14000.0 / course.length_m
		var in_basin := reference > 7620 and reference < 8250
		if course.geography:
			in_basin = course.region_at(Vector2(-west, 0)) == Region.BASIN
		if in_basin:
			continue
		var root := Vector2(-west, rng.randf_range(170, 405) * side)
		course.spurs.append(Plan.Spur.new(rng, root, side))
	course.routes = Routes.new(rng, _natural_relief, course.ridges, course.towers, course.departure_m)
	_place_arches(rng, visit)
	_place_mesas(rng)
	_place_scarps()
	course.index_features()
	# In a campaign, end the outlet survey where the adjacent biome takes
	# over completely. A cut ending on live ground leaves a straight lip.
	var start := roundi(band.east_m - band.anchor_m) if band else SURVEY_START
	var finish := roundi(band.west_m - band.anchor_m) if band else roundi(-course.towers[-1].x) + 384
	passes = Passes.new(start, finish, relief_at,
		course.wash_distance, course.mesas, course.arches)
	course.passes = passes
	var shape := course.caps.build.bind(start, world_seed, course.clear_of_landmarks, passes)
	passes.grade_outlets(func(): return get_script().new(world_seed, course, null, band),
		course.routes.offset(finish), shape)


# Reshape at most one flank per stretch. Leave the central barriers and the
# low basin after tower five alone. No new random draws or rerouting, and the
# outlet survey sees the entire footprint of the new cliffs.
func _place_scarps() -> void:
	for leg in range(course.towers.size() - 1):
		var start := course.towers[leg].x
		var finish := course.towers[leg + 1].x
		var target := lerpf(start, finish, 0.4)
		var zone := course.region_at(Vector2(target, 0))
		if (zone == Region.BASIN if course.geography else leg == 4):
			continue
		var paired := zone == Region.SPIRES if course.geography else leg == 3
		var replaced: Plan.Spur
		var chosen: Scarp
		for i in range(course.ridges.size(), course.spurs.size()):
			var spur := course.spurs[i]
			var mid := (spur.tip + spur.root) * 0.5
			mid.y -= signf(mid.y) * 22.0
			# Leave a central spillway between the shoulders and space to
			# merge back onto the tower approach at either end of the leg.
			if absf(mid.y) < 180.0 or mid.x > start - 300.0 or mid.x < finish + 300.0:
				continue
			if chosen != null and absf(mid.x - target) >= absf(chosen.center.x - target):
				continue
			var split := not paired and spur.width > 104.0
			var shape := Scarp.Shape.SPLIT_BENCH if split else Scarp.Shape.TABLE
			var candidate := Scarp.new(mid, shape, clampf(spur.rise / 60.0, 0.76, 1.0))
			if candidate.clears_ramps(course.mesas, spur):
				replaced = spur
				chosen = candidate
		if chosen == null:
			continue
		course.spurs.erase(replaced)
		course.scarps.append(chosen)
		if paired:
			# Opposing fault blocks frame the approach through the high country.
			var opposite := Vector2(chosen.center.x + 112.0, -signf(chosen.center.y) * 201.0)
			var bench := Scarp.new(opposite, Scarp.Shape.SPLIT_BENCH, chosen.scale)
			if bench.clears_ramps(course.mesas):
				course.scarps.append(bench)


func _place_arches(rng: RandomNumberGenerator, visit: Route.Stretch) -> void:
	var targets: Array[int] = [2250, 5040, 9600, 12650]
	if visit:
		targets.clear()
		for i in range(1, course.ridges.size(), 3):
			targets.append(roundi(course.ridges[i]))
	for target in targets:
		var best := -INF
		var choice := Vector2.ZERO
		for west in range(target - 520, target + 520, 20):
			var nearest := INF
			for tower in course.towers:
				nearest = minf(nearest, absf(tower.x + west))
			if nearest < 205 or (visit and course.arena_distance(Vector2(-west, 0)) < 500.0):
				continue
			for alt in [false, true]:
				var z := course.routes.offset(west, alt)
				var gap := absf(z - course.routes.offset(west, not alt))
				if absf(z) < 92 or (gap > 4 and gap < 70):
					continue
				var slope := absf(course.routes.offset(west + 30, alt) - course.routes.offset(west - 30, alt))
				var score := rng.randf() * 0.42 - slope * 0.08 - absf(west - target) * 0.001
				if score > best:
					choice = Vector2(-west, z)
					best = score
		if best > -INF:
			course.arches.append(choice)


func _place_mesas(rng: RandomNumberGenerator) -> void:
	for section in maxi(0, ceili((course.length_m - 1360.0) / 1580.0)):
		for slot in 5:
			for attempt in 150:
				var side := 1 if rng.randi() % 2 else -1
				var m := Plan.Mesa.new(rng, 0.0, slot == 0, side, width_scale, 735)
				var dx := -rng.randf_range(995 + section * 1580, 2140 + section * 1580) - m.lip.x
				m.start.x += dx
				m.lip.x += dx
				m.finish.x += dx
				m.bounds.position.x += dx
				if _fits(m):
					course.mesas.append(m)
					break


func _fits(m: Plan.Mesa) -> bool:
	if m.start.x > -740 or m.finish.x < -course.length_m + 380.0:
		return false
	for arena in course.arenas:
		if m.clearance(arena) < 440:
			return false
	for tower in course.towers:
		if m.clearance(tower) < 114:
			return false
		# Mesa caps rise independently of the rock carved by pad_distance.
		# Keep the whole ramp and landing clear of the generated exit.
		if course.departure_m > 0.0:
			var nearest := Geometry2D.get_closest_points_between_segments(
					tower, tower + Vector2.LEFT * course.departure_m, m.start, m.finish)
			if nearest[0].distance_to(nearest[1]) < m.half_width + 36.0:
				return false
	for arch in course.arches:
		if m.clearance(arch) < 124:
			return false
	for other in course.mesas:
		if not m.bounds.intersects(other.bounds):
			continue
		var pair := Geometry2D.get_closest_points_between_segments(m.start, m.finish, other.start, other.finish)
		if pair[0].distance_to(pair[1]) < 36.0 + maxf(m.half_width, other.half_width):
			return false
	var samples := ceili(m.start.distance_to(m.finish) / 20.0)
	for i in samples + 1:
		if course.wash_distance(m.start.lerp(m.finish, float(i) / samples)) < 65:
			return false
	return true


func badlands_weight(x: float, z: float) -> float:
	# The boundary noise can displace either blend by at most 190 m.
	if x <= -1090.0 and x >= -course.length_m - 110.0:
		return 1.0
	var shift := _warp_noise.get_noise_2d(x * 1.75, z * 1.75) * 190.0
	var weight := smoothstep(145, 900, -x + shift) * (1.0 - smoothstep(300, 965, -x + shift - course.length_m))
	return weight * campaign_band.influence(x) if campaign_band else weight


# A rock can extend past the worker's grid. Reconstruct just the one
# supporting triangle there, using the neighbouring tile's own resolution.
# The continuous height function can overshoot the mesh on a sharp lip.
# Shared edge profiles always reconstruct, even on the resident side.
func rock_support(p: Vector2, use_grid := true) -> float:
	var key := Vector2i(floori(p.x / SIZE), floori(p.y / SIZE))
	if use_grid and cliff_grids.has(key):
		return _triangle_height(p.x, p.y, key)
	var step := SIZE / (ChunkBuilder.verts_per_side_for_chunk(key.x) - 1)
	# Construct corners from integer indices just as the mesh worker does.
	# Adding a fractional step to a rounded Vector2 can miss the seam.
	var x0 := key.x * SIZE
	var z0 := key.y * SIZE
	var u := (p.x - x0) / step
	var v := (p.y - z0) / step
	var col := floori(u)
	var row := floori(v)
	u -= col
	v -= row
	var direction := 1
	if u + v > 1.0:
		col += 1
		row += 1
		direction = -1
		u = 1.0 - u
		v = 1.0 - v
	var x := x0 + col * step
	var z := z0 + row * step
	return _support_height(x, z) * (1.0 - u - v) \
			+ _support_height(x0 + (col + direction) * step, z) * u \
			+ _support_height(x, z0 + (row + direction) * step) * v


func _support_height(x: float, z: float) -> float:
	# Keep both coordinates at full precision on fractional grid steps.
	if not _support_heights.has(x):
		_support_heights[x] = {}
	var column := _support_heights[x]
	if not column.has(z):
		# Rocks fitted before the neighbouring grid arrives must use the
		# same straight edge as the rendered cliff and its collider.
		var tile := roundi(x / SIZE)
		if x == tile * SIZE and ChunkBuilder.stitch_column(tile) == 0:
			var start := floorf(z / ChunkBuilder.SHARED_STEP) * ChunkBuilder.SHARED_STEP
			var t := (z - start) / ChunkBuilder.SHARED_STEP
			column[z] = lerpf(graded_height(x, start), graded_height(x, start + ChunkBuilder.SHARED_STEP), t)
		else:
			column[z] = graded_height(x, z)
	return column[z]


func _natural_relief(p: Vector2) -> float:
	var strata := _strata(p)
	var rise := strata.x
	for spur in course.spurs:
		rise = maxf(rise, spur.height(p, strata.y, strata.z))
	return rise


# Sample the same beds for the route search and the mesh.
func _strata(p: Vector2) -> Vector4:
	var x := -p.x
	var wind := _trend.get_noise_2d(p.x, p.y)
	var q := _bedding * (p + Vector2(wind * 82.0, wind * 145.0))
	var bed := _shelf.get_noise_2d(q.x * 0.45, q.y * 0.48)
	var rock := _shelf.get_noise_2d(q.x, q.y)
	var erosion := _erosion.get_noise_2d(p.x, p.y)
	var massif := _massif.get_noise_2d(p.x, p.y * 0.78)
	if x != _last_west:
		_last_west = x
		# Stretch the regional relief envelope only. Rock grain, banks and
		# ramp pitches above and below this band stay in physical metres.
		if course.geography:
			var weights := Vector4.ZERO
			var remaining := 1.0
			for i in 4:
				var passed := smoothstep(-course.radius, course.radius, x - course.region_edges[i])
				if i > 0:
					weights[course.geography.targets[i - 1] - 1] = remaining - passed
				remaining = passed
			_high = weights.x
			_bowl = weights.y
			_shelf_band = weights.z
		x *= 14000.0 / course.length_m
		if not course.geography:
			_high = smoothstep(2800, 4450, x) * (1.0 - smoothstep(5920, 7050, x))
			_shelf_band = smoothstep(8550, 9950, x) * (1.0 - smoothstep(10850, 11900, x))
			_bowl = smoothstep(6500, 7560, x) * (1.0 - smoothstep(7940, 8900, x))
		_grain = 0.05 + _high * 0.54 + _shelf_band * 0.18
		_relief_scale = 0.66 + 0.33 * smoothstep(1750, 3650, x) + 0.26 * _high + 0.24 * _shelf_band - 0.46 * _bowl
	var layers := lerpf(rock, massif, _grain) + wind * 0.21 + _high * 0.045 - _bowl * 0.19 - _shelf_band * 0.025
	var relief := _terraces(bed, layers, erosion)
	relief *= _relief_scale * course.relief_multiplier
	if absf(p.x - course.landmark.x) < 180.0:
		relief = maxf(relief, course.buttes(p, rock, erosion))
	return Vector4(relief, rock, erosion, bed)


func _height_at(x: float, z: float, survey: bool) -> float:
	var weight := badlands_weight(x, z)
	if weight <= 0.0:
		return 0.0 if survey else _dunes.sample_height(x, z)
	var p := Vector2(x, z)
	var strata := _strata(p)
	var cell := course.cell_at(p)
	# Sculpt the rock before carving either wash and clearing ramp banks,
	# arch approaches and tower pads. Render and collision use this same path.
	if cell != null:
		for scarp in cell.scarps:
			strata.x = scarp.shape_relief(p, strata, _shelf, _erosion)
	var rise := strata.x
	var rock := strata.y
	var erosion := strata.z
	var bed := strata.w
	if -p.x != _wash_west:
		_wash_west = -p.x
		_primary = course.routes.offset(_wash_west)
		_alternate = course.routes.offset(_wash_west, true)
	var wash := minf(absf(p.y - _primary), absf(p.y - _alternate))
	var passage := smoothstep(20, 54.0 + 20 * rock + 9 * erosion, wash)
	rise *= smoothstep(23, 99 + 60 * bed, wash)
	var ledge := 0.0
	if cell != null:
		for spur in cell.spurs:
			rise = maxf(rise, spur.height(p, rock, erosion))
		for arch in cell.arches:
			var approach := maxf(absf(z - arch.y), absf(x - arch.x) - 135.0)
			rise *= smoothstep(29, 82, approach)
		for m in cell.mesas:
			if m.bounds.has_point(p):
				var distance := m.clearance(p)
				rise *= m.bank_weight(p, distance)
				var shoulder := lerpf(1.0, passage, smoothstep(17, 36, distance))
				ledge = maxf(ledge, shoulder * _cap(m, p, rock, erosion))
		for tower in cell.towers:
			rise *= smoothstep(55, 118, course.pad_distance(p, tower))
	var arena := smoothstep(302.0 + 42.0 * bed, 451.0 + 63.0 * rock, course.arena_distance(p))
	var relief := weight * arena * maxf(ledge, rise * passage)
	if survey:
		return relief
	var base := 7.5 + 4.0 * bed + 1.2 * rock + 9.5 * _trend.get_noise_2d(x * 0.37, z * 0.39)
	if weight < 1.0:
		base = lerpf(_dunes.sample_height(x, z), base, weight)
	return base + passes.height(p, relief)
