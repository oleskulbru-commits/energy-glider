extends "res://scripts/test/procedural_fractured_plan.gd"

## One immutable layout for a campaign visit or the F6 run. Each crossing uses
## the short course's fork and landing tests, in its own local coordinates.
const Plan := preload("res://scripts/test/procedural_fractured_plan.gd")
const Route := preload("res://scripts/game/biome_route.gd")
const SHORE_M := 740.0
enum Region { ORIGINAL, UPLIFT, CONTINENTAL, SHATTERED }
const REGION_NAMES := ["Broken Plains", "Uplift", "Continental", "Shattered"]

var towers: Array[Vector2] = []
var crossings: Array[Crossing] = []
var boundaries := PackedFloat32Array()
var arenas: Array[Vector2] = []
var platforms: Array[Platform] = []
var bonus_shelves: Dictionary[int, float] = {}
var entry_blend := 385.0
var exit_blend := 520.0


# A combat shelf between two broken sections. Taper both ends to a narrow
# landing and let one shoulder project farther into the surrounding plates.
class Platform:
	var center: float
	var reach: float
	var width: float
	var skew: float

	func _init(value: int, start: float, finish: float, tower: float) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = value
		center = tower if tower >= 0.0 else lerpf(start, finish, rng.randf_range(0.36, 0.64))
		reach = minf((finish - start) * 0.52, rng.randf_range(175.0, 310.0))
		width = rng.randf_range(91.0, 149.0)
		skew = rng.randf_range(-0.58, 0.58)

	func flank(west: float, z: float, wind: float, bend: float) -> float:
		var along := absf(west - center + skew * z + 42.0 * wind)
		var shelf := 1.0 - smoothstep(0.21 * reach, reach, along)
		var radius := maxf(36.0, lerpf(46.0, width, shelf) + 54.0 * wind)
		var drift := clampf(bend * 0.65, 24.0 - radius, radius - 24.0)
		return smoothstep(radius - 19.0, radius + 32.0, absf(z - drift))


class Crossing extends Plan:
	var center: float
	var region: Region
	var radius: float
	var index: int

	func _init(value: int, west: float, type: Region, half_span: float, ordinal: int) -> void:
		center = west
		region = type
		radius = half_span
		index = ordinal
		var runout := minf(130.0, radius * 0.27)
		super(value, radius - runout if radius < SHORE_M else 0.0)
		# Shared route sites, their joins and ramp endpoints all live in
		# world space. Protected offsets and the exclusion discs stay local.
		var shift := Vector2(CENTER - west, 0.0)
		for site in sites:
			site.p += shift
			for i in site.joined.size():
				site.joined[i] += shift
		for ramp in ramps:
			ramp.target += shift
			ramp.lip += shift
			ramp.start += shift
		geology = Geology.new(value, west)

	func _shape_crossing(route: Array[Site], fast: bool) -> void:
		super._shape_crossing(route, fast)
		var takeoff: Site = ramps.back().slab
		if region == Region.CONTINENTAL and not fast:
			# Weld adjacent shelves into combat platforms. Keep all launch
			# gaps open and do not change either fork's shared junctions.
			for i in range(1, route.size() - 1):
				var a := route[i]
				var b := route[i + 1]
				if a.kind != Kind.SHELF or b.kind != Kind.SHELF or a == takeoff:
					continue
				if not a.joined.has(b.p) and (a.joined.is_empty() or b.joined.is_empty()):
					_join(a, b)
					_jumps[0] -= 1
		elif fast and region in [Region.UPLIFT, Region.SHATTERED]:
			# Add a second takeoff only on an aligned, unshared approach.
			var best := -1
			var score := 0.62
			for i in range(1, route.size() - 1):
				var site := route[i]
				if site.kind != Kind.LEAP or site == takeoff:
					continue
				var alignment := route[i - 1].p.direction_to(site.p).dot(site.p.direction_to(route[i + 1].p))
				if alignment > score:
					score = alignment
					best = i
			if best >= 0:
				ramps.append(Ramp.new(route[best - 1], route[best], route[best + 1], geology))


class RegionalGeology extends Geology:
	var bands: Array[Crossing]
	var limits: PackedFloat32Array
	var scarp_scale := 1.0

	func _init(value: int, regions: Array[Crossing], edges: PackedFloat32Array) -> void:
		super(value, regions[0].center)
		bands = regions
		limits = edges
		faults.clear()
		for band in bands:
			faults.append_array(band.geology.faults)

	func nearest(p: Vector2) -> Fault:
		return bands[limits.bsearch(-p.x)].geology.nearest(p)

	func buckle(p: Vector2, clearance: float) -> float:
		# Only broken fragments outside the protected jumps use this lift.
		return super.buckle(p, clearance) * lerpf(1.0, scarp_scale, smoothstep(48.0, 104.0, clearance))

	func fold(x: float, z: float) -> float:
		var band := bands[limits.bsearch(-x)]
		var d := absf(x + band.center) * SHORE_M / band.radius
		# The fold's final blend is zero between crossings.
		if d >= 690.0:
			return 0.0
		var y := band.geology.fold(x, z)
		# Carry elevation through the actual mesh AND the reference height
		# used by the hover probes. Return to grade before the next band.
		if band.region == Region.UPLIFT:
			y += 15.0 * (band.radius / SHORE_M) * sin(z * 0.009) * (1.0 - smoothstep(430.0, 694.0, d))
		return y * (1.0 - smoothstep(570.0, 690.0, d))


