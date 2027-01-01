extends SceneTree

## godot --headless --script res://scripts/test/verify_world_generator.gd
const World := preload("res://scripts/game/world_generator.gd")
const Campaign := preload("res://resources/campaign_biomes.tres")
const Band := preload("res://scripts/terrain/campaign_band.gd")
const Drifts := preload("res://scripts/materials/dune_surface.gd").Drifts
const Canyon := preload("res://scripts/test/procedural_canyons_plan.gd")
const Spec := World.Spec
const TOTAL := World.Schedule.SEGMENT_COUNT
var errors := 0


func _initialize() -> void:
	var active := LevelRun.world_seed()
	_check_campaign()
	var variants := {}
	var openings := {}
	for value in 512:
		var plan := World.generate(value)
		var replay := World.generate(value)
		_check(plan.stretches[0].biome == Spec.Biome.DUNES, "Opening biome")
		openings[plan.stretches[0].legs.size()] = true
		var seen := {}
		var signature := []
		for stretch in plan.stretches:
			_check(stretch.biome != stretch.previous, "Adjacent repeats")
			_check(stretch.legs.size() >= World.MIN_TOWERS and stretch.legs.size() <= World.MAX_TOWERS, "Length bounds")
			var first := stretch.legs[0].tower
			var other := replay.for_tower(first)
			_check(other.seed_value == stretch.seed_value and other.biome == stretch.biome
					and other.length_m == stretch.length_m, "Non-deterministic visit")
			seen[stretch.biome] = true
			signature.append([stretch.biome, stretch.legs.size()])
		variants[hash(signature)] = true
		_check(seen.size() == Spec.Biome.size(), "Missing biome")
		_check_world(plan)
	_check(variants.size() > 400, "Low world diversity")
	_check(openings.size() >= 3, "Fixed opening length")
	var custom: Array[Spec] = [Spec.new(Spec.Biome.CANYONS, 1),
			Spec.new(Spec.Biome.BADLANDS, 14), Spec.new(Spec.Biome.CANYONS, 25)]
	var authored := World.generate(0, custom)
	_check_world(authored)
	_check(authored.stretches.size() == 3 and authored.for_tower(16).biome == Spec.Biome.CANYONS
			and authored.for_tower(1).seed_value != authored.for_tower(16).seed_value, "Authored repeat")
	_check(World.generate(0, [null]) == null and World.generate(0, [Spec.new(Spec.Biome.DUNES, 39)]) == null
			and World.generate(0, [Spec.new(Spec.Biome.DUNES, 41)]) == null, "Accepted invalid itinerary")
	_check(LevelRun.world_seed() == active, "Planner changed active campaign")
	print("World generator: ", variants.size(), " distinct routes in 512 seeds, ", errors, " errors.")
	quit(int(errors > 0))


