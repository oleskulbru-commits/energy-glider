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
	_check_spire_clearance()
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


func _check_spire_clearance() -> void:
	# Shortest possible reach, both turns, including the narrowest F6 setting.
	var rng := RandomNumberGenerator.new()
	for value in 32:
		for gates in [false, true]:
			context = "Spires %d, gates %s" % [value, gates]
			rng.seed = value
			var side := -1.0 if value % 2 == 0 else 1.0
			var scale := 0.75 if value % 4 < 2 else 1.0
			var reach := Canyon.SpireRun.new(rng, 0.0, side, scale, Canyon.MIN_REACH, 48.0, 112.0, gates)
			var lengths := Vector2.ZERO
			var previous := Vector2.ZERO
			for x in range(0, int(Canyon.MIN_REACH) + 1, 2):
				var pair := reach.lines(x)
				for z: float in [pair.x, pair.y]:
					_check(reach.bank_distance(x, z, pair) <= -14.0, "Blocked line at %d" % x)
				lengths.x += Vector2(2.0, pair.x - previous.x).length()
				lengths.y += Vector2(2.0, pair.y - previous.y).length()
				previous = pair
			_check(lengths.y < lengths.x - 20.0, "Inside shortcut lost its distance advantage")
			for p in reach.pillars:
				_check(reach.bank_distance(p.x, p.y, reach.lines(p.x)) > 20, "Missing solid pillar")
			if not gates:
				# The alternating stacks must close the straight run through the centre.
				for z in range(-44, 45, 4):
					var blocked := false
					for p in reach.pillars:
						if reach.bank_distance(p.x, z, reach.lines(p.x)) > 5.0:
							blocked = true
							break
					_check(blocked, "Straight bypass through the weave")


func _check_basin(reach: Canyon.Reach, replay: Canyon.Reach, section: Route.Section) -> void:
	var pinch := 1.0
	var left := false
	var right := false
	for west in range(int(reach.start), int(reach.finish), 12):
		var widths := reach.wash_widths(west)
		var pair := reach.lines(west)
		var low := reach.outer_edge(west, -1.0)
		var high := reach.outer_edge(west, 1.0)
		pinch = minf(pinch, (high - low) / (2.0 * reach.half_width(west)))
		left = left or widths.y < widths.x - 20.0
		right = right or widths.x < widths.y - 20.0
		_check(widths == replay.wash_widths(west), "Unstable basin banks")
		_check(minf(widths.x, widths.y) >= 34.0, "Basin spur blocked the low line")
		_check(absf(reach.bank_distance(west, low, pair)) < 0.01 and
				absf(reach.bank_distance(west, high, pair)) < 0.01, "Rock edge disagrees with terrain")
		if west <= section.leg.start_m + Route.TOWER_DEPARTURE_M:
			_check(widths == Vector2.ONE * reach.half_width(west), "Spur inside tower departure")
	_check(left and right and pinch >= 0.60 and pinch <= 0.70, "Missing alternating basin pinches")
	_check(reach.wash_widths(reach.finish) == Vector2.ONE * reach.half_width(reach.finish), "Blocked basin exit")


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
		if plan.features[i] == Canyon.Feature.BASIN:
			_check_basin(reach, replay.reaches[i], section)
		if reach is Canyon.SpireRun:
			var other := replay.reaches[i] as Canyon.SpireRun
			_check(other != null and reach.pillars == other.pillars, "Unstable spire placements")
			if field:
				for p in reach.pillars:
					_check(field.sample_height(-p.x, p.y) > 60.0, "Missing stack in collision terrain")
		features_seen[plan.features[i]] = true
		regions[reach.region] = true
		_check(section.start_m == cursor and section.end_m - cursor >= Canyon.MIN_REACH, "Gap or short section")
		_check(reach.region == plan._region(cursor) and plan.reach_at(cursor) == reach, "Region lookup disagrees")
		if i > 0:
			var incoming := plan.reaches[i - 1]
			_check(incoming.lines(cursor).is_equal_approx(reach.lines(cursor)) and
					is_equal_approx(incoming.half_width(cursor), reach.half_width(cursor)), "Discontinuous join")
			_check(is_equal_approx(incoming.grade.lift(cursor), reach.grade.lift(cursor)), "Step between grades")
			_check(plan.features[i] != plan.features[i - 1], "Repeated feature")
			_check(previous != Route.Pace.PRESSURE or section.pace != Route.Pace.PRESSURE, "No recovery")
		previous = section.pace
		var g := reach.grade
		if g.ledge_side != 0.0:
			var length := g.lip - g.run_up
			_check(length >= 96.0 and length <= 120.0, "Rock jump approach outside design length")
			_check(g.jump_checkpoint() > reach.start and g.jump_checkpoint() < g.run_up, "Missing rolling start")
			_check(g.run_up == replay.reaches[i].grade.run_up, "Unstable ramp length")
			for at: float in [g.run_up, g.lip - 24.0, g.lip]:
				var width := reach.outer_edge(at, 1.0) - reach.outer_edge(at, -1.0)
				_check(width <= 2.0 * reach.half_width(at) + 0.01, "Jump pushed a cliff out")
				_check(not plan.clear_for_rock(Vector2(-at, plan.route_z(at) + g.ledge_offset(at)), 4.0),
						"Unprotected jump line")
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
	_check(regions.size() == mini(5, plan.sections.size()), "Skipped a region")
	_check(count == 1 or not fork_sides.is_empty(), "No fork")
	var distance := 0.0
	for i in count:
		distance += LevelRunGenerator.DISTANCE_SCHEDULE_M[first - 1 + i]
		var site := plan.towers[i]
		_check(site == Vector2(-distance, 0) and stretch.legs[i].tower == first + i, "Moved a tower")
		_check(plan.is_arena_tower(distance) == BossDirector.is_boss_tower(first + i), "Wrong tower dressing")
		_check(plan.route_z(distance) == 0.0 and plan.route_z(distance, true) == 0.0, "Off-axis tower")
		var elevation := plan.reach_at(distance).grade.lift(distance)
		if elevation > 0.0:
			_check(not BossDirector.is_boss_tower(first + i) and i + 1 < count, "Lifted arena or exit")
			var exit := distance + Route.TOWER_DEPARTURE_M
			_check(is_equal_approx(plan.reach_at(exit).grade.lift(exit), elevation), "Early drop after tower")
		for dx: float in [-75.0, -55.0, 0.0, 25.0]:
			var point := site + Vector2(dx, 0)
			_check(not plan.clear_for_rock(point, 1), "Unprotected pad")
			if field:
				_check(is_equal_approx(field.sample_height(point.x, 0), 8.0 + elevation), "Uneven pad")
	if field:
		_check_exit_profile(field)
		if first == 1 and count == 8 and seed_value == 7241:
			_check_elevation(field)
		for west in range(360, int(distance), 5):
			var grade := plan.reach_at(west).grade
			for inside in [true, false]:
				var z := plan.route_z(west, inside)
				var y := field.sample_height(-west, z) - grade.lift(west)
				_check(plan.bank_distance(west, z) <= -10.0 and y > -10.0 and y < 25.0,
						"Obstructed line at %d" % west)
			if grade.ledge_side != 0.0 and west >= grade.run_up and west <= grade.lip + 140.0:
				var high_z := plan.route_z(west) + grade.ledge_offset(west)
				var high_y := field.sample_height(-west, high_z) - grade.lift(west)
				if west <= grade.lip - 5.0:
					# Probe the actual cut. Its centre can lie just inside the original bank.
					for side: float in [-5.0, 5.0]:
						var shoulder := field.sample_height(-west, high_z + side) - grade.lift(west)
						_check(absf(shoulder - high_y) < 1.5, "Rock wall intrudes on the tread")
				if west >= grade.lip - 24.0 and west <= grade.lip - 5.0:
					_check(high_y >= 18.9 and high_y < 22.0, "Lost raised shelf")
				if west >= grade.lip + 30.0:
					_check(high_y < 18.0, "Obstructed landing")
			if grade.bridge:
				var bridge := grade.bridge
				var top := bridge.upper_z(west)
				if absf(west - bridge.west) <= bridge.HALF_SPAN:
					_check(bridge.on_deck(west, top) and field.sample_height(-west, bridge.wash_z(west)) <= 8.1,
							"Obstructed bridge or wash")
				if absf(absf(west - bridge.west) - bridge.HALF_SPAN) <= 3.0:
					_check(absf(field.sample_height(-west, top) - bridge.DECK) < 0.5, "Bridge misses its banks")
	return hash(signature)


