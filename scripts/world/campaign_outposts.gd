extends OutpostSpawner

const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")


func _pick_ridge_xz(approx: Vector3, terrain: TerrainManager) -> Vector2:
	# Each generator already clears its tower and westbound departure pad.
	if terrain is Campaign and terrain.region_at_x(approx.x):
		return Vector2(approx.x, approx.z)
	return super._pick_ridge_xz(approx, terrain)


func _bonus_site(pos: Vector3, terrain: TerrainManager) -> Vector3:
	if not terrain is Campaign:
		return pos
	var region := terrain.region_at_x(pos.x) as Campaign.Ground
	var side := signf(pos.z)
	if region is Campaign.Canyons:
		# Put the side objective in the wider wash. A kilometre-scale
		# lateral offset here would put the beacon on a canyon rim.
		var west := region.position.x - pos.x
		var width: float = region.plan.reach_at(west).half_width(west)
		pos.z = region.plan.route_z(west) + side * maxf(0.0, width - 23.0)
	elif region is Campaign.Badlands:
		var west := region.position.x - pos.x
		var a: float = region.course.routes.offset(west)
		var b: float = region.course.routes.offset(west, true)
		pos.z = side * (maxf(side * a, side * b) + 16.0)
	elif region is Campaign.Fractures:
		# Before the plates stream in, only the unbroken shore can support
		# a permanent outpost. Find the nearest one along this crossing.
		var local := pos - region.position
		var end_x := -region.world_stretch.length_m
		for i in range(0, 1001, 20):
			for direction: int in [1, -1]:
				var x := local.x + i * direction
				if x > 0.0 or x < end_x:
					continue
				var point := Vector3(x, 0.0, region.course.route_z(-x) + side * 48.0)
				if _on_shore(region, point):
					return region.position + point
		# A very short custom stretch can lack a full crossing.
		return region.position + Vector3(-48.0, 0.0, side * 96.0)
	return pos


func _on_shore(region: Campaign.Fractures, point: Vector3) -> bool:
	for delta: Vector3 in [Vector3.ZERO, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		if region.region_at(point + delta * 22.0) > 0.54:
			return false
	return true
