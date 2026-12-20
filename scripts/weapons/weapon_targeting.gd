class_name WeaponTargeting
extends RefCounted

## Living magnets steal every weapon lock while in range. The Finger beats the boss; the boss beats the red drone.

const LASER_DRONE_GROUP := "laser_drone"
const RETICLE_SOURCES := &"player_reticle_sources"
const INSTANT_MARKER_SEC := 0.35
const BOSS_GROUP := "boss"
const FINGER_GROUP := "sun_eater_finger"
const MAGNET_GROUPS: Array[StringName] = [FINGER_GROUP, BOSS_GROUP, LASER_DRONE_GROUP]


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
static func has_line_of_sight(origin: Vector3, target: Node3D) -> bool:
	if not target.is_inside_tree():
		return true
	var point := lock_point(target, origin)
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
	var pos := lock_point(target, origin)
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
			if not is_lock_in_front(origin, facing, pill):
				continue
		if not has_line_of_sight(origin, pill):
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
