extends SceneTree

## godot --headless --script res://scripts/player/verify_glider_head_look.gd
const GliderScene := preload("res://scenes/player/glider.tscn")

var _skeleton: Skeleton3D
var _head: int
var _neck: int
var _face := Vector3.ZERO
var _neck_forward := Vector3.ZERO
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var glider := GliderScene.instantiate() as GliderPlayer
	glider.get_node("HoverboardAudio").free()
	root.add_child(glider)
	var camera := glider.get_node("Camera3D") as GliderCamera
	_skeleton = glider.get_node("Visual/GliderSkin/Model/GliderRoot/Hero_Rig/Skeleton3D")
	_head = _skeleton.find_bone(&"mixamorig_Head")
	_neck = _skeleton.find_bone(&"mixamorig_Neck")
	_skeleton.skeleton_updated.connect(_sample_pose)

	# Start close to the yaw wrap so the first turn crosses it.
	var yaw := deg_to_rad(175.0)
	glider.teleport_to(Vector3.ZERO, yaw)
	camera.snap_follow_yaw(yaw)
	camera.add_impact_trauma(1.0)
	camera.follow(glider, yaw, Vector3.FORWARD * 22.0, 0.016, true, null)
	await create_timer(0.2).timeout
	_check(_offset().length() < 0.01, "Centered view and camera shake should preserve the clip")

	camera.apply_look_input(-360.0, -360.0)
	await create_timer(0.6).timeout
	var up := _offset()
	_check(up.x > 0.2 and up.y > 0.2, "Eve should look left and up across the yaw wrap")
	var raw_neck := _skeleton.get_bone_global_pose(_neck).basis.z
	var neck_yaw := angle_difference(_yaw(raw_neck), _yaw(_neck_forward))
	_check(neck_yaw > 0.0 and neck_yaw < up.x, "The neck and head should share the turn")

	camera.snap_follow_yaw(yaw)
	camera.apply_look_input(800.0, 360.0)
	await create_timer(0.8).timeout
	var down := _offset()
	_check(down.x < -0.5 and down.x > -deg_to_rad(61.0), "Rightward glance should be limited")
	_check(down.y < -0.2 and down.y > -deg_to_rad(24.0), "Downward glance should be limited")
	_check(is_equal_approx(glider.get_yaw(), yaw), "Looking around should not steer the board")

	camera.snap_follow_yaw(yaw + deg_to_rad(179.0))
	await create_timer(0.8).timeout
	_check(_offset().length() < 0.01, "A rear view should release the look")
	camera.snap_follow_yaw(yaw - deg_to_rad(179.0))
	await create_timer(0.2).timeout
	_check(_offset().length() < 0.01, "Crossing the rear seam should not flip the head")

	camera.snap_follow_yaw(yaw - 1.0)
	await create_timer(0.6).timeout
	glider.teleport_to(Vector3.RIGHT, 0.0)
	camera.snap_follow_yaw(0.0)
	await process_frame
	await process_frame
	_check(_offset().length() < 0.01, "A teleport should clear the previous glance")
	camera.apply_look_input(360.0, 360.0)
	glider.end_run()
	await create_timer(0.3).timeout
	_check(_offset().length() < 0.01, "The camera should stop driving a finished run")
	if not _failed:
		print("Glider head look verification passed.")
	quit(1 if _failed else 0)


func _sample_pose() -> void:
	# Godot restores the original animation after the skeleton_updated signal.
	_face = _skeleton.get_bone_global_pose(_head).basis.z
	_neck_forward = _skeleton.get_bone_global_pose(_neck).basis.z


func _offset() -> Vector2:
	var raw := _skeleton.get_bone_global_pose(_head).basis.z.normalized()
	return Vector2(angle_difference(_yaw(raw), _yaw(_face)), asin(_face.normalized().y) - asin(raw.y))


func _yaw(direction: Vector3) -> float:
	return atan2(direction.x, direction.z)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
