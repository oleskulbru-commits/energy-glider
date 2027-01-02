extends RefCounted

## The course is laid out once, before workers start. No chunk-order RNG.
const Ruins := preload("res://scripts/test/salt_flats_ruins.gd")
const Rocks := preload("res://scripts/test/salt_flats_rocks.gd")
const Route := preload("res://scripts/game/biome_route.gd")
const TEST_SEEDS := [7241, 2873, 5419, 8632, 9617]
const ARENA_M := 270.0
const REGIONS := ["Shoreline", "Mirror Flats", "Abandoned Waterworks", "Salt Gardens", "Dead Sea"]
var towers: Array[Vector2] = []
var works: Array[Ruins.Site] = []
var ramps: Array[Ruins.Ramp] = []
var rocks: Array = []
var edges: Vector4
var fade: float
var geography: Route.Regions
var mirror_span: Vector2
var works_span: Vector2
var garden_span: Vector2
var basin_scale := 1.0
var bend_scale := 1.0
var arena := Vector2.INF # The single reference encounter in the Dead Sea.
var arenas: Array[Vector2] = []
var phase: float


func _init(value: int, offsets: Array[float], visit: Route.Stretch = null) -> void:
	for x in offsets:
		towers.append(Vector2(x, 0.0))
	if visit:
		edges = Vector4(0.16, 0.36, 0.64, 0.82) * visit.length_m
		arenas = visit.boss_sites()
	else:
		edges = -Vector4(offsets[1], offsets[3], offsets[5], offsets[6])
		arena = Vector2(BossDirector.spawn_x_for_tower(offsets[7]), 0)
	if visit and visit.regions:
		geography = visit.regions
		edges = geography.edges_m(visit.length_m)
		mirror_span = geography.span(1, visit.length_m)
		works_span = geography.span(2, visit.length_m)
		garden_span = geography.span(3, visit.length_m)
		# Tight winding channels, the open basin, or a broad mirror lake.
		basin_scale = 0.83 + geography.variant * 0.17
		bend_scale = 1.32 - geography.variant * 0.32
	else:
		mirror_span = Vector2(edges.x, edges.y)
		works_span = Vector2(edges.y, edges.z)
		garden_span = Vector2(edges.z, edges.w)
	fade = minf(220.0, edges.x * 0.32)
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	phase = rng.randf() * TAU
	_waterworks(rng, visit)
	if geography and geography.landmark_leg >= 0:
		_salt_circle(geography.landmark_west(visit.legs))
	_islands(rng)


# A broken ring of uplifted salt fins, open on the side facing the route.
func _salt_circle(west: float) -> void:
	var center := Vector2(-west, geography.side * 231.0)
	for i in range(-5, 6):
		var angle := 0.48 * i
		var p := center + Vector2(sin(angle) * 101.0, geography.side * cos(angle) * 77.0)
		var size := 2.2 + 3.0 * (1.0 - absf(i) / 6.0)
		if clear_for_rock(p, size, Rocks.SPUR):
			rocks.append([p.x, p.y, Rocks.SPUR, size, angle * geography.side])


func region(west: float) -> String:
	for i in 4:
		if west < edges[i]:
			return REGIONS[geography.order[i] if geography else i]
	return REGIONS[4]


func _waterworks(rng: RandomNumberGenerator, visit: Route.Stretch) -> void:
	# A second line either side of the through route. Alternate the piers
	# and pumps, with room to reach cruise speed on each approach.
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	# Split the industrial shore into runs of about 2 km, keeping the
	# original two runs exactly aligned to Towers 4, 5 and 6 in the reference.
	var length := works_span.y - works_span.x
	var runs := maxi(1, roundi(length / 2000.0)) if length > 0.0 else 0
	var span := length / maxi(1, runs)
	for run in runs:
		for i in 3:
			var fraction: float = [0.20, 0.49, 0.84][i] + rng.randf_range(-0.027, 0.027)
			var x := -works_span.x - (run + fraction) * span
			if visit and not _clear_for_works(x):
				continue
			var pier := ramps.size() % 2 == 0
			# The exposed pipe runs 43 m to the pump's south. Put the pump
			# on the far side of it when the station faces the centre lane.
			var setback := 90.0 if not pier and side < 0 else 52.0
			var p := Vector2(x, side * (setback + rng.randf_range(0, 21)))
			var yaw := (PI * 0.5 if pier else 0.0) - side * rng.randf_range(0.06, 0.19)
			var site := Ruins.Site.new("BrokenPier" if pier else "PumpStation", p, yaw)
			works.append(site)
			ramps.append(site.walkway(Ruins.pier if pier else Ruins.pump))
			works.append(Ruins.Site.new("EastGauge", p + Vector2(64, 38 * side), yaw))
			works.append(Ruins.Site.new("WestGauge", p + Vector2(-105, 72 * side), yaw))
			side *= -1.0
	# A pair of old depth gauges marks the mouth of the flooded basin.
	var gauge_x := -edges.w - 560
	if not visit or (gauge_x > towers[-1].x and _clear_for_works(gauge_x)):
		for bank: float in [-1.0, 1.0]:
			works.append(Ruins.Site.new("WestGauge", Vector2(gauge_x, bank * 68.0), bank))


