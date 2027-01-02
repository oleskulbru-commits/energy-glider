class_name WeaponTargeting
extends RefCounted

## Living magnets steal every weapon lock while in range. The Finger beats the boss; the boss beats the red drone.

const LASER_DRONE_GROUP := "laser_drone"
const RETICLE_SOURCES := &"player_reticle_sources"
const RETICLE_OBSERVERS := &"player_reticle_observers"
const INSTANT_MARKER_SEC := 0.35
const BOSS_GROUP := "boss"
const FINGER_GROUP := "sun_eater_finger"
const MAGNET_GROUPS: Array[StringName] = [FINGER_GROUP, BOSS_GROUP, LASER_DRONE_GROUP]


## Each player shares geometry for a single muzzle pose and tick. Active shots
## stay live so a later weapon can see what the earlier weapons actually fired.
var _sources: Dictionary[Node, StringName] = {}
var _scan: Scan
var _frame := -1
var _physics := false
var _cluster_frame := -1
var _clusters: Dictionary[float, Clusters] = {}


func track(source: Node, family: StringName) -> void:
	if not _sources.has(source):
		_sources[source] = family
		source.tree_exiting.connect(_forget.bind(source), CONNECT_ONE_SHOT)


func _forget(source: Node) -> void:
	_sources.erase(source)


func scan_for(tree: SceneTree, origin: Vector3, facing: Vector3) -> Scan:
	var physics := Engine.is_in_physics_frame()
	var frame := Engine.get_physics_frames() if physics else Engine.get_process_frames()
	if (
		_scan == null or _frame != frame or _physics != physics
		or _scan.origin != origin or _scan.facing != facing
		or tree.get_node_count_in_group(&"swarm_pill") != _scan.pills.size()
	):
		_frame = frame
		_physics = physics
		_scan = new_scan(tree, origin, facing)
	return _scan


## A homing missile searches from its own position without replacing the muzzle scan.
func new_scan(tree: SceneTree, origin: Vector3, facing: Vector3) -> Scan:
	var scan := Scan.new(tree.get_nodes_in_group(&"swarm_pill"), origin, facing)
	scan.tree = tree
	scan.sources = _sources
	# Several missiles can lose their locks in the same chain reaction.
	# Only the neighborhood counts are independent of the shooter's position.
	if Engine.is_in_physics_frame():
		var frame := Engine.get_physics_frames()
		if frame != _cluster_frame:
			_cluster_frame = frame
			_clusters.clear()
		scan.clusters = _clusters
	return scan


## Score nearby groups only when a Tesla or rocket actually needs a lock.
## Cap the score in packed swarms. The damage and bounce searches stay exact.
class Clusters:
	const MAX_NEIGHBORS := 8
	var _scores: Dictionary[Vector3, int] = {}
	var _radius: float
	var _cells: Dictionary[Vector2i, Array] = {}
	var _positions: Array[Vector3] = []
	var _ranked: Array[int] = []

	func _init(pills: Array, radius: float) -> void:
		_radius = radius
		for unit in pills:
			if not WeaponTargeting.can_target(unit):
				continue
			var pos: Vector3 = unit.global_position
			var key := _cell(pos)
			if not _cells.has(key):
				_cells[key] = []
			_cells[key].append(Vector2(pos.x, pos.z))

	func _cell(pos: Vector3) -> Vector2i:
		return Vector2i(floori(pos.x / _radius), floori(pos.z / _radius))

	func cached_score(pos: Vector3) -> int:
		return _scores.get(pos, -1)

	func measure_score(pos: Vector3) -> int:
		var count := _count(pos)
		_scores[pos] = count
		return count

	# When a shared lock dies, several missiles can reacquire on the same tick.
	# Group by density once, keeping scene order within each score. Only the
	# order is shared: each missile still checks live claims, range and sight.
	func rocket_order(pills: Array) -> Array[int]:
		var positions: Array[Vector3] = []
		positions.resize(pills.size())
		for i in pills.size():
			if not is_instance_valid(pills[i]):
				return []
			positions[i] = (pills[i] as Node3D).global_position
		if positions == _positions:
			return _ranked
		_positions = positions
		var buckets: Array[Array] = []
		# Scores run from 0 to the cap, plus -1 for a position outside
		# the original neighborhood snapshot (e.g. an already dead unit).
		for i in MAX_NEIGHBORS + 2:
			buckets.append([])
		for i in pills.size():
			var pos := positions[i]
			var score := cached_score(pos)
			if score < 0:
				score = measure_score(pos)
			buckets[MAX_NEIGHBORS - score].append(i)
		_ranked.clear()
		for bucket in buckets:
			_ranked.append_array(bucket)
		return _ranked

	func _count(pos: Vector3) -> int:
		var center := Vector2(pos.x, pos.z)
		var cell := _cell(pos)
		var count := 0
		for x in range(cell.x - 1, cell.x + 2):
			for z in range(cell.y - 1, cell.y + 2):
				var key := Vector2i(x, z)
				if not _cells.has(key):
					continue
				for neighbor: Vector2 in _cells[key]:
					if center.distance_squared_to(neighbor) <= _radius * _radius:
						count += 1
						if count > MAX_NEIGHBORS:
							return MAX_NEIGHBORS
		return count - 1 # Exclude the candidate itself.


