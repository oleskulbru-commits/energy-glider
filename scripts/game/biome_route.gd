extends RefCounted

## Plan the route once on the main thread. Each biome consumes its own stretch in
## local west-positive metres. Mesh workers never advance the layout RNG.
const Spec := preload("res://scripts/game/biome_stretch.gd")
const Regions := preload("res://scripts/game/biome_regions.gd")
const Schedule := preload("res://scripts/game/level_run_generator.gd")
const Segment := preload("res://scripts/game/level_run_segment.gd")
## Measured west from the tower centre. Give the rider two seconds to steer
## after control returns, even with a fully upgraded boost.
const TOWER_DEPARTURE_M := PlayerRig.SPAWN_WEST_OFFSET_M + 2.0 * GliderPhysics.BOOST_ABSOLUTE_MAX
enum Pace { FLOW, PRESSURE, RECOVERY, REVEAL }


class Leg:
	var tower: int
	var start_m: float
	var end_m: float
	var difficulty: float
	var boss: bool
	var has_bonus := false
	var seed_value: int


class Stretch:
	var biome: Spec.Biome
	var previous := -1
	var following := -1
	var origin_m: float
	var length_m := 0.0
	var seed_value: int
	var legs: Array[Leg] = []
	var regions: Regions

	func tower_offsets() -> Array[float]:
		var offsets: Array[float] = []
		for leg in legs:
			offsets.append(-leg.end_m)
		return offsets

	## Local centres for biomes with towers on the westbound axis.
	func boss_sites() -> Array[Vector2]:
		var sites: Array[Vector2] = []
		for leg in legs:
			if leg.boss:
				sites.append(Vector2(BossDirector.spawn_x_for_tower(-leg.end_m), 0.0))
		return sites


class Section:
	var leg: Leg
	var start_m: float
	var end_m: float
	var pace: Pace
	var seed_value: int
	var at_tower: bool
	var at_boss: bool


## A partial recipe may start anywhere on the real campaign schedule. Invalid
## itineraries fail as a whole, before invoking a biome or touching LevelRun.
static func build(world_seed: int, recipe: Array[Spec], first_tower := 1) -> Array[Stretch]:
	if first_tower < 1 or recipe.is_empty():
		return []
	var last := first_tower - 1
	for spec in recipe:
		if spec == null or not Spec.Biome.values().has(spec.biome) or spec.tower_count < 1:
			return []
		last += spec.tower_count
	if last > Schedule.SEGMENT_COUNT:
		return []
	var segments := Schedule.generate(world_seed)
	var cursor := first_tower - 1
	var distance := 0.0
	for i in cursor:
		distance += segments[i].length_m
	var result: Array[Stretch] = []
	for i in recipe.size():
		var spec := recipe[i]
		var stretch := Stretch.new()
		stretch.biome = spec.biome
		stretch.origin_m = distance
		stretch.seed_value = hash([world_seed, spec.biome, cursor])
		if i > 0:
			stretch.previous = recipe[i - 1].biome
		if i + 1 < recipe.size():
			stretch.following = recipe[i + 1].biome
		for j in spec.tower_count:
			var segment: Segment = segments[cursor]
			var leg := Leg.new()
			leg.tower = segment.index
			leg.start_m = stretch.length_m
			stretch.length_m += segment.length_m
			leg.end_m = stretch.length_m
			leg.difficulty = clampf(segment.intensity + spec.difficulty_bias, 0.0, 1.0)
			leg.boss = BossDirector.is_boss_tower(leg.tower)
			leg.seed_value = hash([stretch.seed_value, leg.tower])
			stretch.legs.append(leg)
			distance += segment.length_m
			cursor += 1
		result.append(stretch)
	return result


## Each generator supplies its safe minimum turning distance, preferred spacing
## and boss clearances. Give longer legs more decisions, with unequal spacing.
static func sections(stretch: Stretch, minimum: float, preferred: float,
		before_boss: float, after_boss: float) -> Array[Section]:
	if stretch.legs.is_empty() or minimum <= 0.0 or preferred < minimum or before_boss < 0.0 or after_boss < 0.0:
		return []
	var result: Array[Section] = []
	# The previous tower can belong to another biome, or be outside this
	# isolated playtest. Preserve its departure apron in either case.
	var previous_boss := BossDirector.is_boss_tower(stretch.legs[0].tower - 1)
	var previous := Pace.REVEAL if previous_boss else Pace.FLOW
	for leg in stretch.legs:
		var rng := RandomNumberGenerator.new()
		rng.seed = leg.seed_value
		var start := leg.start_m + (after_boss if previous_boss else 0.0)
		var end := leg.end_m - (before_boss if leg.boss else 0.0)
		var available := end - start
		if available < minimum:
			return []
		var target := preferred * rng.randf_range(0.90, 1.15) * lerpf(1.09, 0.88, leg.difficulty)
		var count := clampi(roundi(available / target), 1, floori(available / minimum))
		for i in count:
			var section := Section.new()
			section.leg = leg
			section.seed_value = hash([leg.seed_value, i])
			section.at_tower = i == count - 1
			section.at_boss = section.at_tower and leg.boss
			section.start_m = start
			var left := count - i
			var slack := (end - start) / left - minimum
			# Metre-aligned joins compare identically in Vector3 shader inputs,
			# packed float lookups and the double-precision route planner.
			section.end_m = end if left == 1 else start + minimum + floorf(slack * rng.randf_range(0.46, 1.54))
			if section.at_boss or (section.at_tower and leg == stretch.legs[-1]):
				section.pace = Pace.REVEAL
			elif result.is_empty() and not previous_boss:
				section.pace = Pace.FLOW
			elif previous == Pace.PRESSURE or (previous == Pace.REVEAL and i == 0):
				section.pace = Pace.RECOVERY
			elif previous == Pace.RECOVERY:
				section.pace = Pace.FLOW
			elif rng.randf() < 0.46 + 0.45 * leg.difficulty or (result.size() > 1 and result[-2].pace == Pace.FLOW):
				section.pace = Pace.PRESSURE
			else:
				section.pace = Pace.FLOW
			result.append(section)
			start = section.end_m
			previous = section.pace
		previous_boss = leg.boss
	return result
