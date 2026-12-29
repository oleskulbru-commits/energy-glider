extends "res://scripts/test/canyons_plan.gd"

## The procedural variant shares the original route queries with the glider,
## terrain workers, collisions, enemy spawner, rock scatter and sun shafts.
const Base := preload("res://scripts/test/canyons_plan.gd")
const Route := preload("res://scripts/game/biome_route.gd")
enum Feature { SWEEP, FORK, CHICANE, BASIN, GORGE, BRIDGE, SHELF, SLAB, DOUBLE_BEND, VAULT }
const REGION_NAMES := ["Preview", "The Descent", "The Narrows", "The Fracture", "The Abyss"]
const FEATURE_NAMES := ["Banked sweep", "Split passage", "S-bends", "Open basin", "Slot canyon",
		"Stone bridge", "Covered shortcut", "Tilted slab", "Double apex", "Vault"]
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
		var t := inverse_lerp(start, finish, west)
		var envelope := sin(PI * t)
		if slalom:
			return Vector2.ONE * amplitude * envelope * sin(TAU * t)
		return Vector2.ONE * amplitude * envelope * envelope

	func half_width(west: float) -> float:
		var edge := _entry_width if west < sweep else _exit_width
		var distance := minf(west - start, finish - west)
		return lerpf(edge, sweep_width, smoothstep(-45.0, 188.0, distance))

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
		if section.at_boss or feature in [Feature.FORK, Feature.SHELF, Feature.DOUBLE_BEND]:
			if previous_fork_side == side and last_fork_side == side:
				side = -side
			var early := section.at_boss or rng.randf() < 0.5
			var shoulder := rng.randf_range(1.0, 10.0) - 3.0 * section.leg.difficulty
			reach = Base.Reach.new(rng, section.start_m, side if early else -side, scale, early,
					section.end_m - section.start_m, entry, exit, shoulder, zone, feature == Feature.DOUBLE_BEND,
					section.leg.end_m if section.at_boss else 0.0, section.leg.difficulty)
			previous_fork_side = last_fork_side
			last_fork_side = side
		else:
			reach = Channel.new(rng, section, side, scale, entry, exit, zone, feature)
		match feature:
			Feature.BRIDGE: _add_span(reach, Roof.BRIDGE)
			Feature.SHELF: _add_span(reach, Roof.SHELF)
			Feature.SLAB: _add_span(reach, Roof.SLAB)
			Feature.VAULT: _add_span(reach, Roof.VAULT)
		reaches.append(reach)
		entry = reach.half_width(section.leg.end_m + BOSS_EXIT) if section.at_boss else exit
		previous_side = last_side
		last_side = side


## Keep the existing three shader blend coordinates. Coincident edges skip
## a region cleanly on short runs. Every change is on a flat section join.
func _assign_regions(rng: RandomNumberGenerator) -> void:
	var count := mini(4, sections.size())
	var geography := stretch.regions
	if geography:
		count = mini(count, geography.order.size())
		reverse_middle = geography.order[1] == 2
		rim_scale = 0.72 + 0.28 * geography.variant
		landmark_west = geography.landmark_west(stretch.legs)
		landmark_side = geography.side
	region_edges = Vector3.ONE * (stretch.length_m + 500.0)
	if count == 1:
		return
	var cuts: Array[float] = []
	var previous := 0
	for i in range(1, count):
		var target := stretch.length_m * (i + rng.randf_range(-0.24, 0.24)) / count
		if geography and count == geography.order.size():
			target = stretch.length_m * geography.cuts[i - 1]
		var best := previous + 1
		for j in range(best + 1, sections.size() - (count - i) + 1):
			if absf(sections[j].start_m - target) < absf(sections[best].start_m - target):
				best = j
		cuts.append(sections[best].start_m)
		previous = best
	if count == 2:
		region_edges = Vector3.ONE * cuts[0]
	elif count == 3:
		# Collapse the second interior zone when only one fits.
		region_edges = Vector3(cuts[0], cuts[1] if geography else cuts[rng.randi_range(0, 1)], cuts[1])
	else:
		region_edges = Vector3(cuts[0], cuts[1], cuts[2])


func _region(west: float) -> Region:
	if west < region_edges.x: return Region.DESCENT
	if west < region_edges.y: return Region.FRACTURE if reverse_middle else Region.NARROWS
	if west < region_edges.z: return Region.NARROWS if reverse_middle else Region.FRACTURE
	return Region.ABYSS


func _choose_feature(rng: RandomNumberGenerator, section: Route.Section, zone: Region) -> Feature:
	if section.at_boss:
		return Feature.VAULT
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
	var arena := reach_at(-p.x).arena
	if arena > 0.0 and p.distance_to(Vector2(BossDirector.spawn_x_for_tower(-arena), 0.0)) < 240.0 + radius:
		return false
	return super.clear_for_rock(p, radius)