func _clear_for_works(x: float) -> bool:
	for tower in towers:
		if absf(x - tower.x) < 210.0:
			return false
	for site in arenas:
		if absf(x - site.x) < ARENA_M + 160.0:
			return false
	return ramps.is_empty() or absf(ramps[-1].site.x - x) > 320.0


func clear_for_rock(p: Vector2, size: float, kind := Rocks.ISLAND) -> bool:
	# Include the furthest chip in the skirt, not just the island centre.
	var skirt := (14.0 if kind < Rocks.ISLAND else 26.0) * size
	if absf(p.y) < 42.0 + skirt or p.distance_to(arena) < ARENA_M + skirt:
		return false
	for center in arenas:
		if p.distance_to(center) < ARENA_M + skirt:
			return false
	for tower in towers:
		if p.distance_to(tower) < 85.0 + skirt:
			return false
	for site in works:
		var clearance := 14.0 if site.label.ends_with("Gauge") else 154.0
		if p.distance_to(site.point) < clearance + skirt:
			return false
	return true


func _islands(rng: RandomNumberGenerator) -> void:
	# Irregular groups separated by long gaps. The islands close in along
	# the garden shelves, then retreat to the far shores of the Dead Sea.
	var west := 680.0
	while west < -towers[-1].x + 550.0:
		var garden := west > garden_span.x and west < garden_span.y + 260.0
		var sea := west >= edges.w + 260.0
		var mirror := west > mirror_span.x and west < mirror_span.y
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var lateral := rng.randf_range(62.0, 276.0)
		if sea:
			lateral = rng.randf_range(300.0, 416.0)
		elif garden:
			lateral = rng.randf_range(87.0, 228.0)
		var origin := Vector2(-west, lateral * side)
		var angle := rng.randf_range(-1.2, 1.2)
		var count := rng.randi_range(2, 4) if garden else rng.randi_range(1, 2)
		for i in count:
			var kind := rng.randi_range(Rocks.SPUR if garden or sea else Rocks.BUCKLE, Rocks.BROKEN_BANK)
			var scale := rng.randf_range(1.25, 2.18) if garden or sea else rng.randf_range(0.78, 1.38)
			var p := origin + Vector2(-44.0 * i, rng.randf_range(-18, 18)).rotated(-angle)
			if clear_for_rock(p, scale, kind):
				rocks.append([p.x, p.y, kind, scale, angle + rng.randf_range(-0.46, 0.46)])
		west += rng.randf_range(62, 143) * (1.65 if mirror else 1.0)
	# Interlocking spires on the inner rim make the last channel read at
	# board height. Leave a wide gap where it opens into the final lake.
	if garden_span == Vector2.ZERO:
		return
	for side: float in [-1.0, 1.0]:
		for i in 6:
			var x := -lerpf(garden_span.x, garden_span.y, (i + 0.62) / 6.0) + rng.randf_range(-74, 74)
			var z := side * rng.randf_range(88.0, 135.0)
			for j in 3:
				var p := Vector2(x + 18.0 * j, z + side * rng.randf_range(-7, 9))
				var size := rng.randf_range(3.2, 4.6) if j == 1 else rng.randf_range(1.6, 2.7)
				if clear_for_rock(p, size, Rocks.SPUR):
					rocks.append([p.x, p.y, Rocks.SPUR, size, rng.randf() * PI])