static func can_target(unit: Node3D) -> bool:
	if not is_instance_valid(unit) or unit.is_queued_for_deletion():
		return false
	if unit is CombatDrone and (unit as CombatDrone).invulnerable:
		return false
	return not unit is SwarmPill or (unit as SwarmPill).is_alive()


class Scan:
	const ROCKET_CLUSTER_M := 8.0
	enum Sight { UNKNOWN, UNTESTED, BLOCKED, CLEAR }
	var pills: Array
	var origin: Vector3
	var facing: Vector3
	var tree: SceneTree
	var sources: Dictionary[Node, StringName] = {}
	var clusters: Dictionary[float, Clusters] = {}
	var _points: Array[Vector3] = []
	var _xz: Array[float] = []
	var _sight := PackedByteArray()

	func _init(roster: Array, muzzle: Vector3, forward: Vector3) -> void:
		pills = roster
		origin = muzzle
		facing = forward
		_points.resize(pills.size())
		_xz.resize(pills.size())
		_sight.resize(pills.size())

	# Health and priority are always read live. Normal hits don't move the
	# surviving hitboxes until physics runs. A boss can change phase immediately.
	func invalidate() -> void:
		clusters.clear()
		if tree == null or tree.get_node_count_in_group(BOSS_GROUP) > 0:
			_sight.fill(Sight.UNKNOWN)

	func _distance(i: int, shotgun: bool) -> float:
		if _sight[i] == Sight.UNKNOWN:
			var point := WeaponTargeting.lock_point(pills[i], origin)
			_points[i] = point
			var in_front := WeaponTargeting.point_in_front(origin, facing, point)
			_xz[i] = AutoRifle.xz_distance(origin, point) if in_front else INF
			_sight[i] = Sight.UNTESTED
		if not shotgun:
			return _xz[i]
		# A shotgun can also point straight down just behind the muzzle.
		if _xz[i] == INF and AutoRifle.xz_distance(origin, _points[i]) > AutoShotgun.BELOW_XZ_EPS_M:
			return INF
		return origin.distance_to(_points[i])

	func _visible(i: int) -> bool:
		if _sight[i] == Sight.UNTESTED:
			var clear := WeaponTargeting.has_line_of_sight(origin, pills[i], _points[i])
			_sight[i] = Sight.CLEAR if clear else Sight.BLOCKED
		return _sight[i] == Sight.CLEAR

	func _other_locks(family: StringName) -> Array[Node3D]:
		var taken: Array[Node3D] = []
		for source: Node in sources:
			if sources[source] != family and not source.is_queued_for_deletion():
				source.call(&"append_reticle_targets", taken)
		return taken

	func pick(
		family: StringName, range_m: float, aimed: bool, rng: RandomNumberGenerator = null,
		exclude: Dictionary = {}, current: Node3D = null
	) -> Node3D:
		var shotgun := family == UpgradeCatalog.FAMILY_SHOTGUN
		for group in MAGNET_GROUPS:
			if tree != null and tree.get_node_count_in_group(group) == 0:
				continue
			var magnet := WeaponTargeting._find_group_magnet(
				group, pills, origin, facing, range_m, shotgun, AutoShotgun.BELOW_XZ_EPS_M
			)
			if magnet != null:
				return magnet
		var taken: Array[Node3D] = []
		if not aimed:
			taken = _other_locks(family)
		if family == UpgradeCatalog.FAMILY_RIFLE and not aimed:
			return _rifle(range_m, taken, rng)
		if family == UpgradeCatalog.FAMILY_ROCKET and aimed:
			return _aimed_rocket(range_m)
		return _best_single(family, range_m, aimed, current, exclude, taken)

	func _rifle(range_m: float, taken: Array[Node3D], rng: RandomNumberGenerator) -> Node3D:
		var choices: Array[Node3D] = []
		var fallback: Array[Node3D] = []
		for i in pills.size():
			var unit := pills[i] as Node3D
			if not WeaponTargeting.can_target(unit) or _distance(i, false) > range_m:
				continue
			if unit in taken:
				if choices.is_empty() and _visible(i):
					fallback.append(unit)
			elif _visible(i):
				choices.append(unit)
		if choices.is_empty():
			choices = fallback
		if choices.is_empty():
			return null
		return choices[0] if rng == null else choices[rng.randi_range(0, choices.size() - 1)]

	func _aimed_rocket(range_m: float) -> Node3D:
		var targets: Array[Node3D] = []
		var points: Array[Vector3] = []
		for i in pills.size():
			if WeaponTargeting.can_target(pills[i]) and _distance(i, false) <= range_m and _visible(i):
				targets.append(pills[i])
				points.append(_points[i])
		if targets.is_empty():
			return null
		return AutoRocket.rank_candidates(targets, points, origin, facing, range_m, 1)[0]

	# Cast a terrain ray only when the candidate can beat the best visible lock.
	func _best_single(
		family: StringName, range_m: float, aimed: bool, current: Node3D,
		exclude: Dictionary, taken: Array[Node3D]
	) -> Node3D:
		var shotgun := family == UpgradeCatalog.FAMILY_SHOTGUN
		var strong := family == UpgradeCatalog.FAMILY_LASER and not aimed
		var rocket := family == UpgradeCatalog.FAMILY_ROCKET
		var radius := ROCKET_CLUSTER_M if rocket else 0.0
		if family == UpgradeCatalog.FAMILY_TESLA and not aimed:
			radius = AutoRifle.bounce_range_for(range_m)
		var nearby: Clusters = clusters.get(radius) if radius > 0.0 else null
		var best: Node3D
		var best_score := -1
		var best_tie := -INF
		var free := false
		# Sustain an uncontested beam. Re-score toughness when acquiring a lock.
		if strong and WeaponTargeting.can_target(current) and current not in taken:
			var active := pills.find(current)
			if (
				active >= 0 and not exclude.has(current.get_instance_id())
				and _distance(active, false) <= range_m and _visible(active)
			):
				return current
		# Leave a single scan lazy. Only sort when another rocket already
		# built the neighborhood table in this physics tick.
		var order: Array[int] = []
		if rocket and nearby != null:
			order = nearby.rocket_order(pills)
		var ranked := not order.is_empty()
		for slot in pills.size():
			var i := order[slot] if ranked else slot
			var unit := pills[i] as Node3D
			if not WeaponTargeting.can_target(unit) or exclude.has(unit.get_instance_id()):
				continue
			var available := unit not in taken
			if free and not available:
				continue
			var score := 0
			if strong and unit is SwarmPill:
				score = (unit as SwarmPill).get_max_health()
			elif radius > 0.0:
				# A missile can reuse another shooter's counts before testing its own hitboxes.
				score = nearby.cached_score(unit.global_position) if nearby else -1
				if ranked and free and score < best_score:
					break
			if score >= 0 and available == free and score < best_score:
				continue
			var distance := _distance(i, shotgun)
			if distance > range_m:
				continue
			if score < 0:
				# On the initial scan, only score reachable locks. All living
				# neighbors still count at the range edge.
				if nearby == null:
					nearby = Clusters.new(pills, radius)
					clusters[radius] = nearby
				score = nearby.measure_score(unit.global_position)
				if available == free and score < best_score:
					continue
			var tie := AutoRocket.aim_score(origin, facing, _points[i], range_m) if rocket else -distance
			if available == free and score == best_score and tie <= best_tie:
				continue
			if _visible(i):
				best = unit
				best_score = score
				best_tie = tie
				free = available
		return best


