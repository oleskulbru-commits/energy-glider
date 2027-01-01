extends SkeletonModifier3D

## Keep the centre of each closed glove on the handlebar after the riding clips blend.
## Hand-local offset from the wrist to the bar, just inside the curled fingers.
const PALM := Vector3(0.0, 0.080, 0.032)
# Right wrist relative to SailPivot in Eve_Forward, used when the idle clip
# would lower the arm. Leave the title screen's one-handed idle alone.
const RIDING_WRIST := Basis(
	Vector3(0.960839, 0.269631, -0.064428),
	Vector3(0.065691, 0.004309, 0.997840),
	Vector3(0.269320, -0.962982, -0.013563)
)

var _pilot: GliderPlayer
var _closed_fingers: Dictionary[int, Quaternion] = {}

@onready var _socket_link: RemoteTransform3D = $"../../../GliderBoard/MastSocket/RemoteTransform3D"
@onready var _pivot: Node3D = $"../../../SailPivot"
@onready var _left: Node3D = _pivot.get_node("Grip_L")
@onready var _right: Node3D = _pivot.get_node("Grip_R")
@onready var _left_hand := get_skeleton().find_bone(&"mixamorig_LeftHand")
@onready var _right_hand := get_skeleton().find_bone(&"mixamorig_RightHand")
@onready var _right_fore := get_skeleton().get_bone_parent(_right_hand)
@onready var _right_arm := get_skeleton().get_bone_parent(_right_fore)
@onready var _right_shoulder := get_skeleton().get_bone_parent(_right_arm)


func bind_pilot(pilot: GliderPlayer) -> void:
	_pilot = pilot
	var player := get_node("../../../../AnimationPlayer") as AnimationPlayer
	var riding := player.get_animation(&"Eve_Forward")
	var sk := get_skeleton()
	for bone in sk.get_bone_count():
		var bone_name := sk.get_bone_name(bone)
		if bone == _right_hand or not bone_name.begins_with("mixamorig_RightHand"):
			continue
		var path := NodePath("GliderRoot/Hero_Rig/Skeleton3D:" + bone_name)
		var track := riding.find_track(path, Animation.TYPE_ROTATION_3D)
		if track >= 0:
			_closed_fingers[bone] = riding.rotation_track_interpolate(track, 0.0)


func _process_modification_with_delta(_delta: float) -> void:
	# RemoteTransform normally flushes after the skeleton, particularly visible on takeoff.
	_socket_link.force_update_transform()
	var sk := get_skeleton()
	# Work in the shared GliderRoot space to avoid losing precision far from spawn.
	var rig := sk.get_parent() as Node3D
	var to_skeleton := (rig.transform * sk.transform).affine_inverse() * _pivot.transform
	var grip := to_skeleton * _right.position
	var motion := _pilot._rider_motion if _pilot and _pilot.is_piloted() and not _pilot.is_run_ended() else null
	_grip(sk, _left_hand, to_skeleton * _left.position, 1.0, to_skeleton.basis)
	if motion and motion.fingers_open > 0.0:
		_release_hand(sk, grip, to_skeleton.basis, motion)
	else:
		_grip(sk, _right_hand, grip, -1.0, to_skeleton.basis)


func _release_hand(sk: Skeleton3D, grip: Vector3, mast: Basis, motion: GliderPlayer.RiderMotion) -> void:
	var free := motion.arm_release
	# Peel off the moving bar through a bent elbow. Stop solving for
	# the grip before the twisting chest takes it out of the arm's reach.
	var peel := smoothstep(0.0, 0.39, free)
	if peel < 1.0:
		var shoulder := sk.get_bone_pose(_right_shoulder)
		_grip(sk, _right_hand, grip, -1.0, mast)
		sk.set_bone_pose(_right_shoulder, sk.get_bone_pose(_right_shoulder).interpolate_with(shoulder, peel))
	# Keep the elbow folded near the ribs as the body falls away.
	# The forearm leads the return to the bar.
	var swing := smoothstep(0.10, 1.0, free)
	_swing(sk, _right_arm, Vector3(50, 10, -24), Vector3(46, 6, 4), peel, swing)
	_swing(sk, _right_fore, Vector3(2, 5, -82), Vector3(0, 3, -93), peel, swing * (1.0 - 0.65 * motion.reaching))
	_swing(sk, _right_hand, Vector3(9, -33, 16), Vector3(10, -24, 8), peel, swing)
	for finger in _closed_fingers:
		var relaxed := sk.get_bone_rest(finger).basis.get_rotation_quaternion()
		var pose := sk.get_bone_pose_rotation(finger)
		sk.set_bone_pose_rotation(finger, pose.slerp(relaxed, 0.75 * motion.fingers_open))


