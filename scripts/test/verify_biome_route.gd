extends SceneTree

## godot --headless --script res://scripts/test/verify_biome_route.gd
const Spec := preload("res://scripts/game/biome_stretch.gd")
const Route := preload("res://scripts/game/biome_route.gd")
const Canyon := preload("res://scripts/test/procedural_canyons_plan.gd")
const Terrain := preload("res://scripts/test/canyons_combat_terrain.gd")
const SEEDS := 256
var errors := 0
var context := ""
var features_seen := {}
var layouts := 0


func _initialize() -> void:
	_check_itinerary()
	for count: int in [1, 2, 4, 8, 12]:
		_batch(1, count)
	_batch(33, 8)
	# Exercise every contiguous selection a designer can make, including
	# starting immediately after a boss or ending between two bosses.
	for first in range(1, LevelRunGenerator.SEGMENT_COUNT + 1):
		for last in range(first, LevelRunGenerator.SEGMENT_COUNT + 1):
			var sample := (first == 1 and last in [1, 8, 40]) or (first == last and BossDirector.is_boss_tower(first - 1))
			_check_layout(7241, first, last - first + 1, sample)
	_check(features_seen.size() == Canyon.FEATURE_NAMES.size(), "Unreachable feature")
	print("Biome route verification: ", layouts, " layouts, ", features_seen.size(), " features, ", errors, " errors.")
	quit(int(errors > 0))


func _check(ok: bool, reason: String) -> void:
	if not ok:
		if errors < 8:
			push_error(context + " " + reason)
		errors += 1


func _check_itinerary() -> void:
	var recipe: Array[Spec] = [Spec.new(Spec.Biome.DUNES, 3), Spec.new(Spec.Biome.CANYONS, 4),
			Spec.new(Spec.Biome.SALT_FLATS, 5), Spec.new(Spec.Biome.BADLANDS, 9),
			Spec.new(Spec.Biome.FRACTURED_WASTELAND, 11), Spec.new(Spec.Biome.CANYONS, 8)]
	var active := LevelRun._seed
	var path := Route.build(7241, recipe)
	_check(path.size() == recipe.size() and LevelRun._seed == active, "Planner changed the active run")
	var origin := 0.0
	for i in path.size():
		var part := path[i]
		_check(part.origin_m == origin and part.biome == recipe[i].biome, "Wrong biome order or gap")
		_check(part.previous == (-1 if i == 0 else recipe[i - 1].biome), "Wrong previous biome")
		_check(part.following == (-1 if i == path.size() - 1 else recipe[i + 1].biome), "Wrong next biome")
		_check(part.legs.size() == recipe[i].tower_count, "Lost a tower")
		origin += part.length_m
	_check(origin == LevelRunGenerator.total_journey_m() and path[-1].length_m == 49000.0, "Wrong journey length")
	_check(path[1].seed_value != path[-1].seed_value, "Repeated biome reused a seed")
	_check(path[-1].seed_value == Route.build(7241, [recipe[-1]], 33)[0].seed_value, "Cannot isolate a visit")
	_check(Route.build(13, recipe, 2).is_empty() and Route.build(13, [null]).is_empty()
			and Route.build(13, []).is_empty() and Route.build(13, [Spec.new(Spec.Biome.DUNES, 0)]).is_empty(),
			"Accepted an invalid itinerary")
	_check(Route.sections(path[0], 1200, 1300, 0, 0).is_empty(), "Accepted an impossible minimum")
	var after_boss := Route.build(7241, [Spec.new(Spec.Biome.DUNES, 8), Spec.new(Spec.Biome.CANYONS, 1)])
	var ninth := Canyon.new(after_boss[1])
	_check(ninth.sections[0].start_m == Canyon.BOSS_EXIT and ninth.sections[-1].at_boss,
			"Lost a boss clearance across a biome boundary")
	# A single reach connects Towers 7 and 8 on this easy roll. At Tower 7
	# the outgoing reach already knows about the arena 2.5 km ahead.
	var easy := Spec.new(Spec.Biome.CANYONS, 2)
	easy.difficulty_bias = -0.5
	var pair := Canyon.new(Route.build(10, [easy], 7)[0])
	_check(not pair.is_arena_tower(-pair.towers[0].x) and pair.is_arena_tower(-pair.towers[1].x),
			"Regular tower inherited the next tower's arena")
	recipe[0].difficulty_bias = 0.5
	var harder := Route.build(7241, recipe)
	_check(harder[0].legs[0].difficulty > path[0].legs[0].difficulty and harder[1].seed_value == path[1].seed_value,
			"Difficulty change affected another stretch")


func _batch(first: int, count: int) -> void:
	var signatures := {}
	for seed_value in SEEDS:
		var signature := _check_layout(seed_value, first, count, seed_value < 3)
		signatures[signature] = true
	_check(signatures.size() == SEEDS, "Repeated geometry across seeds")
	print("Towers ", first, "–", first + count - 1, "   distinct layouts ", signatures.size())


