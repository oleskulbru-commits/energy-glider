extends OutpostSpawner

const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")


func _pick_ridge_xz(approx: Vector3, terrain: TerrainManager) -> Vector2:
	var request := Vector2(approx.x, approx.z)
	if terrain is Campaign and terrain.corridors.sites.has(request):
		return terrain.corridors.sites[request]
	return super._pick_ridge_xz(approx, terrain)


func _bonus_site(pos: Vector3, terrain: TerrainManager) -> Vector3:
	if not terrain is Campaign:
		return pos
	var request := Vector2(pos.x, pos.z)
	if terrain.corridors.sites.has(request):
		var site: Vector2 = terrain.corridors.sites[request]
		return Vector3(site.x, pos.y, site.y)
	# The route browser can also probe hypothetical sites on legs where a
	# bonus didn't roll. Never change the streaming plan for those probes.
	var region := terrain.region_at_x(pos.x) as Campaign.Ground
	var side := signf(pos.z)
	if region is Campaign.Canyons or region is Campaign.Badlands:
		var site := Campaign.Departures.wash_lane(region, request, side).site
		return Vector3(site.x, pos.y, site.y)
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