func _check_campaign() -> void:
	_check_dune_visit(7241, 0.0, 1000.0)
	var orders := {}
	var allocations := {}
	var variants := {}
	var baseline := {}
	var pairs := {}
	var worlds := {}
	var regional_orders := {}
	var styles := {}
	var omissions := {}
	var landmarks := {}
	for visit in Campaign.itinerary:
		baseline[visit.biome] = visit.tower_count
		regional_orders[visit.biome] = {}
		styles[visit.biome] = {}
		omissions[visit.biome] = 0
		landmarks[visit.biome] = 0
	for value in 512:
		var plan := Campaign.build(value)
		var replay := Campaign.build(value)
		_check_world(plan)
		var order := []
		var returns := []
		var previous := {}
		var full_route := []
		var counts := []
		counts.resize(Spec.Biome.size())
		var start := 0.0
		for visit in plan.stretches:
			var first := visit.legs[0].tower
			var other := replay.for_tower(first)
			_check(visit.biome == other.biome and visit.length_m == other.length_m
				and visit.seed_value == other.seed_value, "Seed did not reproduce the campaign")
			var kind := visit.biome
			var geo := visit.regions
			var count := 4 if kind == Spec.Biome.FRACTURED_WASTELAND else 5
			_check(visit.previous != kind, "Adjacent duplicate")
			_check(geo.order == other.regions.order and geo.cuts == other.regions.cuts
				and geo.variant == other.regions.variant and geo.side == other.regions.side
				and geo.landmark_leg == other.regions.landmark_leg, "Geography changed on replay")
			_check(geo.order[0] == 0 and geo.order.size() in [count, count - 1], "Invalid regional order")
			if kind in [Spec.Biome.BADLANDS, Spec.Biome.SALT_FLATS, Spec.Biome.CANYONS]:
				_check(geo.order[-1] == count - 1, "Lost geographic exit")
			var boundary := 0.0
			for id in geo.order:
				var span := geo.span(id, visit.length_m)
				_check(span.x == boundary and span.y > span.x, "Gap in regions")
				boundary = span.y
			_check(boundary == visit.length_m, "Short regional layout")
			styles[kind][geo.variant] = true
			regional_orders[kind][geo.order] = true
			omissions[kind] += int(geo.order.size() < count)
			landmarks[kind] += int(geo.landmark_leg >= 0)
			full_route.append([kind, visit.legs.size()])
			if first <= 16:
				order.append(kind)
				counts[kind] = visit.legs.size()
				previous[kind] = geo
				_check(absi(visit.legs.size() - baseline[kind]) <= 1, "Tower count outside budget")
			else:
				_check(previous.has(kind) and not returns.has(kind), "Unbalanced return visits")
				_check(visit.legs.size() >= 3 and visit.legs.size() <= 6, "Return length outside budget")
				_check(previous[kind].variant != geo.variant and previous[kind].order != geo.order,
					"Reused opening geography")
				_check(geo.landmark_leg < 0 or previous[kind].landmark_leg < 0, "Repeated landmark")
				returns.append(kind)
			var end := Band.boundary_after(visit)
			if kind == Spec.Biome.DUNES:
				_check_dune_visit(visit.seed_value, start, visit.origin_m + visit.length_m)
			var band := Band.new(visit, start, end)
			_check(band.layout.regions == geo, "Lost geography on rebase")
			for leg in band.layout.legs:
				var west := band.anchor_m + leg.end_m
				_check(west > start and west < end and west == plan.tower_distances[leg.tower - 1], "Misplaced tower")
				if leg.boss:
					_check(west - Canyon.BOSS_APPROACH > start and west + Canyon.BOSS_EXIT < end, "Join in boss arena")
			if kind == Spec.Biome.CANYONS:
				var sections := World.Route.sections(band.layout, Canyon.MIN_REACH, Canyon.TARGET_REACH,
					Canyon.BOSS_APPROACH, Canyon.BOSS_EXIT)
				_check(not sections.is_empty(), "Canyon could not fit its first turn")
				var canyon := Canyon.new(band.layout)
				var actual := []
				for reach in canyon.reaches:
					var id := int(reach.region) - 1
					if actual.is_empty() or actual[-1] != id:
						actual.append(id)
				var expected := geo.order.slice(0, mini(sections.size(), geo.order.size()))
				if expected.size() >= 2:
					expected[-1] = geo.order[-1]
				_check(actual == expected, "Canyon visit lost its shuffled interiors or fixed exit")
			start = end
			if visit.following < 0:
				continue
			var edge := Band.Crossing.new(visit, end)
			var repeated := Band.Crossing.new(other, end)
			_check(edge.parameters() == repeated.parameters(), "Crossing changed on replay")
			var pair := Vector2i(edge.source, edge.target)
			if not pairs.has(pair):
				pairs[pair] = {}
			pairs[pair][edge.height(-end, 0.0)] = true
			# The 97-wide canyon grid has vertices at thirds of each 8 m
			# span. The other two grids must agree along that entire edge.
			var left := edge.height(-end, -8.0)
			var right := edge.height(-end, 0.0)
			_check(is_equal_approx(edge.height(-end, -8.0 / 3.0), lerpf(left, right, 2.0 / 3.0)),
				"Incompatible edge heights at %s" % pair)
			_check(absf(edge.height(-end + 1.0, 0.0) - edge.height(-end - 1.0, 0.0)) < 0.16,
				"Steep crossing at %s" % pair)
		_check(order[0] == Spec.Biome.DUNES and order.size() == counts.size()
			and not counts.has(null), "Missing biome or home hangar")
		_check(returns.size() == counts.size() and returns != order and plan.for_tower(17).legs[0].tower == 17,
			"Incomplete second rotation")
		worlds[full_route] = true
		orders[order] = true
		allocations[counts] = true
		variants[[order, counts]] = true
	_check(pairs.size() == Spec.Biome.size() * (Spec.Biome.size() - 1), "Missing directed crossing")
	for pair in pairs:
		_check(pairs[pair].size() > 1, "Identical terrain across seeds at %s" % pair)
	_check(orders.size() == 24 and allocations.size() >= 30, "Too little campaign variety")
	for visit in Campaign.itinerary:
		_check(visit.tower_count == baseline[visit.biome], "Campaign generation modified the resource")
		var kind := visit.biome
		_check(regional_orders[kind].size() >= 4 and styles[kind].size() == 3, "Missing regional variation")
		_check(omissions[kind] > 100 and omissions[kind] < 400, "Region omission frequency")
		_check(landmarks[kind] > 60 and landmarks[kind] < 300, "Landmark frequency")
	_check(worlds.size() > 490, "Too few 40-tower layouts")
	print("Full campaigns in 512 seeds: ", worlds.size(), " tower layouts, omissions ", omissions,
		", landmarks ", landmarks)
	print("Campaign opening in 512 seeds: ", orders.size(), " orders, ", allocations.size(),
		" allocations, ", variants.size(), " distinct layouts.")


