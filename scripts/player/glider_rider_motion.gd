extends SkeletonModifier3D

## Physics drives the targets once per fixed tick. Pose changes are applied only
## to the rider, before the leg, mast grip and camera-look modifiers run.

# Scale sudden loads separately from the riding stance and airborne poses.
const JOLT_SCALE := 0.4

var _glider: GliderPlayer
var _sail: SailAnimController
var _last_velocity := Vector3.ZERO
var _last_pitch := 0.0
var _last_extension := 0.0
var _initialized := false
var _airborne := false
var _tuck_time := GliderAnimController.GLIDE_ENTRY_XFADE
var _air_tuck := 0.0
var _support_blend := 0.0
var _hips_shift := Vector3.ZERO
var _hips_speed := Vector3.ZERO
var _lean := Vector3.ZERO
var _lean_speed := Vector3.ZERO
var _brace := 0.0
var _head_level := Vector2.ZERO

@onready var _hips := get_skeleton().find_bone(&"mixamorig_Hips")
@onready var _spine := get_skeleton().find_bone(&"mixamorig_Spine")
@onready var _chest := get_skeleton().find_bone(&"mixamorig_Spine2")
@onready var _neck := get_skeleton().find_bone(&"mixamorig_Neck")
@onready var _left_shoulder := get_skeleton().find_bone(&"mixamorig_LeftShoulder")
@onready var _right_shoulder := get_skeleton().find_bone(&"mixamorig_RightShoulder")
@onready var _board: Node3D = $"../../../GliderBoard"
@onready var _left_mark: Node3D = _board.get_node("Foot_L")
@onready var _right_mark: Node3D = _board.get_node("Foot_R")
@onready var _left_foot: Node3D = $"../L_Foot"
@onready var _right_foot: Node3D = $"../R_Foot"
@onready var _left_ankle := get_skeleton().find_bone(&"mixamorig_LeftFoot")
@onready var _right_ankle := get_skeleton().find_bone(&"mixamorig_RightFoot")
@onready var _right_toe := get_skeleton().find_bone(&"mixamorig_RightToeBase")


func _init(glider: GliderPlayer) -> void:
	name = "RiderMotion"
	_glider = glider
	_sail = glider.get_node("Visual/GliderSkin/SailAnimController")
	glider.jumped.connect(_on_jumped)
	glider.landed.connect(_on_landed)


func reset() -> void:
	_initialized = false
	_tuck_time = GliderAnimController.GLIDE_ENTRY_XFADE
	_air_tuck = 0.0
	_support_blend = 0.0
	_hips_shift = Vector3.ZERO
	_hips_speed = Vector3.ZERO
	_lean = Vector3.ZERO
	_lean_speed = Vector3.ZERO
	_brace = 0.0
	_head_level = Vector2.ZERO


func _on_jumped() -> void:
	# Let the rear knee flex before the board banks. Coasting off a dune
	# still uses the slower glide entry.
	_tuck_time = 0.12


func _on_landed(approach: float) -> void:
	_tuck_time = GliderAnimController.GLIDE_ENTRY_XFADE
	# Impact changes the spring velocity once, leaving it free to rebound.
	var impact := smoothstep(1.0, 15.0, approach) * JOLT_SCALE
	_hips_speed.y -= 2.9 * impact
	# Load the downhill foot first when the board meets a slope at an angle.
	var deck := _glider.get_deck_world_basis()
	var slope := _glider.get_predictive_normal()
	_hips_speed.z -= 0.7 * impact * clampf(deck.z.dot(slope) * 2.0, -1.0, 1.0)
	_hips_speed.x -= 0.55 * impact * clampf(deck.x.dot(slope) * 2.0, -1.0, 1.0)
	_lean_speed.x += 1.8 * impact


