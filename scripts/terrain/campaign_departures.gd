extends RefCounted

## Reserve a straight first two seconds at maximum boost before streaming any
## terrain. Site selection stays on the same leg and never consumes layout RNG.
const Corridors := preload("res://scripts/terrain/departure_corridors.gd")
const Lane := Corridors.Lane
const Ground := preload("res://scripts/test/badlands_terrain.gd")
const Badlands := preload("res://scripts/test/badlands_combat_terrain.gd")
const Canyons := preload("res://scripts/test/procedural_canyons_terrain.gd")
const Fractures := preload("res://scripts/test/fractured_combat_terrain.gd")
const LENGTH := Corridors.LENGTH
const SIDE_M := 12.0
const BANK_MARGIN := SIDE_M + 7.0
const SITE_STEP := 32.0
const GRADING_REACH := LENGTH + Corridors.HALF_WIDTH + Corridors.BLEND


static func numbered(pos: Vector2, ground: Ground, terrain: TerrainManager) -> Lane:
	if not ground:
		var approx := Vector3(pos.x, 0, pos.y)
		var spawner := terrain.get_node_or_null("../OutpostSpawner") as OutpostSpawner
		if spawner:
			return Lane.new(OutpostSpawner.ridge_xz(approx, terrain,
					spawner.ridge_sample_radius_m, spawner.ridge_sample_steps))
		return Lane.new(OutpostSpawner.ridge_xz(approx, terrain))
	if ground is Canyons:
		return wash_lane(ground, pos, 0.0)
	return Lane.new(pos)


static func bonus(pos: Vector2, ground: Ground, level: int) -> Lane:
	var side := signf(pos.y)
	if ground is Fractures:
		var west: float = ground.course.bonus_shelves[level]
		return Lane.new(Vector2(ground.position.x - west, 48.0 * side),
				Vector2(-LENGTH, -48.0 * side).normalized())
	if ground is Badlands or ground is Canyons:
		return wash_lane(ground, pos, side)
	return Lane.new(pos)


## Keep numbered towers fixed. For side objectives try the nearest straight
## stretch of the appropriate wash first. Test the full chord through bends,
## since open ground at its two ends doesn't guarantee clearance in between.
static func wash_lane(ground: Ground, pos: Vector2, side: float) -> Lane:
	var origin := ground.position.x
	var target := origin - pos.x
	var leg := ground.world_stretch.legs[0]
	for candidate in ground.world_stretch.legs:
		leg = candidate
		if target <= leg.end_m:
			break
	var best: Lane
	var best_margin := -INF
	var steps := 1 if side == 0.0 else ceili((leg.end_m - leg.start_m) / SITE_STEP) + 1
	# If a whole leg is tightly banked, retry closer to the channel centre.
	var attempts := steps * 2 if side != 0.0 and ground is Canyons else steps
	for attempt in attempts:
		var west := target
		if side != 0.0:
			var i := attempt % steps
			var shift := ceili(i * 0.5) * SITE_STEP * (-1 if i % 2 else 1)
			# A rebased first leg already starts beyond the previous tower.
			var clearance := 100.0 if leg.start_m == 0.0 else 350.0
			west = clampf(target + shift, leg.start_m + clearance, leg.end_m - 350.0)
		var z := 0.0
		var end_z := 0.0
		if ground is Canyons:
			if side != 0.0:
				var reach := (ground as Canyons).plan.reach_at(west)
				var grade := reach.grade
				# Protect the entire exit profile. A tower well before a lip
				# can still flatten it, or fill the wash below a rock bridge.
				# On a short leg keep an inset fallback beside the low line.
				var limit := west + (GRADING_REACH if attempt < steps else 0.0)
				if grade.bridge:
					# The blend reaches behind a site, too. Keep it off both
					# abutments even when the tower faces away from the deck.
					var span := grade.bridge
					var buffer := Corridors.HALF_WIDTH + Corridors.BLEND
					var approach := span.APPROACH if attempt < steps else 0.0
					var extent := span.HALF_SPAN + approach
					if limit > span.west - extent and west - buffer < span.west + extent:
						continue
				if grade.ledge_side != 0.0 and limit > grade.run_up and west < grade.lip + 160.0:
					continue
				var widths := reach.wash_widths(west)
				var width := widths.x if side < 0.0 else widths.y
				var inset := 0.25 if attempt >= steps else 1.0
				if grade.ledge_side == side and west > grade.run_up - 40.0 and west < grade.lip:
					inset = 0.25
				z = ground.plan.route_z(west) + side * inset * clampf(width - 30.0, 0.0, 58.0)
			end_z = ground.plan.route_z(west + LENGTH)
		elif ground is Badlands:
			var routes: Badlands.Field.Routes = ground.course.routes
			var alt := side * routes.offset(west, true) > side * routes.offset(west)
			z = routes.offset(west, alt) + side * 9.0
			end_z = routes.offset(west + LENGTH, alt)
		var site := Vector2(origin - west, z)
		# Prefer due west on the main route. Side exits lead back into the wash.
		var bend := Vector2(-LENGTH, end_z - z).normalized()
		var headings := [Vector2.LEFT, bend] if side == 0.0 else [bend, Vector2.LEFT]
		if side == 0.0 or attempt >= steps:
			# On a sharp bend the straight chord ends short of its target X.
			for degrees: float in [-5.0, 5.0, -10.0, 10.0]:
				headings.append(bend.rotated(deg_to_rad(degrees)))
		for heading: Vector2 in headings:
			var margin := INF
			for j in 16:
				var p := Vector2(-west, z) + heading * (LENGTH * j / 15.0)
				if ground is Canyons:
					margin = minf(margin, -ground.plan.bank_distance(-p.x, p.y))
				elif ground is Badlands:
					margin = minf(margin, 30.0 - ground.course.wash_distance(p))
				if margin <= best_margin:
					break
			if margin > best_margin:
				best_margin = margin
				best = Lane.new(site, heading)
				if margin >= BANK_MARGIN:
					return best
	return best


## Check all five biomes against the same grade budget. Read the unstreamed
## height field, never collider rays or the live Fractures contact cache.
## Only reshape rough ground, matching the original tower elevation.
static func check_grade(lane: Lane, sampler: DuneHeight, origin: float) -> void:
	var start := lane.site - Vector2(origin, 0.0)
	var sideways := lane.direction.orthogonal()
	# A short Badlands spur can rise and fall between adjacent 5 m probes.
	var step := 1.0 if sampler is Badlands.Field else 5.0
	var base := sampler.sample_height(start.x, start.y)
	for offset: float in [0.0, -SIDE_M, SIDE_M]:
		var previous := base
		for i in range(0, roundi(LENGTH / step) + 1):
			var p := start + lane.direction * (i * step) + sideways * offset
			var height := sampler.sample_height(p.x, p.y)
			if absf(height - previous) > 0.20 * (step if i else SIDE_M):
				_smooth(lane, sampler, start, base)
				return
			previous = height


static func _smooth(lane: Lane, sampler: DuneHeight, start: Vector2, height: float) -> void:
	# Three smooth sections, with a peak longitudinal grade of 12%.
	# The field already sees this lane for shore protection. Finish reading
	# the natural heights before exposing any part of the replacement curve.
	var rise := LENGTH / 3.0 * 0.08
	var profile := PackedFloat32Array([height])
	for i in range(1, 4):
		var p := start + lane.direction * (LENGTH * i / 3.0)
		height = clampf(sampler.sample_height(p.x, p.y), height - rise, height + rise)
		profile.append(height)
	lane.profile = profile
