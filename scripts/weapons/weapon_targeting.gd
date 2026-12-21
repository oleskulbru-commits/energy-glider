class_name WeaponTargeting
extends RefCounted

## Living magnets steal every weapon lock while in range. The Finger beats the boss; the boss beats the red drone.

const LASER_DRONE_GROUP := "laser_drone"
const RETICLE_SOURCES := &"player_reticle_sources"
const INSTANT_MARKER_SEC := 0.35
const BOSS_GROUP := "boss"
const FINGER_GROUP := "sun_eater_finger"
const MAGNET_GROUPS: Array[StringName] = [FINGER_GROUP, BOSS_GROUP, LASER_DRONE_GROUP]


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
		if pill == null or not pill.is_alive():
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
