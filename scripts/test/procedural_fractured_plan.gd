extends RefCounted

## The plate sites are generated once per run, before any terrain jobs start.
## Outside the crossing, each worker can regenerate neighbouring cells by ID.
const Heights := preload("res://scripts/test/fractured_wasteland_height.gd")
const Geology := preload("res://scripts/test/procedural_fractured_geology.gd")
const TEST_SEEDS := [7241, 2873, 5419, 8632, 9617]
const CENTER := 1250.0 # Metres west of spawn.
const ENTRY := 600.0
enum Kind { SHARED, SHELF, LEAP, BROKEN }


class Site:
	var p: Vector2
	var kind: Kind
	var inset: float
	var fault_side: bool
	var block := 0
	var fracture := 0.0
	var slope := Vector2.ZERO
	var rise := 0.0
	var joined := PackedVector2Array()
	var breadth := 0.0
	var target_area := 0.0 # Cached for worker-local fragments only.
	var protected_points := PackedVector2Array() # Local offsets that must stay on this slab.

	func _init(at: Vector2, type: Kind, margin: float) -> void:
		p = at
		kind = type
		inset = margin


class Ramp:
	var slab: Site
	var target: Vector2
	var lip: Vector2
	var start: Vector2

	func _init(previous: Site, takeoff: Site, landing: Site, geology: Geology) -> void:
		slab = takeoff
		target = landing.p
		var uphill := previous.p.direction_to(slab.p)
		var entry := 0.5 * previous.p.distance_to(slab.p)
		if not slab.joined.has(previous.p):
			entry -= slab.inset
		lip = slab.p.lerp(target, 0.5) - slab.p.direction_to(target) * slab.inset
		# Hinge the whole slab along the incoming Voronoi edge. The previous
		# jump still lands at grade, even when the player comes in off-centre.
		var run := entry + uphill.dot(lip - slab.p)
		var grade := minf(0.14, 22.0 / run)
		# Compensate for the regional grade along the actual run-up. Keep
		# the hinge on the incoming edge and let physics supply the lift.
		start = lip.move_toward(slab.p, minf(58.0, lip.distance_to(slab.p) * 0.9))
		var rise := geology.fold(lip.x, lip.y) - geology.fold(start.x, start.y)
		grade -= clampf(rise / maxf(1.0, uphill.dot(lip - start)), -0.045, 0.035)
		slab.slope = uphill * grade
		slab.rise = entry * grade