func step(delta: float, clearance: float) -> void:
	var velocity := _glider.velocity
	var deck := _glider.get_deck_world_basis()
	var pitch := asin(clampf(deck.z.y, -1.0, 1.0))
	var bank := asin(clampf(deck.x.y, -1.0, 1.0))
	var extension := _sail.get_extension()
	var air := _glider.is_gliding()
	if not _initialized:
		_last_velocity = velocity
		_last_pitch = pitch
		_last_extension = extension
		_airborne = air
		_initialized = true

	# Differentiate in world space first so a constant-speed carve still produces load.
	var accel := (velocity - _last_velocity).rotated(Vector3.UP, -_glider.get_yaw()) / delta
	var pitch_rate := clampf((pitch - _last_pitch) / delta, -1.5, 1.5) * JOLT_SCALE
	var sail_pull := clampf((extension - _last_extension) / delta, 0.0, 1.0)
	var pace := smoothstep(0.5, 23.0, _glider.get_horizontal_speed())
	var turn := clampf(_glider.get_yaw_velocity() * pace, -1.0, 1.0)
	var lateral := clampf(accel.x / 22.0, -1.0, 1.0) * JOLT_SCALE
	var surge := clampf(accel.z / 24.0, -1.0, 1.0) * JOLT_SCALE
	var vertical := 0.0
	if air:
		# Extend over the lip, then tuck just before contact on descent.
		var fall := maxf(-velocity.y, 0.0)
		var landing := 1.0 - smoothstep(1.1, 1.5 + fall * 0.35, clearance)
		vertical = 0.028 - 0.062 * landing * smoothstep(0.0, 4.0, fall)
	elif not _airborne:
		vertical = -0.047 * clampf(accel.y / 26.0, -1.0, 1.0) * pace * JOLT_SCALE
	_last_velocity = velocity
	_last_pitch = pitch
	_last_extension = extension
	_airborne = air
	var stance_time := _tuck_time if air else GliderAnimController.TOUCHDOWN_XFADE
	_air_tuck = move_toward(_air_tuck, 1.0 if air else 0.0, delta / stance_time)
	# Keep the knee constraint soft and the torso upright through the crouch.
	# The hips can still cross the knee limit as she stands up into a turn.
	if air or _glider.is_landing():
		_support_blend = maxf(_support_blend, _air_tuck)
	else:
		_support_blend = move_toward(_support_blend, 0.0, delta / GliderAnimController.LANDING_LOCO_XFADE)

	# The pelvis reacts first. The chest trails during reversals. Deck +Z is the nose.
	var shift := Vector3(0.048 * turn - 0.018 * lateral, vertical, -0.030 * surge)
	var tilt := Vector3(
		-0.108 * surge + 0.053 * sail_pull + 0.039 * pitch_rate,
		0.122 * turn + 0.028 * extension * pace,
		-0.087 * turn + 0.057 * lateral
	)
	if air:
		tilt.x += 0.22 * pitch
		tilt.z -= 0.12 * bank
	# Implicit damped springs, in metres and radians respectively.
	_hips_speed = _spring(_hips_shift, _hips_speed, shift, 16.0, 0.70, delta)
	_hips_shift += _hips_speed * delta
	_lean_speed = _spring(_lean, _lean_speed, tilt, 11.0, 0.78, delta)
	_lean += _lean_speed * delta
	_brace = lerpf(_brace, 0.065 * sail_pull + 0.035 * extension * pace, 1.0 - exp(-10.0 * delta))
	_head_level = _head_level.lerp(Vector2(pitch, -bank).limit_length(0.5) * 0.33, 1.0 - exp(-9.0 * delta))


static func _spring(pos: Vector3, speed: Vector3, target: Vector3, frequency: float, damping: float, dt: float) -> Vector3:
	var h := frequency * dt
	return (speed + (target - pos) * frequency * h) / (1.0 + 2.0 * damping * h + h * h)


func _process_modification_with_delta(_delta: float) -> void:
	if not _glider.is_piloted() or _glider.is_run_ended():
		return
	var sk := get_skeleton()
	var rig := sk.get_parent() as Node3D
	# Both branches share GliderRoot. Resolve the deck markers before the leg
	# solvers without a delayed or world-space transform round trip.
	var to_rider := (rig.transform * sk.transform).affine_inverse()
	var deck := to_rider * _board.transform
	_left_foot.transform = deck * _left_mark.transform
	_right_foot.transform = deck * _right_mark.transform
	# Eve_Forward_To_Boost rolls the rear boot onto its ball. Follow the
	# animated joint through crossfades so Eve_Boost owns the full crouch.
	var weight := 1.0 - _rear_heel_lift(sk)
	if weight == 0.0:
		return
	var axes := to_rider.basis.orthonormalized()
	var hips := sk.get_bone_global_pose(_hips)
	hips.origin += axes * _hips_shift * weight
	# A tilted pelvis loads the downhill knee more heavily.
	var roll := -0.09 * _hips_shift.x / 0.05 * weight
	hips.basis = Basis(axes.z, roll) * hips.basis
	sk.set_bone_global_pose(_hips, hips)
	var board_axes := deck.basis.orthonormalized()
	var fold := _balance_over_boots(sk, board_axes, weight)
	# On near-straight legs, bring the pelvis inside each ankle's reach.
	_fit_leg(sk, _left_ankle, _left_foot.position)
	_fit_leg(sk, _right_ankle, _right_foot.position)
	var bend := axes * (_lean * weight - Vector3(0.0, 0.0, roll))
	_turn(sk, _spine, bend * 0.55)
	_turn(sk, _chest, bend * 0.45)
	_turn(sk, _left_shoulder, axes.y * (-_brace - _lean.y * 0.25) * weight)
	_turn(sk, _right_shoulder, axes.y * (_brace - _lean.y * 0.25) * weight)
	var level := axes * Vector3(_head_level.x - _lean.x * 0.55, 0.0, _head_level.y - _lean.z * 0.55)
	_turn(sk, _neck, level * weight - board_axes.z * fold * 0.65)


