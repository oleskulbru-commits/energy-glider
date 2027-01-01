extends "res://scripts/test/canyons_plan.gd"

## The procedural variant shares the original route queries with the glider,
## terrain workers, collisions, enemy spawner, rock scatter and sun shafts.
const Base := preload("res://scripts/test/canyons_plan.gd")
const Route := preload("res://scripts/game/biome_route.gd")
enum Feature { SWEEP, FORK, CHICANE, BASIN, GORGE, BRIDGE, SHELF, SLAB, DOUBLE_BEND, VAULT, WEAVE, GATES }
const REGION_NAMES := ["Preview", "The Descent", "The Narrows", "The Fracture", "The Spires", "The Abyss"]
const FEATURE_NAMES := ["Banked sweep", "Split passage", "S-bends", "Open basin", "Slot canyon",
		"Stone bridge", "Covered shortcut", "Tilted slab", "Double apex", "Vault", "Pillar weave", "Open gates"]
const MIN_REACH := 1000.0
const TARGET_REACH := 1150.0
const BOSS_APPROACH := 360.0
const BOSS_EXIT := 180.0

var stretch: Route.Stretch
var sections: Array[Route.Section]
var features: Array[Feature] = []


## One channel can take a long bank, switch direction, pinch into a throat,
## or widen into a combat basin. Both navigation lines coincide here.
class Channel extends Base.Reach:
	var amplitude: float
	var sweep_width: float
	var slalom: bool

	func _init(rng: RandomNumberGenerator, section: Route.Section, side: float, scale: float,
			entry: float, exit: float, zone: Base.Region, feature: Feature) -> void:
		has_fork = false
		super(rng, section.start_m, side, scale, true, section.end_m - section.start_m, entry, exit, 0.0, zone)
		slalom = feature == Feature.CHICANE
		sweep = lerpf(start, finish, rng.randf_range(0.45, 0.55))
		if slalom:
			# The cambers must meet at zero when the outside bank changes sides.
			sweep = (start + finish) * 0.5
			bank_length = minf(bank_length, (finish - start) * 0.2)
		fork = sweep
		slot = sweep
		nose = sweep
		preview = sweep - 90.0
		amplitude = side * scale * rng.randf_range(96.0, 132.0)
		sweep_width = _wide_half_width + 6.0
		match feature:
			Feature.BASIN:
				amplitude *= 0.36
				sweep_width = rng.randf_range(118.0, 162.0)
				bank_height = 1.4
			Feature.GORGE, Feature.VAULT:
				sweep_width = rng.randf_range(18.0, 23.0)
				amplitude *= 0.62
			Feature.CHICANE:
				amplitude *= 0.66
				sweep_width = 34.0 - 9.0 * section.leg.difficulty
			Feature.SWEEP:
				bank_height = 9.0
				bank_length = 265.0
				sweep_width += 12.0

	func lines(west: float) -> Vector2:
		if west <= start or west >= finish:
			return Vector2.ZERO
		if grade and grade.bridge:
			return Vector2.ONE * grade.bridge.wash_z(west)
		var t := inverse_lerp(start, finish, west)
		var envelope := sin(PI * t)
		if slalom:
			return Vector2.ONE * amplitude * envelope * sin(TAU * t)
		return Vector2.ONE * amplitude * envelope * envelope

	func half_width(west: float) -> float:
		var edge := _entry_width if west < sweep else _exit_width
		var distance := minf(west - start, finish - west)
		return lerpf(edge, sweep_width, smoothstep(-45.0, 188.0, distance))

	func outer_edge(west: float, side: float) -> float:
		var edge := super.outer_edge(west, side)
		if grade and grade.ledge_side != 0.0 and grade.ledge_side == side:
			var center := lines(west).x
			return center + side * grade.bank_width(west, (edge - center) * side)
		return edge

	func bank_distance(west: float, lateral: float, pair: Vector2) -> float:
		var distance := super.bank_distance(west, lateral, pair)
		if grade and grade.ledge_side != 0.0:
			var across := (lateral - pair.x) * grade.ledge_side
			if across > 0.0:
				return across - grade.bank_width(west, across - distance)
		return distance

	func bank_rise(west: float, from_wide: float) -> float:
		var direction := amplitude if not slalom or west < sweep else -amplitude
		if from_wide * direction <= 0.0:
			return 0.0
		var apex := sweep
		if slalom:
			apex = lerpf(start, finish, 0.3 if west < sweep else 0.7)
		var weight := 1.0 - smoothstep(0.0, bank_length, absf(west - apex))
		var shoulder := smoothstep(1.0, sweep_width, absf(from_wide))
		return bank_height * weight * shoulder * (1.0 - smoothstep(sweep_width, sweep_width + 36.0, absf(from_wide)))