## Distances in each fork run outwards from the tower. On one side the
## two routes meet on a shared plate and swap sides. The other side has
## a staggered fork with a fault across the straight path to the tower.
class Fork:
	var side: float
	var extent: float
	var split: float
	var crossover := false
	var join: float
	var peak: float
	var leap_peak: float
	var reach: float
	var shortcut: float
	var bend: float
	var near_z: float
	var far_z: float
	var compact := false
	var shelves: Array[float] = []
	var leaps: Array[float] = []

	func _init(rng: RandomNumberGenerator, central_fault: bool, gentle := false, limit := 0.0) -> void:
		side = -1.0 if rng.randi() % 2 == 0 else 1.0
		if limit > 0.0:
			_short_fork(rng, limit, central_fault, gentle)
			return
		extent = rng.randf_range(485.0, 584.0)
		if gentle:
			# Bound generation time even if a future tuning change rejects
			# every candidate. Keep the seeded direction and coast distance.
			if not central_fault:
				crossover = true
				split = extent * 0.5
				join = extent + 180.0
				reach = 88.0
				shortcut = 76.0
				for i in range(1, 7):
					shelves.append(extent * i / 6.0)
				leaps.assign(shelves)
				return
			split = 0.0
			join = extent + 315.0
			peak = extent * 0.60
			leap_peak = peak
			reach = 148.0
			shortcut = reach
			shelves = [extent * 0.22, extent * 0.42, peak, extent * 0.78, extent]
			leaps = [extent * 0.22, extent * 0.40, peak, extent * 0.80, extent]
			return
		if central_fault:
			_fork_around_fault(rng)
		else:
			_cross_on_plate(rng)

	# Short campaign legs use fewer landings. Keep the same insets, ramp
	# construction and clearance tests as the long forks. Rejoin on dry land.
	func _short_fork(rng: RandomNumberGenerator, limit: float, wide: bool, gentle: bool) -> void:
		compact = true
		extent = limit if gentle else limit * rng.randf_range(0.90, 1.0)
		join = extent
		var spread := minf(142.0, extent * 0.29)
		reach = spread if gentle else spread * rng.randf_range(0.89, 1.25 if wide else 1.04)
		shortcut = spread if gentle else spread * rng.randf_range(0.76, 1.03)
		bend = 0.0 if gentle else spread * rng.randf_range(-0.24, 0.24)
		far_z = 0.0 if gentle else spread * rng.randf_range(-0.25, 0.25)
		for fast in [false, true]:
			var stops := leaps if fast else shelves
			var pitch := 100.0 if gentle else rng.randf_range(91.0, 108.0) + (9.0 if fast else 0.0)
			var count := maxi(2, roundi(extent / pitch))
			for i in range(1, count):
				var shift := 0.0 if gentle else rng.randf_range(-0.12, 0.12)
				stops.append(extent * (i + shift) / count)
			stops.append(extent)

	func _cross_on_plate(rng: RandomNumberGenerator) -> void:
		crossover = true
		split = extent * rng.randf_range(0.43, 0.56)
		join = extent + rng.randf_range(130.0, 280.0)
		near_z = rng.randf_range(-65.0, 65.0)
		far_z = rng.randf_range(-92.0, 92.0)
		reach = rng.randf_range(85.0, 113.0)
		shortcut = rng.randf_range(65.0, 98.0)
		for fast in [false, true]:
			var stops := leaps if fast else shelves
			stops.append(split * rng.randf_range(0.27, 0.36))
			stops.append(split * rng.randf_range(0.61, 0.72))
			stops.append(split)
			stops.append(lerpf(split, extent, rng.randf_range(0.25, 0.38)))
			stops.append(lerpf(split, extent, rng.randf_range(0.59, 0.74)))
			stops.append(extent)

	func _fork_around_fault(rng: RandomNumberGenerator) -> void:
		var shared_approach := rng.randf() < 0.40
		var shared_exit := rng.randf() < 0.42
		split = rng.randf_range(83.0, 108.0) if shared_approach else 0.0
		join = extent if shared_exit else rng.randf_range(780.0, 915.0)
		peak = lerpf(split, extent, rng.randf_range(0.41, 0.59) if shared_exit else rng.randf_range(0.48, 0.84))
		# Short forks need gentler bends to leave room for steering.
		leap_peak = lerpf(split, extent, rng.randf_range(0.38, 0.62) if shared_exit else rng.randf_range(0.43, 0.82))
		var scale := clampf(minf(peak - split, join - peak) / 310.0, 0.70, 1.0)
		reach = rng.randf_range(148.0, 224.0) * scale
		shortcut = rng.randf_range(102.0, 174.0) * scale
		near_z = rng.randf_range(-85.0, 85.0)
		bend = rng.randf_range(32.0, 83.0) * (-1 if rng.randf() < 0.5 else 1)
		far_z = rng.randf_range(-145.0, 145.0)
		if shared_approach:
			shelves.append(split)
			leaps.append(split)
		# Place short runs between larger landings. Only the first split
		# and final rejoin line up across routes.
		var first := lerpf(split, extent, rng.randf_range(0.17, 0.24))
		for fast in [false, true]:
			var stops := leaps if fast else shelves
			var count := rng.randi_range(4, 5) if fast else rng.randi_range(5, 6)
			stops.append(first)
			var spans: Array[float] = []
			var total := 0.0
			for i in count - 1:
				total += rng.randf_range(0.64, 1.36)
				spans.append(total)
			for i in count - 2:
				stops.append(lerpf(first, extent, spans[i] / total))
			stops.append(extent)
		# Align the first gap between the arms with the straight approach.
		var center := (offset(first, false) + offset(first, true)) * 0.5
		var shift := (center + rng.randf_range(-2.5, 2.5)) / smoothstep(0.0, 240.0, first)
		near_z -= shift
		far_z -= shift

	# At a tight bend a third slab can pinch off a landing. Check both
	# arms against each other before placing any background fragments.
	func rideable() -> bool:
		var points := [Vector2(0.0, 9.0)]
		for d in shelves:
			points.append(Vector2(d, offset(d, false)))
		for d in leaps:
			if not is_equal_approx(d, split) and not is_equal_approx(d, join):
				points.append(Vector2(d, offset(d, true)))
		for fast in [false, true]:
			var a: Vector2 = points[0]
			for d in (leaps if fast else shelves):
				var b := Vector2(d, offset(d, fast))
				var mid := a.lerp(b, 0.5)
				var radius := mid.distance_to(a)
				var crossing := offset(mid.x, fast)
				if absf(b.y) > 248 or absf(mid.y - crossing) > 18.0 or radius > 91.0 or radius < 29.0:
					return false
				for p: Vector2 in points:
					if p.is_equal_approx(a) or p.is_equal_approx(b):
						continue
					if p.distance_to(mid) < radius + 17.0:
						return false
				a = b
		return true

	func offset(d: float, fast: bool) -> float:
		if compact:
			var t := clampf(d / extent, 0.0, 1.0)
			var arc := side * (-shortcut if fast else reach) + bend * sin(TAU * t)
			return lerpf(9.0, far_z, smoothstep(0.0, 1.0, t)) + arc * sin(PI * t)
		var sway := near_z * smoothstep(0.0, 240.0, d)
		sway = lerpf(sway, far_z, smoothstep(205.0, extent + 40.0, d))
		sway *= 1.0 - smoothstep(extent + 40.0, 935.0, d)
		if crossover:
			var wave := sin(PI * clampf(d / split, 0.0, 1.0))
			wave -= 1.45 * sin(PI * clampf((d - split) / (join - split), 0.0, 1.0))
			return sway + side * wave * (-shortcut if fast else reach)
		var r := clampf(d / extent, 0.0, 1.0)
		sway += bend * sin(TAU * r) * sin(PI * r)
		var crest := leap_peak if fast else peak
		var t := clampf(minf((d - split) / (crest - split), (join - d) / (join - crest)), 0.0, 1.0)
		var arc := lerpf(t, smoothstep(0.0, 1.0, t), 0.58)
		arc *= smoothstep(-36.0, 65.0, d - split) * smoothstep(-36.0, 65.0, join - d)
		return sway + side * arc * (-shortcut if fast else reach)


