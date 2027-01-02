extends RefCounted

## One deterministic north/south section of the Badlands. Positions are world
## XZ. A run may cross several mesh chunks, so placement never uses a chunk RNG.
const Routes := preload("res://scripts/test/procedural_badlands_routes.gd")
const SPAN := 1536.0
const TOWER := Vector2(-1250.0, 46.0)
const LEAD_IN := 55.0
const TEST_SEEDS := [7241, 2873, 5419, 8632, 9617]


class Mesa:
	var lip: Vector2
	var direction: Vector2
	var rise: float
	var half_width: float
	var gap: float
	var cap: float
	var foot: float
	var start: Vector2
	var finish: Vector2
	var bounds: Rect2

	func _init(rng: RandomNumberGenerator, center_z: float, split: bool, side: int, scale: float, reach: float) -> void:
		rise = rng.randf_range(27.0, 38.0) if split else rng.randf_range(13.0, 28.0)
		gap = rng.randf_range(28.0, 37.0) if split else 0.0
		half_width = rng.randf_range(55.0, 94.0) * scale
		cap = rng.randf_range(62.0, 121.0)
		foot = cap + rise * rng.randf_range(7.4, 8.6)
		direction = Vector2.LEFT.rotated(rng.randf_range(-1.08, 1.08))
		var z := rng.randf_range(0.0, reach) * side
		if center_z != 0.0:
			z = rng.randf_range(-SPAN * 0.5, SPAN * 0.5)
		lip = Vector2(-rng.randf_range(710.0 + foot, 1525.0 if split else 1740.0), center_z + z)
		start = lip - direction * (foot + LEAD_IN)
		finish = lip + direction * (gap + 250.0 if split else 110.0)
		bounds = Rect2(start, Vector2.ZERO).expand(finish).grow(half_width + 56.0)

	func clearance(p: Vector2) -> float:
		return p.distance_to(Geometry2D.get_closest_point_to_segment(p, start, finish))

	# A missed jump lands in the slot between two high faces. Keep the
	# surrounding rock low on both shoulders until the slot opens onto
	# surveyed ground. This leaves both riding surfaces intact.
	func bank_weight(p: Vector2, distance: float) -> float:
		var weight := smoothstep(29.0, half_width + 42.0, distance)
		if gap > 0.0:
			var slot := absf((p - lip).dot(direction) - 0.5 * gap)
			weight *= smoothstep(20.0, 44.0, maxf(slot, distance - 42.0))
		return weight

	func clear_for_rock(p: Vector2, radius: float) -> bool:
		if clearance(p) < 24.0 + radius:
			return false
		if gap <= 0.0:
			return true
		var local := p - lip
		return absf(local.dot(direction) - gap * 0.5) > 18.0 + radius \
			or absf(local.cross(direction)) > 68.0 + radius

	func fits(center_z: float, arch: Vector2, others: Array[Mesa], routes: Routes, barriers: PackedFloat32Array) -> bool:
		# Keep a landing and approach on either side of each section boundary.
		for p in [start, finish]:
			if absf(p.y - center_z) > SPAN * 0.5 - 62.0:
				return false
		if clearance(TOWER) < 93.0 or clearance(arch) < 102.0:
			return false
		for other in others:
			var pair := Geometry2D.get_closest_points_between_segments(start, finish, other.start, other.finish)
			if pair[0].distance_to(pair[1]) < 36.0 + maxf(half_width, other.half_width):
				return false
		if routes:
			for west in barriers:
				if clearance(Vector2(-west, 0.0)) < 104.0:
					return false
			# Protect both the floor of the wash and the centre of a jump.
			# The shoulders can blend into a bank on either side.
			var samples := ceili(start.distance_to(finish) / 20.0)
			for i in samples + 1:
				var p := start.lerp(finish, float(i) / samples)
				if minf(absf(p.y - routes.offset(-p.x)), absf(p.y - routes.offset(-p.x, true))) < 54.0:
					return false
		return true


class Spur:
	var tip: Vector2
	var root: Vector2
	var width: float
	var rise: float
	var bounds: Rect2

	func _init(rng: RandomNumberGenerator, anchor: Vector2, side: float) -> void:
		# Some beds run diagonally across a valley, others erode down to
		# isolated buttes. The ridge axis always passes through its anchor.
		var axis := Vector2(rng.randf_range(-0.85, 0.85), side).normalized()
		tip = anchor - axis * rng.randf_range(0.0, 123.0)
		var length := rng.randf_range(34.0, 276.0)
		width = rng.randf_range(62.0, 138.0)
		rise = rng.randf_range(36.0, 70.0)
		# Spurs belong to the central section. Even an eroded rim must
		# end before the next section starts sampling its own features.
		var margin := width + 86.0
		var room := SPAN * 0.5 - absf(anchor.y) - margin
		root = anchor + axis * minf(length, room / absf(axis.y))
		bounds = Rect2(tip, Vector2.ZERO).expand(root).grow(margin)

	func height(p: Vector2, rock: float, erosion: float) -> float:
		if not bounds.has_point(p):
			return 0.0
		var nearest := Geometry2D.get_closest_point_to_segment(p, root, tip)
		var rim := width - p.distance_to(nearest) + 36.0 * rock + 19.0 * erosion
		var sides := 0.25 * smoothstep(-21.0, -5.0, rim + 10.0 * erosion)
		sides += 0.43 * smoothstep(-6.0, 4.0, rim)
		sides += 0.32 * smoothstep(11.0, 23.0, rim - 12.0 * rock)
		return rise * sides


