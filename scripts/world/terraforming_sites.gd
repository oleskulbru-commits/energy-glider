extends RefCounted

## Each entry belongs to exactly one streamed tile, in its builder's local grid.
## Only the campaign plans sites. Worker order and return trips never roll them.
const Route := preload("res://scripts/game/biome_route.gd")
const Lanes := preload("res://scripts/terrain/departure_corridors.gd")
const Badlands := preload("res://scripts/test/badlands_combat_height.gd")
const Heights := preload("res://scripts/test/badlands_height.gd")
const CanyonPlan := preload("res://scripts/test/canyons_plan.gd")
const SaltPlan := preload("res://scripts/test/salt_flats_combat_plan.gd")
const Reservoir := preload("res://scripts/test/terraforming/canyon_waterworks.gd")
const Fields := preload("res://scripts/test/terraforming/evaporation_fields.gd")
const Site := preload("res://scripts/test/terraforming/site.gd")
const Dome := preload("res://scripts/test/terraforming/biodome.gd")
const Utilities := preload("res://scripts/test/terraforming/utilities.gd")
const Gap := preload("res://scripts/world/utility_gap.gd")
const SIZE := ChunkBuilder.CHUNK_SIZE
const WATERWORKS_SPACING := 2100.0
const WATERWORKS_RADIUS := 205.0

class Order:
	var target: Vector2
	var style: int
	var seed_value: int
	var tower: int

	func _init(p: Vector2, variant: int, leg: Route.Leg) -> void:
		target = p
		style = variant
		seed_value = hash([leg.seed_value, "terraforming"])
		tower = leg.tower


## Carry the shuffle across visits. Exhaust all three before reshuffling,
## and keep the last item out of the first slot in the next set.
class Sequence:
	var _bags := {}
	var _last := {}

	func peek(biome: int, value: int) -> int:
		var bag: Array = _bags.get(biome, [])
		if bag.is_empty():
			var first := value % 3
			if first == _last.get(biome, -1):
				first = (first + 1 + (value / 3) % 2) % 3
			var second := (first + 1 + (value / 6) % 2) % 3
			bag = [first, second, 3 - first - second]
			_bags[biome] = bag
		return bag.front()

	func take(biome: int, value: int) -> int:
		var style := peek(biome, value)
		_bags[biome].pop_front()
		_last[biome] = style
		return style


var tiles: Dictionary[Vector2i, Order] = {}
var spillway_aprons: Array[Rect2] = []


## Protect the two exposed mouths on each bank and the runout between the
## wing walls. The site faces +X in the canyon grid. Its outer bays key into
## the cliffs. Store the clearances before workers start, across tile seams.
func reserve_spillway(p: Vector2) -> void:
	var inner := Reservoir.FIRST_MOUTH - Reservoir.BAY_WIDTH * 0.5
	var outer := inner + 2.0 * Reservoir.BAY_WIDTH
	for start: float in [-outer, inner]:
		spillway_aprons.append(Rect2(p + Vector2(8.0, start), Vector2(42.0, outer - inner)))


func _reserve(p: Vector2, visit: Route.Stretch, leg: Route.Leg, sequence: Sequence) -> void:
	var key := Vector2i((p / SIZE).floor())
	var variant := sequence.take(visit.biome, hash([leg.seed_value, "relic style"]))
	tiles[key] = Order.new(p, variant, leg)


## One dome per pair of Badlands legs. The stretch is already in the
## region's local coordinates, with its eastern boundary at zero.
func plan_biodomes(visit: Route.Stretch, lanes: Lanes, sequence: Sequence, field: Badlands) -> void:
	for pair in range(0, visit.legs.size(), 2):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([visit.legs[pair].seed_value, "reclamation"])
		var count := mini(2, visit.legs.size() - pair)
		var first := rng.randi_range(0, count - 1)
		for i in count:
			var leg := visit.legs[pair + (first + i) % count]
			var low := maxf(leg.start_m + 390.0, 660.0)
			var high := leg.end_m - (610.0 if leg.boss else 230.0)
			if high <= low:
				continue
			var found := false
			for attempt in 144:
				var west := rng.randf_range(low, high)
				var side := -1.0 if rng.randi() % 2 else 1.0
				# Preserve the extra draw in the original Badlands seed sequence.
				rng.randf()
				var z := field.course.routes.offset(west) + side * rng.randf_range(74.0, 142.0)
				var p := Vector2(-west, z)
				if absf(p.y) < 61.0 or not field.course.clear_of_landmarks(p, 38.0):
					continue
				var local := p.posmod(SIZE)
				if local.x < 50.0 or local.x > SIZE - 50.0 or local.y < 50.0 or local.y > SIZE - 50.0:
					continue
				# Check the rim before reserving a tile. The mesh worker
				# then seats the dome on the finished surface.
				var min_y := field.graded_height(p.x, p.y)
				var max_y := min_y
				for n in 8:
					var test := p + Vector2.from_angle(TAU * n / 8.0) * Dome.R
					var y := field.graded_height(test.x, test.y)
					min_y = minf(min_y, y)
					max_y = maxf(max_y, y)
				if max_y > 20.0 or max_y - min_y > 3.0:
					continue
				if not _clear(p - Vector2(visit.origin_m, 0), lanes, 65.0):
					continue
				_reserve(p, visit, leg, sequence)
				found = true
				break
			if found:
				break