var geology: Geology
var forks: Array[Fork] = []
var sites: Array[Site] = []
var ramps: Array[Ramp] = []
var outcrops := PackedVector4Array() # x, z, radius, height
var _clearances := PackedVector3Array() # x, z, squared exclusion radius
var _jumps := [0, 0]


func _init(seed_value: int, fork_limit := 0.0) -> void:
	geology = Geology.new(seed_value, CENTER)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var fault_leg := rng.randi_range(0, 1)
	var routes: Array[Array] = []
	sites.append(Site.new(Vector2(-CENTER, 9.0), Kind.SHARED, 6.0))
	sites[0].protected_points.append(Heights.TOWER_BASE - sites[0].p)
	for direction: float in [-1.0, 1.0]:
		var central_fault := fault_leg == forks.size()
		var fork := Fork.new(rng, central_fault, false, fork_limit)
		for retry in 64:
			if fork.rideable():
				break
			fork = Fork.new(rng, central_fault, retry == 63, fork_limit)
		forks.append(fork)
		var shared_sites := {}
		for fast in [false, true]:
			var route: Array[Site] = [sites[0]]
			for d in (fork.leaps if fast else fork.shelves):
				var point := Vector2(-CENTER - direction * d, fork.offset(d, fast))
				var shared := is_equal_approx(d, fork.split) or is_equal_approx(d, fork.join)
				if not shared or not fast:
					var inset := rng.randf_range(5.55, 6.05) if fast else rng.randf_range(4.7, 5.35)
					var kind := Kind.LEAP if fast else Kind.SHELF
					sites.append(Site.new(point, Kind.SHARED if shared else kind, inset))
					if shared:
						shared_sites[d] = sites.back()
				route.append(shared_sites[d] if shared else sites.back())
			if direction < 0.0:
				route.reverse()
			_shape_crossing(route, fast)
			routes.append(route)
	_size_plates(routes, seed_value)
	# Isolated outcrops in the broken rock, independent of the number of forks.
	for i in rng.randi_range(2, 6):
		for attempt in 24:
			var at := Vector2(-CENTER + rng.randf_range(-460, 460), rng.randf_range(-340, 340))
			if allows_fragment(at):
				outcrops.append(Vector4(at.x, at.y, rng.randf_range(72, 106), rng.randf_range(23, 50)))
				break


# Each cluster is anchored on a group of actual shards instead of
# generating a peak on the reference grid beneath a potentially open gap.
func outcrop_height(p: Vector2) -> float:
	var height := 0.0
	for cluster in outcrops:
		var distance := p.distance_to(Vector2(cluster.x, cluster.y))
		height = maxf(height, cluster.w * (1.0 - smoothstep(18.0, cluster.z, distance)))
	return height