## Broad phase for one synchronous chain. Never keep a grid across movement
## or physics ticks. Always use the exact hitbox at the edge of the range.
class NearbyTargets:
	const MIN_TARGETS := 48
	var _all: Array
	var _cells: Dictionary[Vector2i, Array] = {}
	var _size: float
	var _reach: float
	var _centers: Dictionary[Node3D, Vector3] = {}
	var magnet_ranks: Dictionary[Node3D, int] = {}
	var _inner: float
	var _min_cell := Vector2i.MAX
	var _max_cell := Vector2i.MIN

	func _init(targets: Array, radius: float, for_bounces := false) -> void:
		_all = targets
		_size = maxf(radius, 8.0)
		var padding := 0.001
		for i in targets.size():
			var target := targets[i] as Node3D
			if not is_instance_valid(target):
				continue
			var center := target.global_position
			if target is SwarmPill:
				var pill := target as SwarmPill
				if not pill.is_alive():
					continue
				center = pill.hit_center()
				padding = maxf(padding, pill.aim_bounds_radius() + 0.001)
				if for_bounces:
					var rank := WeaponTargeting.magnet_rank(pill)
					if rank < MAGNET_GROUPS.size():
						magnet_ranks[pill] = rank
			if for_bounces:
				_centers[target] = center
			var key := _cell(center)
			_min_cell = _min_cell.min(key)
			_max_cell = _max_cell.max(key)
			if not _cells.has(key):
				_cells[key] = []
			_cells[key].append(i)
		_reach = radius + padding
		_inner = radius - padding

	func in_bounce_range(origin: Vector3, target: Node3D, radius: float) -> bool:
		var distance := AutoRifle.xz_distance(origin, _centers[target])
		if distance <= _inner:
			return true
		if distance > _reach:
			return false
		return WeaponTargeting.in_xz_range(origin, target, radius)

	func _cell(pos: Vector3) -> Vector2i:
		return Vector2i(floori(pos.x / _size), floori(pos.z / _size))

	func near(center: Vector3) -> Array:
		var margin := Vector3(_reach, 0.0, _reach)
		var low := _cell(center - margin).max(_min_cell)
		var high := _cell(center + margin).min(_max_cell)
		if low.x > high.x or low.y > high.y:
			return []
		if low == _min_cell and high == _max_cell:
			return _all
		var indices: Array = []
		for x in range(low.x, high.x + 1):
			for z in range(low.y, high.y + 1):
				var key := Vector2i(x, z)
				if _cells.has(key):
					indices.append_array(_cells[key])
		# Preserve scene order for seeded bounce rolls and secondary kills.
		indices.sort()
		var found: Array = []
		for i in indices:
			found.append(_all[i])
		return found


