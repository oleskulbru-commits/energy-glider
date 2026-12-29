extends "res://scripts/test/canyons_combat_spawner.gd"

const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
const Crust := Campaign.Fractures


func _region(x: float) -> Campaign.Ground:
	var terrain := _terrain as Campaign
	return terrain.region_at_x(x) if terrain else null


func _needs_footing(origin: Vector3) -> bool:
	return _region(origin.x) != null


func _channel_at(x: float) -> Terrain:
	return _region(x) as Terrain


func _has_footing(p: Vector3) -> bool:
	var field := _region(p.x) as Crust
	if field:
		var x := p.x - field.position.x
		if p.y < field.lip_height(x, p.z) - Crust.OPEN_DROP:
			return false
		var point := Vector2(x, p.z)
		for ramp in field.course.crossing(-x).ramps:
			if point.distance_squared_to(ramp.lip) < 100.0 or point.distance_squared_to(ramp.target) < 100.0:
				return false
	return super._has_footing(p)


func _airspace(track: Node3D, candidate: Vector3) -> Vector3:
	var field := _region(candidate.x) as Crust
	if field:
		var lip := field.lip_height(candidate.x - field.position.x, candidate.z)
		candidate.y = maxf(candidate.y, lip + CombatDroneScript.CRUISE_HEIGHT_M)
		return candidate
	return super._airspace(track, candidate) if _channel_at(candidate.x) else candidate


func _cull_active(night_hunt: bool) -> void:
	super._cull_active(night_hunt)
	for i in range(_active.size() - 1, -1, -1):
		var p: Vector3 = _active[i].global_position
		var field := _region(p.x) as Crust
		if field and p.y < field.culling_lip(p.x - field.position.x, p.z) - Crust.OPEN_DROP:
			_active[i].queue_free()
			_active.remove_at(i)
