extends "res://scripts/test/badlands_combat_spawner.gd"

## Keep the normal combat schedule. A straight projection along the board's
## heading can land several hundred metres up a cliff at the next bend.
const Terrain := preload("res://scripts/test/canyons_combat_terrain.gd")


func _channel_at(_x: float) -> Terrain:
	return _terrain as Terrain


func _in_channel(origin: Vector3, candidate: Vector3) -> Vector3:
	var channel := _channel_at(candidate.x)
	if not channel:
		return candidate
	var plan := channel.plan
	var here := channel.global_position.x - origin.x
	var west := channel.global_position.x - candidate.x
	var inside := absf(origin.z - plan.route_z(here, true)) < absf(origin.z - plan.route_z(here))
	var reach := plan.reach_at(west)
	var center := plan.route_z(west, inside)
	var widths := Vector2.ONE * reach.cut_half_width(west) if inside else reach.wash_widths(west)
	if candidate.z < center - widths.x + 5.0 or candidate.z > center + widths.y - 5.0:
		candidate.z = center + _rng.randf_range(-0.55 * widths.x, 0.55 * widths.y)
	return candidate


func _ground_candidate(origin: Vector3, offset: Vector2) -> Vector3:
	return _in_channel(origin, super._ground_candidate(origin, offset))


func _has_footing(p: Vector3) -> bool:
	var channel := _channel_at(p.x)
	if channel and channel.plan.bank_distance(channel.global_position.x - p.x, p.z) > -4.0:
		return false
	return super._has_footing(p)


func _drone_spawn_position(track: Node3D) -> Vector3:
	return _airspace(track, super._drone_spawn_position(track))


func _machine_gun_drone_spawn_position(track: Node3D, ahead_m: float) -> Vector3:
	return _airspace(track, super._machine_gun_drone_spawn_position(track, ahead_m))


func _airspace(track: Node3D, candidate: Vector3) -> Vector3:
	var p := _in_channel(track.global_position, candidate)
	p.y = _terrain.sample_height(p.x, p.z) + CombatDroneScript.CRUISE_HEIGHT_M
	return p
