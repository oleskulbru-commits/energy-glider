extends "res://scripts/test/salt_flats_height.gd"

## A continuous lake bed. All fields are evaluated in metres, including on
## the shared vertices of adjacent chunks. Keep the showcase's water table.
const Plan := preload("res://scripts/test/salt_flats_combat_plan.gd")
var plan: Plan


func _init(seed_value: int, layout: Plan) -> void:
	super(seed_value)
	plan = layout


func _grid_weight(_z: float) -> float:
	return 1.0


func _basin(x: float, z: float) -> float:
	var west := -x
	var limits := plan.edges
	var wave := _warp_noise.get_noise_2d(x * 2.4, z * 1.7)
	var shore := smoothstep(370.0, 1500.0, west + 136.0 * wave)
	var sea := smoothstep(limits.w, limits.w + 920.0, west)
	var width := 312.0 + 58.0 * sin(west * 0.0036 + plan.phase) + 104.0 * wave + 160.0 * sea
	var edge := absf(z + 51.0 * wave) / (width * plan.basin_scale)
	return maxf(edge, maxf(1.19 - 1.19 * shore, (west + plan.towers[-1].x) / 680.0))


func badlands_weight(x: float, z: float) -> float:
	return 1.0 - smoothstep(0.83, 1.1, _basin(x, z))


func _channels(x: float, z: float) -> float:
	# Meandering brine channels separate the high shelves, with a low,
	# unobstructed crossing between them even at the narrowest point.
	var bend := 53.0 * sin(x * 0.007 + plan.phase) + 44.0 * _shelf.get_noise_2d(x, z)
	return 1.0 - smoothstep(13.0, 67.0, absf(absf(z + bend * plan.bend_scale) - 80.0))


func _lake_height(x: float, z: float, edge: float) -> float:
	var west := -x
	var limits := plan.edges
	var relief := _shelf.get_noise_2d(x, z)
	var cut := _erosion.get_noise_2d(x, z)
	var channel := _channels(x, z)
	var mirror := 0.0
	var garden := 0.0
	if plan.mirror_span.y > 0.0:
		mirror = smoothstep(plan.mirror_span.x - 180.0, plan.mirror_span.x + 390.0, west)
		mirror *= smoothstep(plan.mirror_span.y + 280.0, plan.mirror_span.y - 180.0, west)
	if plan.garden_span.y > 0.0:
		garden = smoothstep(plan.garden_span.x - 120.0, plan.garden_span.x + 440.0, west)
		garden *= smoothstep(plan.garden_span.y + 430.0, plan.garden_span.y - 100.0, west)
	var sea := smoothstep(limits.w + 190.0, limits.w + 1180.0, west) * smoothstep(0.96, 0.70, edge)
	var bed := FLOOR_M + 0.48 * relief + 0.048 * cut - 0.22 * channel - 0.09 * mirror
	bed += 0.64 * smoothstep(0.55, 0.90, edge) + 1.4 * smoothstep(0.84, 1.15, edge)
	var shelf := smoothstep(36.0, 120.0, absf(z)) * (1.0 - channel)
	bed += garden * shelf * (3.4 + 7.2 * smoothstep(-0.24, 0.42, relief + 0.19 * cut))
	# A nearly level final sheet of water with a few receding salt rims.
	return lerpf(bed, FLOOR_M - 0.40 + 0.024 * relief + 0.012 * cut, sea)


func _terrain_height(x: float, z: float) -> float:
	var west := -x
	var end := -plan.towers[-1].x
	var blend := smoothstep(0.0, 560.0, west) * (1.0 - smoothstep(end + 570.0, end + 1020.0, west))
	blend *= 1.0 - smoothstep(530.0, 770.0, absf(z))
	if blend <= 0.0:
		return _dunes.sample_height(x, _wash_z(z))
	# Only evaluate both height fields in the transition. The dry banks
	# follow the same crests as the outer desert, raised to the lake floor.
	var edge := _basin(x, z)
	var shore := _shore_dunes(edge, z)
	var dune := _dunes.sample_height(x, _wash_z(z)) if shore > 0.0 or blend < 1.0 else 0.0
	var bed := FLOOR_M + dune
	if shore < 1.0:
		bed = lerpf(_lake_height(x, z, edge), bed, shore)
	var p := Vector2(x, z)
	# Procedural boss towers can fall in the raised Salt Gardens as well
	# as on the flat lake. Keep the battle floor clear of shelf ridges.
	for site in plan.arenas:
		if absf(x - site.x) < 390.0:
			bed = lerpf(FLOOR_M, bed, smoothstep(Plan.ARENA_M, 390.0, p.distance_to(site)))
	if absf(z) < 90.0:
		for tower in plan.towers:
			if absf(x - tower.x) < 90.0:
				bed = lerpf(FLOOR_M, bed, smoothstep(30.0, 78.0, p.distance_to(tower)))
				break
	if west > plan.works_span.x and west < plan.works_span.y:
		for ramp in plan.ramps:
			if absf(x - ramp.site.x) < 92.0:
				bed = lerpf(FLOOR_M, bed, smoothstep(48.0, 90.0, p.distance_to(ramp.site)))
				break
	if blend >= 1.0:
		return bed
	return lerpf(dune, bed, blend)


func deposits(x: float, z: float) -> Color:
	var edge := _basin(x, z)
	var lake := 1.0 - smoothstep(0.83, 1.1, edge)
	if lake <= 0.0:
		return Color.BLACK
	var cut := _erosion.get_noise_2d(x, z)
	var salt := 1.0 - smoothstep(0.54, 0.96, edge + 0.046 * cut)
	var strand := 1.0 - smoothstep(0.004, 0.034, absf(edge - 0.87))
	var silt := 0.14 + 0.31 * cut + 0.28 * _channels(x, z)
	silt += 0.28 * smoothstep(plan.edges.x + 100.0, 480.0, -x)
	silt *= 1.0 - 0.86 * smoothstep(plan.edges.w + 120.0, plan.edges.w + 900.0, -x)
	var mineral := _shelf.get_noise_2d(x * 1.14 + 319.0, z * 2.85 + 0.86 * x)
	return Color(lake, maxf(salt, 0.86 * strand), clampf(silt, 0.0, 1.0),
			clampf(0.50 + 0.86 * mineral, 0.0, 1.0))