class RecentShots:
	var _remaining: Dictionary[int, float] = {}

	func record(target: Node3D) -> void:
		_remaining[target.get_instance_id()] = INSTANT_MARKER_SEC
		WeaponTargeting.watch_shot(target)

	func advance(delta: float) -> void:
		if _remaining.is_empty():
			return
		for id in _remaining.keys():
			if not is_instance_id_valid(id) or _remaining[id] <= delta:
				_remaining.erase(id)
			else:
				_remaining[id] -= delta

	func append_to(targets: Array[Node3D]) -> void:
		for id in _remaining:
			if is_instance_id_valid(id):
				targets.append(instance_from_id(id) as Node3D)


## A primary shot can hit and free its target before the HUD's next frame.
## Subscribe in time for that hit without tracking every enemy or chain bounce.
static func watch_shot(target: Node3D) -> void:
	if is_instance_valid(target) and target.is_inside_tree():
		target.get_tree().call_group(RETICLE_OBSERVERS, &"watch_primary_shot", target)


static func lock_point(target: Node3D, from: Vector3) -> Vector3:
	if target == null or not is_instance_valid(target):
		return Vector3.ZERO
	if target is SwarmPill:
		return (target as SwarmPill).closest_aim_point(from)
	return target.global_position


## Test the muzzle-to-lock segment against the streamed terrain collision mesh.
static func has_line_of_sight(origin: Vector3, target: Node3D, point := Vector3.INF) -> bool:
	if not target.is_inside_tree():
		return true
	if point == Vector3.INF:
		point = lock_point(target, origin)
	if origin.is_equal_approx(point):
		return true
	var query := PhysicsRayQueryParameters3D.create(origin, point, TerrainQuery.DEFAULT_COLLISION_MASK)
	if target is CollisionObject3D:
		query.exclude = [(target as CollisionObject3D).get_rid()]
	return target.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