func _check_dune_visit(value: int, start: float, finish: float) -> void:
	var drifts := Drifts.new()
	var retry := Drifts.new()
	drifts.add_visit(value, start, finish)
	retry.add_visit(value, start, finish)
	_check(drifts.columns == retry.columns, "Dune surfaces changed on retry")
	var spans := {}
	for edges in drifts.columns.values():
		spans[edges] = true
	var pure := 0.0
	var covered := 0.0
	for edges: Vector4 in spans:
		_check(start < edges.x and edges.x < edges.y and edges.y < edges.z
				and edges.z < edges.w and edges.w < finish, "Broken sand transition")
		for col in range(floori(-edges.w / Band.SIZE), ceili(-edges.x / Band.SIZE)):
			_check(drifts.columns.get(col) == edges, "Drift changed across a chunk boundary")
		pure += edges.z - edges.y
		covered += edges.w - edges.x
	_check(pure > 0.25 * (finish - start) and covered < 0.95 * (finish - start),
			"Each Dunes visit needs both pure sand and weathered ground")


func _check_world(plan: World.Plan) -> void:
	var origin := 312.0
	var west := 0.0
	_check(plan.for_tower(0) == null and plan.for_tower(TOTAL + 1) == null, "Invalid tower")
	for i in TOTAL:
		var tower := i + 1
		var visit := plan.for_tower(tower)
		var leg := visit.legs[tower - visit.legs[0].tower]
		_check(leg.tower == tower and leg.boss == BossDirector.is_boss_tower(tower), "Boss or tower moved")
		_check(west == visit.origin_m + leg.start_m and plan.at_world_x(origin - west, origin) == visit, "Gap at departure")
		west += World.Schedule.DISTANCE_SCHEDULE_M[i]
		_check(plan.tower_distances[i] == west and west == visit.origin_m + leg.end_m, "Wrong distance")
		_check(plan.at_world_x(origin - west + 0.01, origin) == visit, "Early transition")
		if leg == visit.legs[-1] and tower < TOTAL:
			var pair := plan.covering(origin - west - 128, origin - west + 128, origin)
			_check(pair == [visit, plan.for_tower(tower + 1)], "Chunk straddling a transition")
	_check(plan.covering(origin + 50, origin - west - 50, origin) == plan.stretches, "Full route coverage")


func _check(ok: bool, message: String) -> void:
	if not ok:
		if errors < 8:
			push_error(message)
		errors += 1