## Long recovery straights. One bank projects much further than the other,
## then both recede to make room for combat. A jump already forms a third
## spur, so put both new ones opposite it and leave the takeoff intact.
class Basin extends Channel:
	const SPACING := 4.0
	const MIN_SHOULDER := 48.0
	var _banks := PackedVector2Array()
	var _first: float
	var _rate: float

	# Bake once after the grade is known. Collision, distant terrain and
	# dressing sample the same profile without re-evaluating it per vertex.
	func shape_banks(departure_end: float) -> void:
		_first = maxf(departure_end, lerpf(start, finish, 0.065))
		var ledge := grade.ledge_side != 0.0
		# Without a shelf, move the peaks closer together so the opening
		# between them doesn't become another long straight.
		var entry_peak := minf(_first + 300.0, lerpf(start, sweep, 0.54 if ledge else 0.64))
		# Anchor the release to the actual jump approach on long climbs.
		var entry_end := maxf(lerpf(start, sweep, 0.90), grade.run_up - 115.0) if ledge else sweep
		var exit_foot := grade.lip + 12.0 if ledge else sweep
		var exit_peak := lerpf(sweep, finish, 0.69 if ledge else 0.36)
		var steps := ceili((finish - _first) / SPACING)
		_rate = steps / (finish - _first)
		for i in steps + 1:
			var west := _first + i / _rate
			var width := half_width(west)
			var weight := smoothstep(_first, entry_peak, west) * (1.0 - smoothstep(entry_peak, entry_end, west))
			var side := -signf(amplitude)
			if west > exit_foot:
				weight = smoothstep(exit_foot, exit_peak, west) * (1.0 - smoothstep(exit_peak, finish, west))
				if not ledge:
					side = -side
			var opposite := grade.bank_width(west, width) if ledge else width
			# Fade the new spurs where the existing shelf already narrows
			# the wash. At full strength the pair takes 39% of its width.
			weight *= maxf(0.0, inverse_lerp(0.30, 1.0, opposite / width))
			var deep := width - minf(width - MIN_SHOULDER, width * 0.62) * weight
			var shallow := opposite - width * 0.16 * weight
			_banks.append(Vector2(deep, shallow) if side < 0.0 else Vector2(shallow, deep))

	func wash_widths(west: float) -> Vector2:
		if west <= _first or west >= finish:
			return super.wash_widths(west)
		var sample := (west - _first) * _rate
		var i := mini(floori(sample), _banks.size() - 2)
		return _banks[i].lerp(_banks[i + 1], sample - i)

	func outer_edge(west: float, side: float) -> float:
		var widths := wash_widths(west)
		return lines(west).x + (-widths.x if side < 0.0 else widths.y)

	func bank_distance(west: float, lateral: float, pair: Vector2) -> float:
		var widths := wash_widths(west)
		var across := lateral - pair.x
		return maxf(-across - widths.x, across - widths.y)


func _init(layout: Route.Stretch, scale := 1.0) -> void:
	stretch = layout
	super(layout.seed_value, scale, 0, layout.tower_offsets())