func _swing(sk: Skeleton3D, bone: int, released: Vector3, tucked: Vector3, peel: float, swing: float) -> void:
	var target := Quaternion.from_euler(released.lerp(tucked, swing) * (PI / 180.0))
	sk.set_bone_pose_rotation(bone, sk.get_bone_pose_rotation(bone).slerp(target, peel))


func _grip(sk: Skeleton3D, hand_idx: int, grip: Vector3, side: float, mast: Basis) -> void:
	var hand := sk.get_bone_global_pose(hand_idx)
	var correction := grip - hand * PALM
	# Idle deliberately releases the right hand. Only its distance back from the
	# bar counts, since a hard steering blend can move a closed glove sideways.
	if side < 0.0:
		var release := smoothstep(0.14, 0.42, correction.dot(mast.z.normalized()))
		if release > 0.0 and _pilot != null and _pilot.is_piloted() and not _pilot.is_run_ended():
			var held := (mast * RIDING_WRIST).get_rotation_quaternion()
			hand.basis = Basis(hand.basis.get_rotation_quaternion().slerp(held, release))
			correction = grip - hand * PALM
			for finger in _closed_fingers:
				var pose := sk.get_bone_pose_rotation(finger)
				sk.set_bone_pose_rotation(finger, pose.slerp(_closed_fingers[finger], release))
		elif release >= 1.0:
			return
		else:
			correction *= 1.0 - release
	var target := hand.origin + correction
	var fore_idx := sk.get_bone_parent(hand_idx)
	var arm_idx := sk.get_bone_parent(fore_idx)
	var arm := sk.get_bone_global_pose(arm_idx)
	var fore := sk.get_bone_global_pose(fore_idx)
	var upper := fore.origin - arm.origin
	var lower := hand.origin - fore.origin
	var a := upper.length()
	var b := lower.length()

	# Rotate the clavicle at either end of the reach. The bar can come very
	# close to the lead shoulder when releasing boost in a banked glide.
	var distance := arm.origin.distance_to(target)
	var reach := clampf(distance, absf(a - b) + 0.035, a + b - 0.001)
	if distance != reach:
		var shoulder_idx := sk.get_bone_parent(arm_idx)
		var shoulder := sk.get_bone_global_pose(shoulder_idx)
		var clavicle := arm.origin - shoulder.origin
		var axis := shoulder.origin.direction_to(target)
		var d := shoulder.origin.distance_to(target)
		var span := clavicle.length()
		# Let the shoulder slide forward slightly at full extension in a
		# hard bank, keeping the upper arm and forearm at their rest lengths.
		var slide := clampf(d - span - a - b, 0.0, 0.025)
		shoulder.origin += axis * slide
		d -= slide
		var along := (d * d + span * span - reach * reach) / maxf(2.0 * d, 0.0001)
		along = clampf(along, -span, span)
		var offset := sqrt(maxf(0.0, clavicle.length_squared() - along * along))
		var rotated := axis * along + clavicle.slide(axis).normalized() * offset
		shoulder.basis = Basis(Quaternion(clavicle.normalized(), rotated.normalized())) * shoulder.basis
		sk.set_bone_global_pose(shoulder_idx, shoulder)
		arm.origin = shoulder.origin + rotated

	# Solve in the animated elbow plane. The forearm's local Z is the hinge axis,
	# which stays well-defined even when the two arm segments line up.
	var axis := arm.origin.direction_to(target)
	# The shoulder aims for a slightly bent elbow. Allow the final millimetre
	# of extension if sitting back on the heels takes up that slack.
	var d := clampf(arm.origin.distance_to(target), absf(a - b) + 0.001, a + b)
	var along := (d * d + a * a - b * b) / (2.0 * d)
	var bend := axis.cross(fore.basis.z).normalized() * side
	var elbow := arm.origin + axis * along + bend * sqrt(maxf(0.0, a * a - along * along))
	hand.origin = arm.origin + axis * d
	arm.basis = Basis(Quaternion(upper.normalized(), arm.origin.direction_to(elbow))) * arm.basis
	fore.basis = Basis(Quaternion(lower.normalized(), elbow.direction_to(hand.origin))) * fore.basis
	fore.origin = elbow
	sk.set_bone_global_pose(arm_idx, arm)
	sk.set_bone_global_pose(fore_idx, fore)
	# Restore the clip's wrist rotation so the glove rolls naturally around the bar.
	sk.set_bone_global_pose(hand_idx, hand)
