extends "res://scripts/test/badlands_height.gd"

## Carve a continuous wash through high country. Keep the inherited triangle
## sampling so the board rides the exact cliff mesh that takes the impact.
const Plan := preload("res://scripts/test/canyons_plan.gd")
const ENTRY_GRADE_START := 285.0
var _plans: Dictionary[int, Plan] = {}


func _init(seed_value: int = 0) -> void:
	super(seed_value)
	_dunes = DuneHeight.new(seed_value)


func plan_at(z: float) -> Plan:
	var section := floori(z / Plan.SPAN + 0.5)
	if not _plans.has(section):
		_plans[section] = Plan.new(world_seed, width_scale, section)
	return _plans[section]


func badlands_weight(x: float, z: float) -> float:
	# End both blends inside the resident cliff columns. Leave the two
	# outer towers in the original dunes at every seed.
	var bend := 32.0 * _warp_noise.get_noise_2d(x, z)
	return 1.0 - smoothstep(620.0, 900.0, absf(x - MIDDLE_X + bend))


func _grid_weight(_z: float) -> float:
	return 1.0


func _terrain_height(x: float, z: float) -> float:
	return _wash_height(x, z, badlands_weight(x, z))


func _wash_height(x: float, z: float, weight: float) -> float:
	var west := -x
	if weight <= 0.0 and (west <= ENTRY_GRADE_START or west > Plan.CENTER):
		return _dunes.sample_height(x, _wash_z(z))

	var bed := _shelf.get_noise_2d(x, z)
	var grain := _erosion.get_noise_2d(x, z)
	var plan := plan_at(z)
	var reach := plan.reach_at(west)
	var lateral := z - plan.offset
	var lines := reach.lines(west)
	var bank: float
	var stack_height := 0.0
	if reach is Plan.SpireRun:
		var profile: Vector2 = reach.profile(west, lateral, lines)
		bank = profile.x
		stack_height = profile.y
	else:
		bank = reach.bank_distance(west, lateral, lines)
	# Soften crests through the mouth. When entering off a sweep, look
	# down a gentle slope into the turn instead of across the near bank.
	var ripple := 3.2 * bed + 2.2 * sin(x * 0.024 + 1.1 * bed)
	var wash := 1.0 - smoothstep(0.0, 42.0, bank)
	var sight := wash * (1.0 - smoothstep(62.0, 130.0, absf(west - reach.nose + 35.0)))
	var floor_y := 8.0 + ripple * (1.0 - sight)
	if reach.sweep < reach.fork:
		floor_y += 8.0 * wash * (1.0 - smoothstep(0.0, 120.0, absf(west - reach.nose + 120.0)))
	floor_y += reach.bank_rise(west, lateral - lines.x)
	if bank < 10.0 and reach.region != Plan.Region.PREVIEW:
		# Cut shallow channels into the wash and pile sand at the toes.
		# Leave the fork sightlines and the flat pads intact.
		var channel := minf(absf(lateral - lines.x), absf(lateral - lines.y))
		var trough := 1.0 - smoothstep(0.0, 13.0, channel)
		var drift := smoothstep(-13.0, -1.0, bank) * (1.0 - smoothstep(0.0, 10.0, bank))
		floor_y += (drift * (1.1 + 0.65 * bed) - trough * (0.36 + 0.20 * grain)) * (1.0 - sight)
	# A flat pad for each tower, with a long roll back into the bends.
	var pad := plan.pad_distance(Vector2(x, z))
	floor_y = lerpf(8.0, floor_y, smoothstep(38.0, 88.0, pad))
	if reach.grade:
		floor_y = reach.grade.floor_height(west, lateral, lines, floor_y)
	var divider := (lateral - lines.x) * (lateral - lines.y) < 0.0
	var rock: float
	if stack_height > 0.0:
		rock = _spire_height(x, z, bank, bed, grain, stack_height)
	else:
		rock = _relief(x, z, bank, bed, grain, divider, plan)
		if rock > 0.0 and bank < 40.0 and reach.grade and (reach.grade.bridge or reach.grade.ledge_side != 0.0):
			# Recess only the foot of the wall, keeping the rock directly
			# behind the tread and the original silhouette above it.
			rock *= smoothstep(0.0, 11.0, reach.grade.cut_distance(west, lateral - lines.x))
	# Keep the cliff walls tall on either side. Only the divider starts
	# low, so the sand on both sides of its leading edge stays visible.
	if divider and not reach is Plan.SpireRun:
		rock *= smoothstep(0.0, 90.0, west - reach.nose)
	if weight >= 1.0 and west >= 330.0:
		return floor_y + rock
	# A fork can start on the incoming dunes. Grade the sand ahead of
	# the walls here so a dune crest cannot hide the split (seed 2873).
	var dune := _dunes.sample_height(x, _wash_z(z))
	return _entry_floor(west, dune, floor_y, weight, wash, sight) + rock * weight


func _entry_floor(west: float, dune: float, floor_y: float, weight: float, _wash: float, sight: float) -> float:
	var grade := sight * smoothstep(ENTRY_GRADE_START, 400.0, west)
	return lerpf(dune, floor_y, maxf(weight, grade))