static func _clear(p: Vector2, lanes: Lanes, radius: float) -> bool:
	# The lane index only covers the grade blend. Include neighbouring exits
	# when checking the full footprint of a landmark.
	for site: Vector2 in lanes.directions:
		if absf(p.x - site.x) > radius + Lanes.LENGTH + Lanes.HALF_WIDTH:
			continue
		var end: Vector2 = site + lanes.directions[site] * Lanes.LENGTH
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, site, end)) < radius + Lanes.HALF_WIDTH:
			return false
	return true


func plan_faults(visit: Route.Stretch, course, lanes: Lanes, sequence: Sequence) -> void:
	# Aim at a fork on a real crossing, never the dry land between crossings.
	for leg in visit.legs:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([leg.seed_value, "conduit"])
		var crossing = course.crossing(lerpf(leg.start_m, leg.end_m, rng.randf_range(0.36, 0.64)))
		var west: float = crossing.center + rng.randf_range(-0.38, 0.38) * crossing.radius
		var target := Vector2(-west, course.route_z(west, rng.randi() % 2 == 0))
		if _clear(target - Vector2(visit.origin_m, 0), lanes, 45.0):
			_reserve(target, visit, leg, sequence)


## Most washes stay natural. Search each group of up to three legs for a
## single site. Skip the group if the terrain or the riding lines do not fit.
func plan_waterworks(visit: Route.Stretch, plan, lanes: Lanes, sequence: Sequence, field: Heights) -> void:
	var previous := -INF
	var salt := plan is SaltPlan
	var groups := ceili(visit.legs.size() / 3.0)
	for group in groups:
		var first := group * visit.legs.size() / groups
		var stop := (group + 1) * visit.legs.size() / groups
		var seed_value := visit.legs[first].seed_value
		var style := sequence.peek(visit.biome, hash([seed_value, "relic style"]))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([seed_value, "reservoir"])
		var best := INF
		var target: Vector2
		var owner: Route.Leg
		for i in range(first, stop):
			var leg := visit.legs[i]
			var low := maxf(maxf(leg.start_m + 420.0, 950.0), previous + WATERWORKS_SPACING)
			var high := minf(leg.end_m - (620.0 if leg.boss else 330.0), visit.length_m - 520.0)
			var west := low + rng.randf_range(0.0, 58.0)
			while west < high:
				var p := Vector2(-west, 0.0 if salt else plan.route_z(west))
				west += 58.0
				var score := rng.randf()
				# Prefer the industrial shore over other level stretches.
				if salt and (-p.x < plan.works_span.x or -p.x > plan.works_span.y):
					score += 1.0
				if score >= best or not _clear(p - Vector2(visit.origin_m, 0), lanes, WATERWORKS_RADIUS):
					continue
				if salt:
					if not _level_pan(plan, field, p):
						continue
				elif not _reservoir_banks(plan, field, p, style):
					continue
				best = score
				target = p
				owner = leg
		if owner:
			_reserve(target, visit, owner, sequence)
			if not salt and style == Reservoir.SPILLWAY:
				reserve_spillway(target)
			previous = -target.x


static func _reservoir_banks(plan: CanyonPlan, field: Heights, p: Vector2, style: int) -> bool:
	var west := -p.x
	var reach := plan.reach_at(west)
	if reach.region == CanyonPlan.Region.SPIRES:
		return false
	for span in plan.spans:
		if absf(west - span.west) < 155.0 + span.length:
			return false
	# Both routes must fit in the breach, including the approach.
	for offset in [-80.0, 0.0, 80.0]:
		var at: float = west + offset
		var segment := plan.reach_at(at)
		var grade := segment.grade
		if grade and grade.ledge_side != 0.0 and at >= grade.run_up - 110.0 and at <= grade.lip + 130.0:
			return false
		var lines := segment.lines(at) - Vector2.ONE * p.y
		if maxf(absf(lines.x), absf(lines.y)) > 9.0:
			return false
	var y := field.graded_height(p.x, p.y)
	if style == 1:
		# The intake sits in the old pool, with its two pipes buried in the
		# negative-Z bank. Reject narrow slots and unbounded open desert.
		return absf(field.graded_height(p.x - 8, p.y - 68) - y) < 3.0 \
				and field.graded_height(p.x - 8, p.y - 140) > y + 9.0
	# Seat the feet on a level throat with a real wall at each end.
	for side: float in [-1.0, 1.0]:
		if absf(field.graded_height(p.x, p.y + side * 46) - y) > 3.0:
			return false
		if field.graded_height(p.x, p.y + side * 166) < y + 52.0:
			return false
	return true


