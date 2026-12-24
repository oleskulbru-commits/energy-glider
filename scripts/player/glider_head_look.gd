extends SkeletonModifier3D

## Layer the player's view onto Eve's animated riding pose in board space.
const MAX_YAW := deg_to_rad(60.0)
const MAX_TWIST := deg_to_rad(88.0)
const NECK_SHARE := 0.38
const RESPONSE := 11.0
const MAX_SPEED := deg_to_rad(240.0)

var _glider: GliderPlayer
var _camera: GliderCamera
var _look := Vector2.ZERO
@onready var _neck := get_skeleton().find_bone(&"mixamorig_Neck")
@onready var _head := get_skeleton().find_bone(&"mixamorig_Head")


func _init(glider: GliderPlayer, camera: GliderCamera) -> void:
	name = "GliderHeadLook"
	_glider = glider
	_camera = camera


func reset() -> void:
	_look = Vector2.ZERO


func _process_modification_with_delta(delta: float) -> void:
	if _neck < 0 or _head < 0 or not _glider.is_piloted() or _glider.is_run_ended():
		reset()
		return

	var orbit := _camera.get_look_offset(_glider.get_yaw())
	# Ease back to the riding pose as the camera crosses directly in front of Eve.
	# This keeps the wrap at +/-180 degrees from switching shoulders in one frame.
	var reach := 1.0 - smoothstep(deg_to_rad(120.0), PI, absf(orbit.x))
	var target := Vector2(
		MAX_YAW * tanh(orbit.x / MAX_YAW),
		clampf(orbit.y * 0.65, deg_to_rad(-18.0), deg_to_rad(22.0))
	) * reach
	_look = _look.move_toward(_look.lerp(target, 1.0 - exp(-RESPONSE * delta)), MAX_SPEED * delta)
	if _look.is_zero_approx():
		return

	var skeleton := get_skeleton()
	var chest := skeleton.get_bone_global_pose(skeleton.get_bone_parent(_neck)).basis
	var neck := skeleton.get_bone_global_pose(_neck).basis
	var face := skeleton.get_bone_global_pose(_head).basis.z
	# The clips already turn her head, sometimes all the way over one shoulder.
	# Use the remaining range and never increase an already extreme twist.
	var facing := atan2(face.x, face.z)
	var twist := angle_difference(atan2(chest.z.x, chest.z.z), facing)
	var yaw := _look.x - clampf(facing, -MAX_YAW, MAX_YAW) * absf(_look.x) / MAX_YAW
	yaw = clampf(yaw, minf(0.0, -MAX_TWIST - twist), maxf(0.0, MAX_TWIST - twist))

	# Both bones turn around the same upright axis. Nod around the head's own right axis.
	var neck_turn := Quaternion((chest.inverse() * Vector3.UP).normalized(), yaw * NECK_SHARE)
	var head_turn := Quaternion((neck.inverse() * Vector3.UP).normalized(), yaw * (1.0 - NECK_SHARE))
	var nod := Quaternion(Vector3.RIGHT, _look.y)
	skeleton.set_bone_pose_rotation(_neck, neck_turn * skeleton.get_bone_pose_rotation(_neck))
	skeleton.set_bone_pose_rotation(_head, head_turn * skeleton.get_bone_pose_rotation(_head) * nod)