## Measure inward from each stack's toe. The same eroded shelves form the
## playable collision surface and the silhouette on the distant 16 m grid.
func _spire_height(x: float, z: float, bank: float, bed: float, grain: float, height: float) -> float:
	var rib := _shelf.get_noise_2d(x * 4.5, z * 4.5)
	var foot := bank + clampf(7.0 * rib + 4.0 * grain, -6.0, 5.0)
	var rise := 6.0 * smoothstep(-8.0, 4.0, bank)
	rise += 17.0 * smoothstep(0.0, 4.0, foot)
	rise += (0.42 * height + 14.0 * bed) * smoothstep(4.0, 7.0, foot + 3.0 * bed)
	rise += (0.30 * height + 13.0 * grain) * smoothstep(7.0, 11.0, bank - 6.0 * rib)
	rise += (0.28 * height - 16.0 + 12.0 * rib) * smoothstep(12.0, 15.0, bank + 7.0 * bed)
	return rise


func _relief(x: float, z: float, bank: float, bed: float, grain: float, divider: bool, plan: Plan) -> float:
	# Slope up gently at the edges of the sand. All weathering eats back
	# into the walls so it can never close the narrow route.
	if bank < -8.0:
		return 0.0
	var spur := _shelf.get_noise_2d(x * 2.8, z * 2.8)
	var cut := bank - maxf(0.0, 25.0 * spur + 9.0 * grain)
	var rise := 4.5 * smoothstep(-8.0, 13.0, cut)
	rise += 17.0 * smoothstep(11.0, 18.0, cut)
	var narrows := 0.0
	var fracture := 0.0
	var spires := 0.0
	var abyss := 0.0
	var edges := plan.region_edges
	if edges.x > 0.0:
		var a := smoothstep(edges.x - 95.0, edges.x + 135.0, -x)
		var b := smoothstep(edges.y - 95.0, edges.y + 135.0, -x)
		var c := smoothstep(edges.z - 95.0, edges.z + 135.0, -x)
		abyss = smoothstep(edges.w - 95.0, edges.w + 135.0, -x)
		var interior := Vector3(a - b, b - c, c - abyss)
		narrows = interior[plan.interior_slots.x]
		fracture = interior[plan.interior_slots.y]
		spires = interior[plan.interior_slots.z]
	# Successive resistant beds recede independently. Projecting ribs
	# cast shadows across the channel and break up the long rim silhouette.
	var wall := bank + clampf(23.0 * spur - 15.0 * grain, -20.0, 10.0)
	wall += fracture * 13.0 * sin(x * 0.053 + 1.9 * bed + z * 0.027) * smoothstep(8.0, 32.0, bank)
	rise += 36.0 * smoothstep(24.0, 31.0, wall)
	rise += 25.0 * smoothstep(42.0, 49.0, wall + 23.0 * bed)
	var rim := 17.0 + 22.0 * smoothstep(-0.18, 0.15, bed + 0.32 * spur)
	rim += 22.0 * smoothstep(0.16, 0.35, spur + 0.62 * bed + 0.15 * grain)
	rise += rim * smoothstep(48.0, 66.0, cut + 36.0 * bed + 8.0 * grain)
	# Leave the fork's split crown at its original height. Only the outer
	# walls continue past the ledges, well outside the rideable banks.
	if divider or bank <= 42.0:
		return rise
	# Each step has its own setback, so a bend reveals successive walls.
	# Set the upper terraces back behind the freestanding pillars. The wider
	# opening lets the real sun reach the floor as it crosses the wash.
	var pinch := 0.75 * narrows + abyss - 0.7 * spires
	var bluff := bank + clampf(16.0 * spur + 8.0 * bed, -12.0, 8.0)
	rise += (112.0 + 32.0 * bed + 64.0 * pinch) * smoothstep(50.0, 66.0 - 7.0 * pinch, bluff)
	var shoulder := bank + 21.0 * bed - 7.0 * grain + 12.0 * pinch
	rise += (133.0 + 34.0 * spur) * smoothstep(78.0, 97.0, shoulder)
	# Broad changes in summit height read from the opposite bend.
	var crest := _shelf.get_noise_2d(x * 0.45, z * 0.45)
	var crown := 104.0 + 114.0 * smoothstep(-0.36, 0.38, crest + 0.28 * bed)
	crown += 56.0 * narrows + 160.0 * abyss + 65.0 * fracture * spur
	crown *= plan.rim_scale * (1.0 - 0.42 * spires)
	if absf(x + plan.landmark_west) < 180.0 and (z - plan.offset) * plan.landmark_side > 0.0:
		# Two high teeth on a single rim, set back beyond both lines.
		var tip := Vector2(absf(x + plan.landmark_west) - 68.0, bank - 178.0 + 13.0 * bed)
		crown += (161.0 + 33.0 * spur) * (1.0 - smoothstep(17.0, 88.0, tip.length()))
	return rise + crown * smoothstep(112.0, 144.0, bank - 32.0 * bed + 11.0 * spur + 30.0 * pinch)
