extends SceneTree

const SKIN := preload("res://scenes/player/the_glider_skin.tscn")
const RIDING := [
	"Eve_Forward", "Eve_Turn_Left", "Eve_Turn_Right", "Eve_Forward_To_Boost",
	"Eve_Boost", "Eve_Jump", "Eve_Glide", "Eve_Land",
]
const PALM := Vector3(0.0, 0.080, 0.032)

var _skeleton: Skeleton3D
var _mast: Node3D
var _left: Vector3
var _right: Vector3
var _samples := 0
var _worst_gap := 0.0
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var skin := SKIN.instantiate() as Node3D
	skin.position = Vector3(-11500, 150, 975)
	skin.rotation = Vector3(0.1, 2.6, -0.3)
	root.add_child(skin)
	await process_frame
	await process_frame
	var model := skin.get_node("Model")
	_skeleton = model.get_node("GliderRoot/Hero_Rig/Skeleton3D")
	_mast = model.get_node("GliderRoot/SailPivot/MastBase")
	_skeleton.skeleton_updated.connect(_sample)

	# Let the normal controllers prepare the clips, then step through them deterministically.
	skin.get_node("AnimationTree").active = false
	var player := model.get_node("AnimationPlayer") as AnimationPlayer
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip in ["Eve_Idle", "Eve_Idle_To_Forward"] + RIDING:
		player.play(clip, 0.0)
		for frame in 41:
			player.seek(player.get_animation(clip).length * frame / 40.0, true)
			await process_frame
			_check(clip, clip != "Eve_Idle" and (clip != "Eve_Idle_To_Forward" or frame >= 20))

	# Even the middle of an abrupt reversal must stay on the bar.
	for clip in ["Eve_Turn_Left", "Eve_Turn_Right", "Eve_Boost", "Eve_Jump", "Eve_Glide", "Eve_Land"]:
		player.play(clip, 0.32)
		for frame in 24:
			player.advance(1.0 / 60.0)
			await process_frame
			_check("blend to " + clip, true)
	if _samples == 0:
		push_error("No rider poses were evaluated")
		_failed = true
	if not _failed:
		print("Mast grip verified. Maximum palm drift %.3f mm." % (_worst_gap * 1000.0))
	quit(1 if _failed else 0)


func _sample() -> void:
	# Godot restores the unmodified animation after skeleton_updated.
	var rig := _skeleton.get_parent() as Node3D
	var pose := rig.transform * _skeleton.transform
	_left = pose * _skeleton.get_bone_global_pose(_skeleton.find_bone(&"mixamorig_LeftHand")) * PALM
	_right = pose * _skeleton.get_bone_global_pose(_skeleton.find_bone(&"mixamorig_RightHand")) * PALM
	_samples += 1


func _check(clip: String, both: bool) -> void:
	if _failed:
		return
	# Check the actual bar after deferred socket updates, independently of the IK targets.
	var pivot := _mast.get_parent() as Node3D
	var bar := pivot.transform * _mast.transform
	var left_gap := _left.distance_to(bar * Vector3(0.102, 1.1067, -0.113))
	var right_gap := _right.distance_to(bar * Vector3(-0.238, 1.1067, -0.112))
	_worst_gap = maxf(_worst_gap, maxf(left_gap, right_gap) if both else left_gap)
	if not _left.is_finite() or not _right.is_finite() or _worst_gap > 0.001:
		push_error("%s lost the bar (left %.2f mm, right %.2f mm)" % [clip, left_gap * 1000, right_gap * 1000])
		_failed = true
	if clip == "Eve_Idle" and right_gap < 0.25:
		push_error("Idle must leave the right hand free")
		_failed = true