static func in_xz_range(origin: Vector3, target: Node3D, range_m: float) -> bool:
	return AutoRifle.xz_distance(origin, lock_point(target, origin)) <= range_m


static func in_3d_range(origin: Vector3, target: Node3D, range_m: float) -> bool:
	return origin.distance_to(lock_point(target, origin)) <= range_m


static func is_lock_in_front(origin: Vector3, facing: Vector3, target: Node3D) -> bool:
	return point_in_front(origin, facing, lock_point(target, origin))


static func point_in_front(origin: Vector3, facing: Vector3, pos: Vector3) -> bool:
	var to := Vector3(pos.x - origin.x, 0.0, pos.z - origin.z)
	if to.length_squared() < 0.0001:
		return true
	return AutoRifle.is_in_front(origin, facing, pos)


static func find_magnet(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	use_3d_range: bool = false,
	below_xz_eps_m: float = 0.05
) -> Node3D:
	for group in MAGNET_GROUPS:
		var magnet := _find_group_magnet(
			group, pills, origin, facing, range_m, use_3d_range, below_xz_eps_m
		)
		if magnet != null:
			return magnet
	return null


## Kept for existing weapon call sites. Finger outranks the boss, which outranks the red drone.
static func find_laser_drone_magnet(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	use_3d_range: bool = false,
	below_xz_eps_m: float = 0.05
) -> Node3D:
	return find_magnet(pills, origin, facing, range_m, use_3d_range, below_xz_eps_m)


static func magnet_rank(target: Node3D) -> int:
	if target is SwarmPill:
		for i in MAGNET_GROUPS.size():
			if target.is_in_group(MAGNET_GROUPS[i]):
				return i
	return MAGNET_GROUPS.size()


static func find_magnet_bounce(
	pills: Array,
	from: Vector3,
	bounce_range: float,
	exclude: Dictionary = {}
) -> Node3D:
	for group in MAGNET_GROUPS:
		var magnet := _find_group_magnet_bounce(group, pills, from, bounce_range, exclude)
		if magnet != null:
			return magnet
	return null


static func find_laser_drone_magnet_bounce(
	pills: Array,
	from: Vector3,
	bounce_range: float,
	exclude: Dictionary = {}
) -> Node3D:
	return find_magnet_bounce(pills, from, bounce_range, exclude)


static func _find_group_magnet(
	group: StringName,
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	use_3d_range: bool,
	below_xz_eps_m: float
) -> Node3D:
	for node in pills:
		if node == null or not is_instance_valid(node):
			continue
		if not (node as Node).is_in_group(group):
			continue
		var pill := node as SwarmPill
		if not can_target(pill):
			continue
		var pos := lock_point(pill, origin)
		if use_3d_range:
			if origin.distance_to(pos) > range_m:
				continue
			var xz := AutoRifle.xz_distance(origin, pos)
			if xz > below_xz_eps_m and not AutoRifle.is_in_front(origin, facing, pos):
				continue
		else:
			if AutoRifle.xz_distance(origin, pos) > range_m:
				continue
			if not point_in_front(origin, facing, pos):
				continue
		if not has_line_of_sight(origin, pill, pos):
			continue
		return pill
	return null


static func _find_group_magnet_bounce(
	group: StringName,
	pills: Array,
	from: Vector3,
	bounce_range: float,
	exclude: Dictionary = {}
) -> Node3D:
	for node in pills:
		if node == null or not is_instance_valid(node):
			continue
		if not (node as Node).is_in_group(group):
			continue
		var pill := node as SwarmPill
		if pill == null or not pill.is_alive():
			continue
		if exclude.has(pill.get_instance_id()):
			continue
		if AutoRifle.xz_distance(from, lock_point(pill, from)) > bounce_range:
			continue
		return pill
	return null