func _check_elevation(field: Terrain.CourseField) -> void:
	# Check actual terrain on the F6 route to catch missing or misplaced
	# features even if the plan still reports the right parameters.
	var plan := field.course
	# The Abyss used to stay over 240 m wide for 373 m ahead of Tower 7.
	# Check the two spurs, the space to fight and the original launch bank.
	var basin := plan.reach_at(10600.0)
	for west: float in [10600.0, 11240.0]:
		var width := basin.outer_edge(west, 1.0) - basin.outer_edge(west, -1.0)
		_check(width > 160.0 and width < 185.0, "Lost the approach spur at %d" % west)
		var center := plan.route_z(west)
		_check(field.sample_height(-west, center - 108.0) > field.sample_height(-west, center) + 25.0,
				"Missing solid sandstone at %d" % west)
	_check(basin.outer_edge(10800.0, 1.0) - basin.outer_edge(10800.0, -1.0) > 225.0, "Lost combat opening")
	_check(basin.wash_widths(10980.0).is_equal_approx(Vector2(basin.half_width(10980.0), 34.0)),
			"Moved the launch bank")
	for at: float in [4250.0, 5500.0]:
		var reach := plan.reach_at(at)
		var width := reach.outer_edge(at, 1.0) - reach.outer_edge(at, -1.0)
		_check(width > 63.0 and width < 68.0, "Lost tight banks at %d" % at)
	var trench := field.sample_height(-1500.0, plan.route_z(1500.0, true))
	_check(trench < 0.0, "Covered shortcut lost its channel")
	var crest := field.sample_height(-2980.0, plan.route_z(2980.0))
	_check(crest - field.sample_height(-3500.0, 0.0) > 40.0, "Missing long descent")
	var pad := field.sample_height(-7000.0, 0.0)
	_check(pad > 48.0 and pad - field.sample_height(-7700.0, plan.route_z(7700.0)) > 36.0,
			"Overlook no longer leads downhill")
	for west: float in [8500.0, 9604.0]:
		var high := field.sample_height(-west, plan.route_z(west))
		var low := field.sample_height(-west, plan.route_z(west, true))
		_check(high - low >= 15.0, "Spire terrace merged into the shortcut")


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