func _size_plates(routes: Array[Array], seed_value: int) -> void:
	# Use a separate stream so sizing never moves a route or its ramps.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 773
	var broad: Site
	var small: Site
	for site in sites:
		site.breadth = rng.randf()
		if site.joined.is_empty():
			if small == null or site.breadth < small.breadth:
				small = site
		elif broad == null or site.breadth > broad.breadth:
			broad = site
	# Keep a complete large shelf and a compact standalone plate in every seed.
	small.breadth = 0.0
	if broad == null:
		broad = sites[0] if small != sites[0] else sites[1]
	for site in sites:
		if site == broad or broad.joined.has(site.p):
			site.breadth = 1.0
		_reserve(site.p, lerpf(49.0, 72.0, site.breadth))
	# Let surrounding fragments reach further into the narrow shelves.
	# Keep a clear disc around each jump so no new slab divides a landing.
	for route in routes:
		for i in route.size() - 1:
			var a: Site = route[i]
			var b: Site = route[i + 1]
			var chord := a.p.lerp(b.p, 0.5)
			var mid := chord
			var radius := mid.distance_to(b.p)
			var fast := a.kind == Kind.LEAP or b.kind == Kind.LEAP
			var fork := forks[0 if -mid.x < CENTER else 1]
			mid.y = fork.offset(absf(-mid.x - CENTER), fast)
			var margin := lerpf(32.0, 41.0, (a.breadth + b.breadth) * 0.5)
			if fork.crossover:
				margin -= 6.0
			_reserve(mid, radius + margin)
			# Protect the actual turn and the straight jump across its lip.
			for site in [a, b]:
				var quarter: Vector2 = site.p.lerp(mid, 0.5)
				quarter.y = route_z(-quarter.x, fast)
				site.protected_points.append(quarter - site.p)
				site.protected_points.append(mid - site.p)
				site.protected_points.append(chord - site.p)


func _shape_crossing(route: Array[Site], fast: bool) -> void:
	# Prefer a straight run-up with room to build speed. Exclude the tower,
	# shared landings and the two margins where the rock fades into sand.
	var best := -1
	var score := -INF
	for i in range(1, route.size() - 1):
		if route[i].kind == Kind.SHARED:
			continue
		var approach := route[i].p - route[i - 1].p
		var departure := route[i + 1].p - route[i].p
		var alignment := approach.normalized().dot(departure.normalized())
		var room := minf(departure.length(), 148.0) / 148.0
		# Vary the choice between similarly playable candidates without
		# advancing the generator that lays out the next fork.
		var variety := float(hash(route[i].p) & 255) / 255.0
		var quality := alignment + 0.2 * room + 0.18 * variety
		if quality > score:
			best = i
			score = quality
	# Only a short common approach can join the tower platform.
	var hub := sites[0]
	var shared := route[1] if route[0] == hub else route[-2]
	if shared.kind == Kind.SHARED and hub.joined.is_empty() and hub.p.distance_to(shared.p) <= 95.0:
		_join(hub, shared)
	# Merge the closest shelf pairs first. Never close a takeoff gap
	# or link two large plates into an oversized platform.
	if not fast:
		var pairs: Array[int] = []
		var lengths: Array[float] = []
		for i in route.size() - 1:
			lengths.append(route[i].p.distance_to(route[i + 1].p))
			if i == best or lengths[i] > 100.0:
				continue
			# Leave individual stepping stones between the two broad junctions.
			if (i > 0 and i + 2 < route.size()
					and route[i - 1].kind == Kind.SHARED and route[i + 2].kind == Kind.SHARED):
				continue
			if route[i].kind == Kind.SHELF and route[i + 1].kind == Kind.SHELF:
				pairs.append(i)
		pairs.sort_custom(func(a: int, b: int) -> bool: return lengths[a] < lengths[b])
		for i in pairs:
			if route[i].joined.is_empty() and route[i + 1].joined.is_empty():
				_join(route[i], route[i + 1])
	for i in route.size() - 1:
		if not route[i].joined.has(route[i + 1].p):
			_jumps[int(fast)] += 1
	ramps.append(Ramp.new(route[best - 1], route[best], route[best + 1], geology))


func _join(a: Site, b: Site) -> void:
	a.joined.append(b.p)
	b.joined.append(a.p)


func _reserve(point: Vector2, radius: float) -> void:
	_clearances.append(Vector3(point.x, point.y, radius * radius))


func route_z(west: float, fast: bool = false) -> float:
	return forks[0 if west < CENTER else 1].offset(absf(west - CENTER), fast)


func jump_count(fast: bool) -> int:
	return _jumps[int(fast)]


func allows_fragment(p: Vector2) -> bool:
	for disk in _clearances:
		if Vector2(disk.x, disk.y).distance_squared_to(p) < disk.z:
			return false
	return true
