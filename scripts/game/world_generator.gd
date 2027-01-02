extends RefCounted

## Build once per campaign seed. No scene nodes, global RNG, save access or
## LevelRun mutation. Terrain builders can read the plan in any chunk order.
const Route := preload("res://scripts/game/biome_route.gd")
const Spec := Route.Spec
const Schedule := Route.Schedule
const MIN_TOWERS := 3
const MAX_TOWERS := 8


class Plan:
	var world_seed: int
	var stretches: Array[Route.Stretch]
	var tower_distances := PackedFloat64Array()
	var _tower_visits := PackedInt32Array()

	func _init(value: int, visits: Array[Route.Stretch]) -> void:
		world_seed = value
		stretches = visits
		for i in visits.size():
			var stretch := visits[i]
			for leg in stretch.legs:
				tower_distances.append(stretch.origin_m + leg.end_m)
				_tower_visits.append(i)

	## The tower itself belongs to the stretch on its approach.
	func for_tower(tower: int) -> Route.Stretch:
		if tower < 1 or tower > _tower_visits.size():
			return null
		return stretches[_tower_visits[tower - 1]]

	## Match LevelLayout's westbound progression, including the exact point
	## of departure from a tower. Extend the end biomes past the course.
	func at_world_x(world_x: float, origin_x := 0.0) -> Route.Stretch:
		var index := tower_distances.bsearch(origin_x - world_x, false)
		return for_tower(mini(index + 1, tower_distances.size()))

	## Return all visits intersecting a chunk or streaming window in route
	## order. Expand the window by the renderer's blend margin if needed.
	func covering(a_x: float, b_x: float, origin_x := 0.0) -> Array[Route.Stretch]:
		var first := at_world_x(maxf(a_x, b_x), origin_x)
		var last := at_world_x(minf(a_x, b_x), origin_x)
		return stretches.slice(stretches.find(first), stretches.find(last) + 1)


## Empty itinerary rolls a fresh route. An explicit one must account for
## every campaign tower. Never silently truncate or pad an authored world.
static func generate(world_seed: int, itinerary: Array[Spec] = []) -> Plan:
	var recipe := _roll(world_seed) if itinerary.is_empty() else itinerary
	var visits := Route.build(world_seed, recipe)
	if visits.is_empty() or visits[-1].legs[-1].tower != Schedule.SEGMENT_COUNT:
		return null
	return Plan.new(world_seed, visits)


static func _roll(world_seed: int) -> Array[Spec]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, "biomes"])
	var count := rng.randi_range(7, 9)
	var recipe: Array[Spec] = []
	var remaining := Schedule.SEGMENT_COUNT
	var metres := Schedule.total_journey_m()
	var bag: Array = []
	var last := -1
	for i in count:
		if bag.is_empty():
			bag = Spec.Biome.values()
		# Each cycle features every biome once. Start on familiar dunes and
		# avoid repeating the previous landscape when a new cycle begins.
		var choices := bag.duplicate()
		choices.erase(last)
		var kind: Spec.Biome = Spec.Biome.DUNES if i == 0 else choices[rng.randi_range(0, choices.size() - 1)]
		bag.erase(kind)
		last = kind
		# Late legs are several times longer. Budget in metres, then snap
		# to a tower while reserving feasible lengths for every later visit.
		var left := count - i - 1
		var minimum := maxi(MIN_TOWERS, remaining - left * MAX_TOWERS)
		var maximum := mini(MAX_TOWERS, remaining - left * MIN_TOWERS)
		# Cap before adding variation. The much shorter opening legs would
		# otherwise always run to the eighth tower, whatever the seed.
		var cursor := Schedule.SEGMENT_COUNT - remaining
		var available := 0.0
		for j in maximum:
			available += Schedule.DISTANCE_SCHEDULE_M[cursor + j]
		var target := minf(metres / (left + 1), available) * rng.randf_range(0.70, 1.30)
		var length := 0.0
		var towers := 0
		while towers < maximum:
			var distance := Schedule.DISTANCE_SCHEDULE_M[cursor + towers]
			if towers >= minimum and length + distance * 0.5 > target:
				break
			towers += 1
			length += distance
		recipe.append(Spec.new(kind, towers))
		remaining -= towers
		metres -= length
	return recipe