func _build_course(rng: RandomNumberGenerator, scale: float, offsets: Array[float]) -> void:
	sections = Route.sections(stretch, MIN_REACH, TARGET_REACH, BOSS_APPROACH, BOSS_EXIT)
	assert(not sections.is_empty())
	towers.clear()
	for x in offsets:
		if not towers.is_empty():
			_tower_midpoints.append((-towers[-1].x - x) * 0.5)
		towers.append(Vector2(x, 0.0))
	first_rocks = 230.0
	last_rocks = sections[-1].end_m
	_assign_regions(rng)
	var entry := 260.0 if sections[0].start_m > 0.0 else 82.0
	var previous_side := 0.0
	var last_side := 0.0
	var last_fork_side := 0.0
	var previous_fork_side := 0.0
	for section in sections:
		if not reaches.is_empty():
			_joins.append(section.start_m)
		var zone := _region(section.start_m)
		rng.seed = section.seed_value
		var feature := _choose_feature(rng, section, zone)
		features.append(feature)
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		if previous_side == side and last_side == side:
			side = -side
		var exit := rng.randf_range(108.0, 138.0) if section.at_tower else rng.randf_range(45.0, 69.0)
		var reach: Base.Reach
		if feature in [Feature.WEAVE, Feature.GATES]:
			if previous_fork_side == side and last_fork_side == side:
				side = -side
			reach = Base.SpireRun.new(rng, section.start_m, side, scale, section.end_m - section.start_m,
					entry, exit, feature == Feature.GATES)
		elif section.at_boss or feature in [Feature.FORK, Feature.SHELF, Feature.DOUBLE_BEND]:
			if previous_fork_side == side and last_fork_side == side:
				side = -side
			var early := section.at_boss or rng.randf() < 0.5
			var shoulder := rng.randf_range(1.0, 10.0) - 3.0 * section.leg.difficulty
			reach = Base.Reach.new(rng, section.start_m, side if early else -side, scale, early,
					section.end_m - section.start_m, entry, exit, shoulder, zone, feature == Feature.DOUBLE_BEND,
					section.leg.end_m if section.at_boss else 0.0, section.leg.difficulty)
		elif feature == Feature.BASIN:
			reach = Basin.new(rng, section, side, scale, entry, exit, zone, feature)
		else:
			reach = Channel.new(rng, section, side, scale, entry, exit, zone, feature)
		if reach.has_fork:
			previous_fork_side = last_fork_side
			last_fork_side = side
		match feature:
			Feature.BRIDGE: _add_span(reach, Roof.BRIDGE)
			Feature.SHELF: _add_span(reach, Roof.SHELF)
			Feature.SLAB: _add_span(reach, Roof.SLAB)
			Feature.VAULT: _add_span(reach, Roof.VAULT)
		reaches.append(reach)
		entry = reach.half_width(section.leg.end_m + BOSS_EXIT) if section.at_boss else exit
		previous_side = last_side
		last_side = side
	_plan_elevation()
	for i in reaches.size():
		if reaches[i] is Basin:
			(reaches[i] as Basin).shape_banks(sections[i].leg.start_m + Route.TOWER_DEPARTURE_M)