func _check_layout(seed_value: int, first: int, count: int, sample_floor: bool) -> int:
	context = "seed %d, first %d, count %d" % [seed_value, first, count]
	var spec := Spec.new(Spec.Biome.CANYONS, count)
	var stretch := Route.build(seed_value, [spec], first)[0]
	var plan := Canyon.new(stretch)
	var replay := Canyon.new(Route.build(seed_value, [spec], first)[0])
	layouts += 1
	_check(plan.features == replay.features and plan.region_edges == replay.region_edges, "Unstable feature order")
	_check(plan.towers.size() == count and not plan.spans.is_empty(), "Missing site or roof")
	var field := Terrain.CourseField.new(seed_value, plan) if sample_floor else null
	var signature := PackedFloat32Array()
	var cursor := Canyon.BOSS_EXIT if BossDirector.is_boss_tower(first - 1) else 0.0
	var regions := {}
	var previous := -1
	var fork_sides := []
	for i in plan.sections.size():
		var section := plan.sections[i]
		var reach := plan.reaches[i]
		features_seen[plan.features[i]] = true
		regions[reach.region] = true
		_check(section.start_m == cursor and section.end_m - cursor >= Canyon.MIN_REACH, "Gap or short section")
		_check(reach.region == plan._region(cursor) and plan.reach_at(cursor) == reach, "Region lookup disagrees")
		if i > 0:
			var incoming := plan.reaches[i - 1]
			_check(incoming.lines(cursor).is_equal_approx(reach.lines(cursor)) and
					is_equal_approx(incoming.half_width(cursor), reach.half_width(cursor)), "Discontinuous join")
			_check(plan.features[i] != plan.features[i - 1], "Repeated feature")
			_check(previous != Route.Pace.PRESSURE or section.pace != Route.Pace.PRESSURE, "No recovery")
		previous = section.pace
		if reach.has_fork:
			var split := reach.lines(reach.fork)
			_check(absf(split.x - split.y) > 110.0, "No real alternative at split")
			fork_sides.append(signf(split.x - split.y))
			_check(fork_sides.size() < 3 or fork_sides[-1] != fork_sides[-2] or fork_sides[-1] != fork_sides[-3],
					"Three consecutive forks on the same bank")
		for west: float in [reach.start, reach.sweep, reach.fork, reach.finish]:
			var pair := reach.lines(west)
			_check(pair == replay.reaches[i].lines(west), "Unstable driving lines")
			_check(plan.bank_distance(west, pair.x) <= -10.0 and plan.bank_distance(west, pair.y) <= -10.0,
					"Pinched route")
			signature.append_array(PackedFloat32Array([west, pair.x, pair.y, reach.half_width(west)]))
		cursor = section.end_m
		if section.at_boss:
			_check(reach.arena == section.leg.end_m and reach.span.kind == Canyon.Roof.VAULT, "Missing arena reveal")
			_check(cursor == reach.arena - Canyon.BOSS_APPROACH, "Missing approach")
			cursor = reach.arena + Canyon.BOSS_EXIT
			var center := Vector2(BossDirector.spawn_x_for_tower(-reach.arena), 0)
			for j in 32:
				var p := center + Vector2.from_angle(j * TAU / 32.0) * 240.0
				_check(plan.bank_distance(-p.x, p.y) < -10.0 and not plan.clear_for_rock(p, 5.0), "Blocked arena")
	_check(regions.size() == mini(4, plan.sections.size()), "Skipped a region")
	_check(count == 1 or not fork_sides.is_empty(), "No fork")
	var distance := 0.0
	for i in count:
		distance += LevelRunGenerator.DISTANCE_SCHEDULE_M[first - 1 + i]
		var site := plan.towers[i]
		_check(site == Vector2(-distance, 0) and stretch.legs[i].tower == first + i, "Moved a tower")
		_check(plan.is_arena_tower(distance) == BossDirector.is_boss_tower(first + i), "Wrong tower dressing")
		_check(plan.route_z(distance) == 0.0 and plan.route_z(distance, true) == 0.0, "Off-axis tower")
		for dx: float in [-75.0, -55.0, 0.0, 25.0]:
			var point := site + Vector2(dx, 0)
			_check(not plan.clear_for_rock(point, 1), "Unprotected pad")
			if field:
				_check(is_equal_approx(field.sample_height(point.x, 0), 8.0), "Uneven pad")
	if field:
		_check_exit_profile(field)
		for west in range(360, int(distance), 5):
			for inside in [true, false]:
				var z := plan.route_z(west, inside)
				_check(plan.bank_distance(west, z) <= -10.0 and field.sample_height(-west, z) < 25.0,
						"Obstructed line at %d" % west)
	return hash(signature)


func _check_exit_profile(field: Terrain.CourseField) -> void:
	var x := field.course.towers[-1].x
	var outer := x - Terrain.Headlands.EXIT_LIMIT
	for z in [-420, -130, 0, 130, 420]:
		_check(is_equal_approx(field.sample_height(outer, z), field._dunes.sample_height(outer, z))
				and field.badlands_weight(outer, z) == 0.0, "Exit did not return to sand")
	_check(field.sample_height(x - 160, 420) > 540.0 and field.sample_height(x - 160, -420) < 200.0,
			"Missing stepped exit and recessed bank")
	var block := Terrain.Headlands.EXIT_RIGHT_BLOCK
	var high := field.sample_height(x - block.x, block.y)
	_check(high > 270.0 and high - field.sample_height(x - block.x, block.y - 100.0) > 145.0,
			"Exit slide merged with the rim")
	for d in range(260, 920, 12):
		_check(not field.course.clear_for_rock(Vector2(x - d, 40), 5.0), "Blocked departure")
	# Old wall fragments must not protrude through the apron or landslide fans.
	for d in range(0, 840, 16):
		for z in range(-1120, 1121, 16):
			_check(field.sample_height(x - d, z) < 635.0, "Stray peak on exit slope")