func _rear_heel_lift(sk: Skeleton3D) -> float:
	const FLAT := GliderFootIk.BootPlant.RIGHT_TOE
	var bend := sk.get_bone_pose_rotation(_right_toe)
	var curl := FLAT.angle_to(bend)
	# Ignore small variations in the flat-footed locomotion clips.
	if curl <= deg_to_rad(3.0):
		sk.set_bone_pose_rotation(_right_toe, FLAT)
		return 0.0
	bend = FLAT.slerp(bend, smoothstep(deg_to_rad(3.0), deg_to_rad(9.0), curl))
	sk.set_bone_pose_rotation(_right_toe, bend)
	# Pivot the ankle target about the planted toe joint. Its contact
	# position and orientation on the deck stay fixed while the heel lifts.
	var toe_offset := sk.get_bone_pose_position(_right_toe)
	var contact := _right_foot.transform * toe_offset
	_right_foot.basis *= Basis(FLAT * bend.inverse())
	_right_foot.position = contact - _right_foot.basis * toe_offset
	# The authored loop bends this joint 49.6 degrees from Eve_Forward.
	return smoothstep(deg_to_rad(3.0), deg_to_rad(49.0), curl)


static func _support_shift(distance: float, margin: float) -> float:
	# Ease into the leg constraint. A hard stop flips hip velocity in one
	# frame as the rotating board comes back under the rider after a jump.
	if absf(distance) >= margin:
		return maxf(0.0, distance)
	var t := (distance + margin) / (2.0 * margin)
	return margin * t * t


func _balance_over_boots(sk: Skeleton3D, deck: Basis, weight: float) -> float:
	# Let the rear knee bend farther in flight so the hips stay under the
	# chest. Ease the support change across takeoff and touchdown.
	var tuck := smoothstep(0.0, 1.0, _air_tuck)
	var support := smoothstep(0.0, 1.0, _support_blend)
	var shin_lean := lerpf(deg_to_rad(37.0), deg_to_rad(48.0), tuck)
	var torso_lever := lerpf(0.29, 0.60, support)
	var margin := 0.10 * support
	var shin := sk.get_bone_parent(_right_ankle)
	var thigh := sk.get_bone_parent(shin)
	var shin_length := sk.get_bone_pose_position(_right_ankle).length()
	var thigh_length := sk.get_bone_pose_position(shin).length()
	var offset := deck.transposed() * (sk.get_bone_global_pose(thigh).origin - _right_foot.position)
	# +Z runs along the board, +X away from the mast. Keep the rear hip
	# inside the stance, then solve for the thigh's remaining reach in X.
	var forward := _support_shift(0.16 - offset.z, margin)
	offset.z += forward
	var height := maxf(0.0, offset.y - shin_length * cos(shin_lean))
	var depth := sqrt(maxf(0.0, thigh_length * thigh_length - height * height - offset.z * offset.z))
	var back := _support_shift(depth - shin_length * sin(shin_lean) - offset.x, margin)
	if forward == 0.0 and back == 0.0:
		return 0.0
	var hips := sk.get_bone_global_pose(_hips)
	hips.origin += deck * Vector3(back, 0.0, forward) * weight
	var fold := atan2(back, torso_lever) * weight
	hips.basis = Basis(deck.z, fold) * hips.basis
	sk.set_bone_global_pose(_hips, hips)
	return fold


func _fit_leg(sk: Skeleton3D, ankle: int, target: Vector3) -> void:
	var shin := sk.get_bone_parent(ankle)
	var thigh := sk.get_bone_parent(shin)
	var origin := sk.get_bone_global_pose(thigh).origin
	var to_boot := target - origin
	var reach := sk.get_bone_pose_position(shin).length() + sk.get_bone_pose_position(ankle).length() - 0.003
	if to_boot.length() > reach:
		var hips := sk.get_bone_global_pose(_hips)
		hips.origin += to_boot - to_boot.limit_length(reach)
		sk.set_bone_global_pose(_hips, hips)


func _turn(sk: Skeleton3D, bone: int, rotation: Vector3) -> void:
	var angle := rotation.length()
	if angle < 0.00001:
		return
	var pose := sk.get_bone_global_pose(bone)
	pose.basis = Basis(rotation / angle, angle) * pose.basis
	sk.set_bone_global_pose(bone, pose)
