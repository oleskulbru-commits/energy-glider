class_name CameraImpactShake
extends RefCounted

## Proximity-scaled trauma requests for GliderCamera impact shake.

const MIN_TRAUMA := 0.015
const Pad := preload("res://scripts/input/controller_input.gd")
const FOOTSTEP_SHAKE_COOLDOWN_SEC := 0.045
const FOOTSTEP_STRENGTH_THRESHOLD := 0.12

static var _last_footstep_shake_sec := -1.0


static func request(
	tree: SceneTree,
	world_pos: Vector3,
	strength: float,
	radius_m: float,
	explosion := false,
	direction := Vector3.ZERO
) -> void:
	if tree == null or strength < MIN_TRAUMA or radius_m <= 0.0:
		return
	if strength <= FOOTSTEP_STRENGTH_THRESHOLD and not _footstep_cooldown_ready(tree):
		return
	# GliderCamera registers itself on ready. Worlds without a rider should
	# never walk the entire scene for each casualty in a chain reaction.
	var rig := tree.get_first_node_in_group(&"player_rig") as PlayerRig
	var camera := rig.get_follow_camera() if rig else null
	if camera == null:
		camera = tree.get_first_node_in_group(&"glider_camera") as GliderCamera
	if camera == null:
		return
	var player_pos := rig.get_tracking_position() if rig else _standalone_position(tree)
	var trauma := compute_trauma(strength, player_pos.distance_to(world_pos), radius_m)
	if trauma < MIN_TRAUMA:
		return
	camera.add_impact_trauma(trauma, world_pos.direction_to(player_pos) if explosion else direction)
	if explosion and Pad.device >= 0 and rig and rig.is_look_input_enabled() and not tree.paused:
		# Reuse the distance falloff, independently of the camera shake setting.
		Pad.pulse(minf(0.18, trauma * 0.4), minf(0.48, trauma), 0.12)
	if strength <= FOOTSTEP_STRENGTH_THRESHOLD:
		_last_footstep_shake_sec = _tree_time_sec(tree)


static func compute_falloff(dist: float, radius_m: float) -> float:
	var t := clampf(1.0 - dist / radius_m, 0.0, 1.0)
	return t * t


static func compute_trauma(strength: float, dist: float, radius_m: float) -> float:
	return strength * compute_falloff(dist, radius_m)


static func _footstep_cooldown_ready(tree: SceneTree) -> bool:
	if _last_footstep_shake_sec < 0.0:
		return true
	return _tree_time_sec(tree) - _last_footstep_shake_sec >= FOOTSTEP_SHAKE_COOLDOWN_SEC


static func _tree_time_sec(tree: SceneTree) -> float:
	return float(Time.get_ticks_msec()) * 0.001


static func _standalone_position(tree: SceneTree) -> Vector3:
	var glider := tree.root.find_child("Glider", true, false) as Node3D
	if glider != null:
		return glider.global_position
	return Vector3.ZERO