# Work after horizontal planning. No layout RNG is consumed and each reach
# meets the next at the same height, even on a rebased campaign visit.
func _plan_elevation() -> void:
	for i in reaches.size():
		var r := reaches[i]
		var section := sections[i]
		var g := Grade.new(r.start, r.finish)
		r.grade = g
		if section.at_boss or i == 0:
			continue
		if r is Base.SpireRun:
			g.terrace = 20.0 if features[i] == Feature.WEAVE else 16.0
		elif features[i] in [Feature.BRIDGE, Feature.SLAB] and r.finish - r.start >= 920.0:
			# The centre line stays in the ravine. Add a second, diagonal
			# path from bank to bank with enough run to climb without boost.
			r.sweep = (r.start + r.finish) * 0.5
			r.fork = r.sweep
			r.slot = r.sweep
			r.nose = r.sweep
			r.preview = r.sweep - 90.0
			var span := r.span
			span.west = r.sweep
			span.z = (r as Channel).amplitude
			span.length = 2.0 * Grade.Bridge.HALF_SPAN
			span.soffit = Grade.Bridge.SOFFIT
			g.bridge = Grade.Bridge.new(r.sweep, r.finish - r.start, span.z)
			span.crossing = g.bridge
		elif r.region == Region.NARROWS or features[i] in [Feature.GORGE, Feature.SHELF]:
			g.channel = 10.0 + posmod(section.seed_value, 5)
		elif r.has_fork and r.region in [Region.FRACTURE, Region.ABYSS]:
			g.channel = 8.0 + posmod(section.seed_value, 4)

	# Choose one lookout per group of eligible towers. Reserve both adjacent
	# reaches so neither a bridge nor another crest can cut the runout short.
	var last_lookout := -4
	for i in range(1, reaches.size() - 1):
		var s := sections[i]
		var next := sections[i + 1]
		if not s.at_tower or s.at_boss or next.at_boss or s.leg.tower - last_lookout < 4:
			continue
		var up := reaches[i].grade
		var down := reaches[i + 1].grade
		if up.bridge or down.bridge or up.terrace > 0.0 or down.terrace > 0.0:
			continue
		if reaches[i].span or reaches[i + 1].span:
			continue
		var pad := s.end_m
		var foot := maxf(up.start + 16.0, s.start_m + Route.TOWER_DEPARTURE_M)
		var length := pad - 105.0 - foot
		if length < 610.0:
			continue
		last_lookout = s.leg.tower
		for g in [up, down]:
			g.rise = minf(length * 0.065, 42.0 + posmod(s.seed_value, 9))
			g.climb = Vector2(foot, pad - 105.0)
			g.descent = Vector2(pad + Route.TOWER_DEPARTURE_M, minf(down.finish - 32.0, pad + 690.0))
			g.tower = true
			g.channel = 0.0

	# A long open reach can crest and fall in its own right. Keep the
	# descent clear of blind forks, stone roofs, tower pads and boss arenas.
	for i in range(1, reaches.size()):
		var g := reaches[i].grade
		if g.tower or features[i] not in [Feature.BASIN, Feature.SWEEP]:
			continue
		var foot := maxf(g.start, sections[i].start_m + Route.TOWER_DEPARTURE_M)
		var length := g.finish - foot
		if length < 970.0:
			continue
		g.channel = 0.0
		var crest := foot + length * 0.64
		g.climb = Vector2(foot, crest)
		g.descent = Vector2(crest, g.finish)
		g.rise = minf((crest - foot) * 0.067, 44.0 + posmod(sections[i].seed_value, 12))

	# Interleave optional rock runs with the normal low route. Leave a clear
	# landing even at boost speed, before a chokepoint, tower or split.
	for i in range(1, reaches.size()):
		var g := reaches[i].grade
		if g.tower or g.channel > 0.0 or features[i] not in [Feature.CHICANE, Feature.BASIN, Feature.SWEEP]:
			continue
		var lip := g.climb.y - 16.0 if g.rise > 0.0 else lerpf(g.start, g.finish, 0.60)
		if lip - g.start < 446.0 or g.finish - lip < 260.0:
			continue
		var channel := reaches[i] as Channel
		g.ledge_side = signf(channel.amplitude) * (-1.0 if channel.slalom else 1.0)
		g.lip = lip
		g.run_up = lip - (96.0 + posmod(sections[i].seed_value, 25))


## The campaign orders the middle regions. Fit as many as there are whole
## sections, keeping a dedicated exit whenever there are at least two.
func _assign_regions(rng: RandomNumberGenerator) -> void:
	var geography := stretch.regions
	var count := mini(sections.size(), geography.order.size() if geography else 5)
	if geography:
		# Geography IDs start at zero for the Descent. Move any omitted
		# interior to the empty slot immediately before the Abyss.
		for i in 3:
			var visit_index := geography.order.find(i + 1)
			interior_slots[i] = visit_index - 1 if visit_index > 0 else 2
		rim_scale = 0.72 + 0.28 * geography.variant
		landmark_west = geography.landmark_west(stretch.legs)
		landmark_side = geography.side
	elif count in [3, 4]:
		# Short standalone courses can also sample any of the interiors.
		var first := rng.randi_range(0, 2)
		interior_slots = Vector3i(first, (first + 1) % 3, (first + 2) % 3)
	region_edges = Vector4.ONE * (stretch.length_m + 500.0)
	if count == 1:
		return
	var previous := 0
	for i in range(1, count):
		var target := stretch.length_m * (i + rng.randf_range(-0.24, 0.24)) / count
		if geography and count == geography.order.size():
			target = stretch.length_m * geography.cuts[i - 1]
		var best := previous + 1
		for j in range(best + 1, sections.size() - (count - i) + 1):
			if absf(sections[j].start_m - target) < absf(sections[best].start_m - target):
				best = j
		region_edges[i - 1] = sections[best].start_m
		previous = best
	for i in range(count - 1, 4):
		region_edges[i] = region_edges[count - 2]


