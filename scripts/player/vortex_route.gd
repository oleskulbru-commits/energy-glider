extends RefCounted

# Keep the arrival outside the tower interaction radius and the recovery horde.
const TOWER_MARGIN := 55.0
const EON_MARGIN := 35.0

var destination: Vector2
var duration: float
var yaw: float


func plan(tree: SceneTree, terrain: TerrainManager, origin: Vector2, distance: float) -> void:
	var base := terrain.run_origin if terrain != null else Vector2.ZERO
	var level := LevelRun.level_at_world_x(origin.x, base.x)
	var tower := Vector2(base.x + LevelRun.tower_x_offsets_from_origin()[level - 1], base.y)
	for node in tree.get_nodes_in_group("upgrade_tower"):
		if node.tower_index == level and not node.is_bonus:
			tower = Vector2(node.global_position.x, node.global_position.z)
			break
	var target := tower
	var margin := TOWER_MARGIN
	var director := tree.get_first_node_in_group("eon_director")
	if director != null and director.is_rescuing_eon():
		var eon: Vector3 = director.get_eon_position()
		target = Vector2(eon.x, eon.z)
		margin = EON_MARGIN
	var direction := origin.direction_to(target)
	var reach := maxf(0.0, origin.distance_to(target) - margin)
	if direction.x < -0.001:
		reach = minf(reach, maxf(0.0, origin.x - tower.x - TOWER_MARGIN) / -direction.x)
	# Reserve the airborne approach, leaving enough travel to clear the largest rim.
	reach = minf(distance, minf(reach, maxf(72.0, reach - 190.0)))
	# Prefer a gentle exit. Shorten the trip if the far end hits another vortex.
	var fields := tree.get_nodes_in_group("quicksand")
	destination = origin
	var best := INF
	while reach > 0.0:
		var point := origin + direction * reach
		var blocked := false
		for field in fields:
			var site = field.site_at(point)
			if site != null and point.distance_to(site.center) < site.radius + 8.0:
				blocked = true
				break
		if not blocked:
			var slope := 1.0 - terrain.sample_normal(point.x, point.y).y if terrain != null else 0.0
			var score := slope + (distance - reach) * 0.002
			if score < best:
				best = score
				destination = point
			if slope < 0.08 or reach < origin.distance_to(destination) - 40.0:
				break
		reach -= 8.0
	duration = clampf(1.0 + origin.distance_to(destination) / 300.0, 2.0, 3.0)
	yaw = atan2(direction.x, direction.y)