func _init(value: int, offsets: Array[float], visit: Route.Stretch = null) -> void:
	super(value)
	sites.clear()
	ramps.clear()
	_jumps = [0, 0]
	for x in offsets:
		towers.append(Vector2(x, 0.0))
	var centers: Array[float] = []
	var radii: Array[float] = []
	var geography := visit.regions if visit else null
	if visit:
		arenas = visit.boss_sites()
		var spacing := 1640.0
		if geography:
			spacing += 150.0 * (1 - geography.variant)
		# Bound the fades on very short visits so they cannot bury a whole
		# crossing. Only the dry runouts can extend into the blends.
		entry_blend = minf(entry_blend, visit.legs[0].end_m * 0.30)
		exit_blend = minf(exit_blend, (visit.length_m - visit.legs[-1].start_m) * 0.32)
		for leg in visit.legs:
			var start := leg.start_m + Route.TOWER_DEPARTURE_M
			if leg == visit.legs[0]:
				start = entry_blend - 85.0
			var end := leg.end_m - (510.0 if leg.boss else 80.0)
			if leg == visit.legs[-1]:
				end = minf(end, visit.length_m - exit_blend + 85.0)
			# Reserve a crossing on every approach, even if a full pair of
			# forks would not fit between the protected departure and arrival.
			var count := maxi(1, roundi((end - start) / spacing))
			# Put the bonus on solid ground between complete crossings. On a
			# short leg use the last landing, well before the numbered tower.
			var gap := 0.0
			var split := ceili(count * 0.5)
			if leg.has_bonus:
				gap = Route.TOWER_DEPARTURE_M + 110.0
				if count == 1:
					end = minf(end - gap if leg.boss else end, leg.end_m - gap - 80.0)
					bonus_shelves[leg.tower] = end + 55.0
				else:
					end -= gap
					bonus_shelves[leg.tower] = lerpf(start, end, float(split) / count) + 55.0
			var half_slot := 0.5 * (end - start) / count
			var radius := minf(SHORE_M, half_slot)
			for j in count:
				var center := lerpf(start, end, (j + 0.5) / count)
				if j >= split:
					center += gap
				if geography:
					var room := minf(175.0, half_slot - radius)
					var roll := float(hash([leg.seed_value, j, "shore"]) % 65536) / 65535.0
					center += lerpf(-room, room, roll)
				centers.append(center)
				radii.append(radius)
	else:
		# The first two reference legs share a crossing, with tower one on its hub.
		for i in range(1, towers.size()):
			centers.append(-towers[0].x if i == 1 else -(towers[i - 1].x + towers[i].x) * 0.5)
			radii.append(SHORE_M)
	var slot := 0
	for i in centers.size():
		var west := centers[i]
		var region := (floori(west * Region.size() / visit.length_m) if visit else (i + 1) / 2) as Region
		if geography:
			# Change only between complete crossings. Reserve a crossing for
			# each remaining region where the visit is long enough.
			if centers.size() < geography.order.size():
				slot = i
			elif i > 0 and slot + 1 < geography.order.size():
				if west >= geography.cuts[slot] * visit.length_m or centers.size() - i < geography.order.size() - slot:
					slot += 1
			region = geography.order[slot] as Region
		var band := Crossing.new(value + 104729 * i, west, region, radii[i], i)
		if not crossings.is_empty():
			var previous := crossings[i - 1]
			boundaries.append((previous.center + previous.radius + west - band.radius) * 0.5)
		crossings.append(band)
		sites.append_array(band.sites)
		ramps.append_array(band.ramps)
		for j in 2:
			_jumps[j] += band._jumps[j]
	if visit:
		var start := 0.0
		for i in range(crossings.size() + 1):
			var end := visit.length_m
			if i < crossings.size():
				end = crossings[i].center - crossings[i].forks[0].extent
			var tower := -1.0
			for leg in visit.legs:
				if leg.end_m >= start and leg.end_m <= end:
					tower = leg.end_m
					break
			platforms.append(Platform.new(hash([value, i, "platform"]), start, end, tower))
			if i < crossings.size():
				start = crossings[i].center + crossings[i].forks[1].extent
	var regional := RegionalGeology.new(value, crossings, boundaries)
	geology = regional
	if geography:
		regional.scarp_scale = 0.55 + 0.225 * geography.variant
		if geography.landmark_leg >= 0:
			var band := crossing(geography.landmark_west(visit.legs))
			# A curving comb of tall rock fins. Outcrops only grow on real
			# broken slabs, never on the jump paths or in open space.
			for i in range(-3, 4):
				var p := Vector2(-CENTER + i * 72.0, geography.side * (350.0 - 9.0 * i * i))
				if band.allows_fragment(p):
					band.outcrops.append(Vector4(p.x, p.y, 87.0, 64.0 - absf(i) * 6.0))


func crossing(west: float) -> Crossing:
	return crossings[boundaries.bsearch(west)]


func route_z(west: float, fast: bool = false) -> float:
	if crossings.is_empty():
		return super.route_z(west, fast)
	var band := crossing(west)
	var d := west - band.center
	var arm := band.forks[0 if d < 0.0 else 1]
	var end := absf(d)
	return arm.offset(end, fast) * (1.0 - smoothstep(arm.extent + 10.0, band.radius, end))


func allows_fragment(p: Vector2) -> bool:
	if crossings.is_empty():
		return super.allows_fragment(p)
	var band := crossing(-p.x)
	return band.allows_fragment(Vector2(p.x + band.center - CENTER, p.y))


func outcrop_height(p: Vector2) -> float:
	var band := crossing(-p.x)
	return band.outcrop_height(Vector2(p.x + band.center - CENTER, p.y))