func _region(west: float) -> Region:
	if west < region_edges.x: return Region.DESCENT
	if west >= region_edges.w: return Region.ABYSS
	var slot := int(west >= region_edges.y) + int(west >= region_edges.z)
	if slot == interior_slots.x: return Region.NARROWS
	if slot == interior_slots.y: return Region.FRACTURE
	return Region.SPIRES


func _choose_feature(rng: RandomNumberGenerator, section: Route.Section, zone: Region) -> Feature:
	if section.at_boss:
		return Feature.VAULT
	if zone == Region.SPIRES:
		if features[-1] == Feature.WEAVE: return Feature.GATES
		if features[-1] == Feature.GATES: return Feature.WEAVE
		return Feature.GATES if section.pace == Route.Pace.RECOVERY else Feature.WEAVE
	# Introduce both lines before the second recovery, even on a short visit.
	if features.is_empty() and sections.size() == 2:
		return Feature.FORK
	if reaches.size() == 1 and not reaches[0].has_fork:
		return Feature.SHELF if section.pace == Route.Pace.PRESSURE else Feature.FORK
	var pool: Array[Feature]
	match section.pace:
		Route.Pace.REVEAL:
			pool = [Feature.VAULT, Feature.VAULT, Feature.BRIDGE]
		Route.Pace.RECOVERY:
			pool = [Feature.SWEEP, Feature.BASIN, Feature.BASIN]
		Route.Pace.PRESSURE:
			pool = [Feature.CHICANE, Feature.DOUBLE_BEND, Feature.GORGE, Feature.SHELF]
		_:
			pool = [Feature.SWEEP, Feature.FORK, Feature.FORK, Feature.BRIDGE]
	if section.pace == Route.Pace.PRESSURE:
		match zone:
			Region.DESCENT: pool.append(Feature.FORK)
			Region.NARROWS: pool.append_array([Feature.SHELF, Feature.GORGE, Feature.GORGE])
			Region.FRACTURE: pool.append_array([Feature.SLAB, Feature.SLAB, Feature.DOUBLE_BEND])
			Region.ABYSS: pool.append_array([Feature.GORGE, Feature.CHICANE])
	elif section.pace == Route.Pace.FLOW:
		match zone:
			Region.DESCENT: pool.append(Feature.FORK)
			Region.NARROWS: pool.append(Feature.BRIDGE)
			Region.FRACTURE: pool.append_array([Feature.SLAB, Feature.SLAB])
			Region.ABYSS: pool.append(Feature.SWEEP)
		# Guarantee a choice of lines even on long stretches of single washes.
		if reaches.size() >= 2 and not reaches[-1].has_fork and not reaches[-2].has_fork:
			return Feature.FORK
	# Vary the balance of open bends, split routes and rock roofs without
	# changing compulsory forks, boss reaches or combat recovery sections.
	if stretch.regions and section.pace in [Route.Pace.FLOW, Route.Pace.PRESSURE]:
		match stretch.regions.variant:
			0: pool.append_array([Feature.SWEEP, Feature.BASIN])
			1: pool.append_array([Feature.FORK, Feature.DOUBLE_BEND])
			2: pool.append_array([Feature.BRIDGE, Feature.SHELF])
	if not features.is_empty():
		var recent := features[-1]
		while pool.has(recent):
			pool.erase(recent)
	return pool[rng.randi_range(0, pool.size() - 1)]


func clear_for_rock(p: Vector2, radius: float) -> bool:
	var reach := reach_at(-p.x)
	var arena := reach.arena
	if arena > 0.0 and p.distance_to(Vector2(BossDirector.spawn_x_for_tower(-arena), 0.0)) < 240.0 + radius:
		return false
	if reach.grade and (reach.grade.bridge or reach.grade.ledge_side != 0.0):
		var across := p.y - offset - reach.lines(-p.x).x
		if reach.grade.cut_distance(-p.x, across) < radius:
			return false
	return super.clear_for_rock(p, radius)
