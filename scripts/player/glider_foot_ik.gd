class_name GliderFootIk
extends Node

## Enables scene-authored TwoBoneIK3D leg modifiers when feet should track board targets.

const LEG_IK_LEFT := NodePath("Model/GliderRoot/Hero_Rig/Skeleton3D/Left_LegIK")
const LEG_IK_RIGHT := NodePath("Model/GliderRoot/Hero_Rig/Skeleton3D/Right_LegIK")

@export var leg_ik_enabled := true

var _left_ik: TwoBoneIK3D
var _right_ik: TwoBoneIK3D
var _plant: BootPlant
var _leg_ik_active := false
var _configured := false


func _ready() -> void:
	call_deferred("_setup_leg_ik")


func _setup_leg_ik() -> void:
	var skin := get_parent()
	if skin == null:
		push_error("GliderFootIk: expected parent GliderSkin node")
		return
	_left_ik = skin.get_node_or_null(LEG_IK_LEFT) as TwoBoneIK3D
	_right_ik = skin.get_node_or_null(LEG_IK_RIGHT) as TwoBoneIK3D
	if _left_ik == null or _right_ik == null:
		push_error("GliderFootIk: missing Left_LegIK / Right_LegIK on hero skeleton")
		return
	var plant := BootPlant.new()
	plant.name = "BootPlant"
	_left_ik.get_parent().add_child(plant)
	plant.active = false
	_plant = plant
	_configured = true
	set_leg_ik_active(false)


func is_configured() -> bool:
	return _configured


func set_leg_ik_active(enabled: bool) -> void:
	if not _configured:
		return
	var on := enabled and leg_ik_enabled
	if on == _leg_ik_active:
		return
	_leg_ik_active = on
	_left_ik.active = on
	_right_ik.active = on
	_plant.active = on


func is_leg_ik_active() -> bool:
	return _leg_ik_active


func set_active_for_locomotion_move(enabled: bool) -> void:
	set_leg_ik_active(enabled)


func is_active_for_locomotion_move() -> bool:
	return is_leg_ik_active()


## TwoBoneIK places the ankles but leaves the feet free to rotate. Match the
## targets after both legs, preserving the rear toe bend set by RiderMotion.
class BootPlant extends SkeletonModifier3D:
	const LEFT_TOE := Quaternion(0.334532, -0.061288, 0.021832, 0.940136)
	const RIGHT_TOE := Quaternion(0.334285, 0.061287, -0.021834, 0.940224)

	@onready var _left: Node3D = $"../L_Foot"
	@onready var _right: Node3D = $"../R_Foot"
	@onready var _left_toe := get_skeleton().find_bone(&"mixamorig_LeftToeBase")
	@onready var _right_toe := get_skeleton().find_bone(&"mixamorig_RightToeBase")

	func _process_modification_with_delta(_delta: float) -> void:
		_plant_boot(_left_toe, _left.transform)
		_plant_boot(_right_toe, _right.transform)
		get_skeleton().set_bone_pose_rotation(_left_toe, LEFT_TOE)

	func _plant_boot(toe: int, target: Transform3D) -> void:
		var sk := get_skeleton()
		var ankle := sk.get_bone_parent(toe)
		var shin := sk.get_bone_parent(ankle)
		var calf := sk.get_bone_global_pose(shin)
		# The knee pole sets the bend, but a locked sole can still wind up the
		# ankle in a carve. Share the axial twist along the shin without moving
		# either joint or changing how much the knee bends.
		var neutral := target.basis * sk.get_bone_rest(ankle).basis.inverse()
		var delta := (calf.basis.inverse() * neutral).get_rotation_quaternion()
		var axis := sk.get_bone_pose_position(ankle).normalized()
		var twist := 2.0 * atan2(Vector3(delta.x, delta.y, delta.z).dot(axis), delta.w)
		calf.basis *= Basis(axis, wrapf(twist, -PI, PI) * 0.5)
		sk.set_bone_global_pose(shin, calf)
		# Native IK reads world transforms. Finish in skeleton space to remove
		# the last millimetres of rounding at distant towers.
		sk.set_bone_global_pose(ankle, target.orthonormalized())