var mesas: Array[Mesa] = []
var arch: Vector2
var spurs: Array[Spur] = []
var routes: Routes


func _init(seed_value: int, index: int, scale: float, natural_relief: Callable) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(seed_value, index, 731))
	var center_z := index * SPAN
	var barriers := PackedFloat32Array()
	if index == 0:
		# Shape the rock first. The two main outcrops close the straight
		# line between towers without fixing the side used to pass them.
		barriers.append(rng.randf_range(728.0, 1048.0))
		barriers.append(rng.randf_range(1452.0, 1790.0))
		var geology := RandomNumberGenerator.new()
		geology.seed = hash(Vector2i(seed_value, 601))
		for west in barriers:
			spurs.append(Spur.new(geology, Vector2(-west, 0.0), -1.0 if geology.randi() % 2 else 1.0))
		for i in geology.randi_range(0, 3):
			var flank := -1.0 if geology.randi() % 2 else 1.0
			var at := Vector2(-geology.randf_range(630.0, 1900.0), flank * geology.randf_range(130.0, 310.0))
			spurs.append(Spur.new(geology, at, flank))
		routes = Routes.new(rng, func(p: Vector2) -> float:
			var height: float = natural_relief.call(p)
			for spur in spurs:
				height = maxf(height, spur.height(p, 0.0, 0.0))
			return height, barriers)
		arch = _place_arch(geology)
	else:
		arch = Vector2(-rng.randf_range(660.0, 1780.0), center_z + rng.randf_range(-360.0, 360.0))

	# Reserve the jump pairs first, then fill open shoulders with climbs.
	var first_side := 1 if rng.randi() % 2 else -1
	for slot in rng.randi_range(6, 8):
		# Wide forks can leave little room for the sixth climb. Search
		# both banks again before giving up on a required placement.
		var attempts := 480 if mesas.size() < 6 else 240
		for attempt in attempts:
			var side := first_side if slot % 2 == 0 else -first_side
			if attempt % 240 >= 120:
				side *= -1
			var reach := minf(0.5 * SPAN - 62.0, 395.0 + attempt * 6.0)
			var mesa := Mesa.new(rng, center_z, mesas.size() < 2, side, scale, reach)
			if mesa.fits(center_z, arch, mesas, routes, barriers):
				mesas.append(mesa)
				break


func _place_arch(rng: RandomNumberGenerator) -> Vector2:
	# A west-facing span fits a gentle stretch on either branch. Keep
	# the piers out of the other line where the two paths draw together.
	var best := -INF
	var point := Vector2.ZERO
	var target := rng.randf_range(640.0, 1860.0)
	for i in range(620, 1880, 20):
		var outside := rng.randi() % 2 == 0
		var z := wash_z(i, outside)
		var separation := absf(z - wash_z(i, not outside))
		var slope := absf(wash_z(i + 20, outside) - wash_z(i - 20, outside)) / 40.0
		var score := rng.randf() * 0.6 - 2.0 * slope - absf(i - target) * 0.002
		if absf(z) < 85.0 or absf(i + TOWER.x) < 165.0:
			score -= 5.0
		if separation > 4.0 and separation < 59.0:
			score -= 5.0
		if score > best:
			point = Vector2(-i, z)
			best = score
	return point


func wash_z(west: float, outside := false) -> float:
	return routes.offset(west, outside) if routes else 0.0


func wash_distance(p: Vector2) -> float:
	if not routes:
		return INF
	return minf(absf(p.y - routes.offset(-p.x)), absf(p.y - routes.offset(-p.x, true)))


func clear_for_rock(p: Vector2, radius: float) -> bool:
	if wash_distance(p) < 23.0 + radius or p.distance_to(TOWER) < 44.0 + radius:
		return false
	if absf(p.x - arch.x) < 172.0 + radius and absf(p.y - arch.y) < 17.0 + radius:
		return false
	for mesa in mesas:
		if not mesa.clear_for_rock(p, radius):
			return false
	return true