static func _level_pan(plan: SaltPlan, field: Heights, p: Vector2) -> bool:
	if -p.x >= plan.edges.w or (-p.x > plan.garden_span.x and -p.x < plan.garden_span.y):
		return false
	for works in plan.works:
		if absf(works.point.x - p.x) < (140.0 if works.label.ends_with("Gauge") else 215.0):
			return false
	for rock in plan.rocks:
		var margin: float = 26.0 * rock[3]
		if absf(rock[0] - p.x) < 115.0 + margin and absf(rock[1]) < 145.0 + margin:
			return false
	var y := field.graded_height(p.x, p.y)
	for dx in [-105.0, 0.0, 105.0]:
		for z in [-141.0, -72.0, 72.0, 141.0]:
			if absf(field.graded_height(p.x + dx, z) - y) > 0.75:
				return false
	return true


func waterworks(payload: Dictionary, field: Heights, salt: bool) -> void:
	var key: Vector2i = payload.chunk_key
	var order := tiles[key]
	var site := Site.new(order.style, order.seed_value)
	var bed := site.bed
	bed.fixed_width = ChunkBuilder.RENDER_VERTS_NEAR if salt else 0
	bed.tiles[key] = Site.Drifts.Tile.new(key, payload.mesh_arrays, bed.fixed_width)
	bed.source = field.graded_height
	var x := order.target.x
	var z := order.target.y
	bed.frame = Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(x, bed.height(x, z), z))
	var builder = Fields.new() if salt else Reservoir.new()
	builder.build(site)
	payload.collision_faces.append_array(bed.frame * builder.solids)
	bed.tiles.clear()
	bed.source = Callable()
	payload.remnant = site


func biodome(payload: Dictionary, field: Badlands, lanes: Lanes) -> void:
	var key: Vector2i = payload.chunk_key
	var order := tiles[key]
	var site := Site.new(order.style, order.seed_value)
	var bed := site.bed
	bed.tiles[key] = Site.Drifts.Tile.new(key, payload.mesh_arrays)
	var corner := Vector2(key) * SIZE
	var best := INF
	var center := Vector3.ZERO
	var facing := 0.0
	# Survey the finished lattice. Seat the ring on its low side, facing
	# the nearest wash. Do not carve a pad or cut through a ramp to fit it.
	for x in range(50, 207, 12):
		for z in range(50, 207, 12):
			var p := corner + Vector2(x, z)
			var height := bed.height(p.x, p.y)
			if height > 20.0 or absf(p.y) < 57.0:
				continue
			var low := height
			var high := height
			for i in 16:
				var q := p + Vector2.from_angle(TAU * i / 16.0) * Dome.R
				var y := bed.height(q.x, q.y)
				low = minf(low, y)
				high = maxf(high, y)
			var score := high - low + 0.019 * p.distance_to(order.target)
			if high - low > 4.0 or score >= best or not field.course.clear_of_landmarks(p, 37.0):
				continue
			if not _clear(p - Vector2(field.campaign_band.anchor_m, 0), lanes, 60.0):
				continue
			var side := signf(field.course.routes.offset(-p.x) - p.y)
			var angle := (0.0 if side > 0 else PI) + side * ((order.seed_value % 51) * 0.01 + 0.2)
			var door := p + Vector2(sin(angle), cos(angle)) * 36.0
			var threshold := bed.height(door.x, door.y)
			if threshold > low + 2.2 or threshold < low - 1.0:
				continue
			best = score
			center = Vector3(p.x, low + 0.27, p.y)
			facing = angle
	if best == INF:
		return
	bed.frame = Transform3D(Basis(Vector3.UP, facing), center)
	Dome.new().build(site)
	payload.remnant = site


func utilities(key: Vector2i, plates) -> Site:
	var order := tiles[key]
	var gap := Gap.new()
	gap.survey(plates, order.target)
	if gap.anchors.is_empty():
		return null
	var site := Site.new(order.style, order.seed_value)
	site.bed.frame = gap.frame
	site.anchors = gap.anchors
	Utilities.new().build(site)
	return site


func attach(chunk: Node3D, payload: Dictionary, material: ShaderMaterial) -> MeshInstance3D:
	var site: Site = payload.remnant
	var parent := Node3D.new()
	parent.name = "Terraforming"
	parent.set_meta(&"variation", site.style)
	chunk.add_child(parent)
	return site.attach(parent, material)
