extends SceneTree

## Re-key Eve_Jump in the externalized library. Preserve the finger, foot, sail
## deployment and other imported tracks. Rebuild after re-exporting the rig with
## godot --headless --script res://scripts/tools/bake_glider_jump.gd
const LIBRARY := "res://resources/anims/glider_skin_anim_library.res"
const BOARD := ^"GliderRoot/GliderBoard"
const SPINE := ^"GliderRoot/Hero_Rig/Skeleton3D:mixamorig_Spine"
const MAST := ^"GliderRoot/SailPivot"
const HIPS := ^"GliderRoot/Hero_Rig/Skeleton3D:mixamorig_Hips"

# Local metres and Godot YXZ rotations in degrees, every two source frames.
# Load the knees, lead with the nose, then draw the deck up under the rider.
# The last keys carry the pose into Eve_Glide, even on a long crossfade.
const DECK_POSITION := [
	Vector3(0.0094, 0.285, -0.433), Vector3(0.009, 0.285, -0.433),
	Vector3(0.003, 0.289, -0.439), Vector3(-0.010, 0.299, -0.453),
	Vector3(-0.024, 0.313, -0.464), Vector3(-0.031, 0.335, -0.469),
	Vector3(-0.028, 0.352, -0.465), Vector3(-0.017, 0.345, -0.456),
	Vector3(-0.004, 0.322, -0.445), Vector3(0.006, 0.297, -0.436),
	Vector3(0.0094, 0.288, -0.433),
]
const DECK_ROTATION := [
	Vector3(1, 0, 0), Vector3(-0.5, -0.1, 0.8),
	Vector3(-7, -1.3, 4.5), Vector3(-15, -4.4, 12),
	Vector3(-18, -7.4, 19), Vector3(-16, -8, 21),
	Vector3(-11.5, -6, 18), Vector3(-6.5, -3.5, 12),
	Vector3(-2.5, -1.4, 5.5), Vector3(0.2, -0.3, 1.5),
	Vector3(1, 0, 0),
]
const HIP_POSITION := [
	Vector3(0.251, 0.663, -0.195), Vector3(0.240, 0.661, -0.200),
	Vector3(0.207, 0.733, -0.222), Vector3(0.165, 0.830, -0.251),
	Vector3(0.127, 0.858, -0.273), Vector3(0.104, 0.822, -0.284),
	Vector3(0.096, 0.758, -0.289), Vector3(0.091, 0.702, -0.292),
	Vector3(0.082, 0.680, -0.290), Vector3(0.074, 0.682, -0.289),
	Vector3(0.0714, 0.689, -0.288),
]
const HIP_ROTATION := [
	Vector3(-11, -41.4, 5.2), Vector3(-9, -40, 5),
	Vector3(-12, -40, 4.5), Vector3(-17, -41, 4.5),
	Vector3(-20, -43, 5), Vector3(-19, -44, 5.4),
	Vector3(-16, -44, 5.7), Vector3(-13, -43, 5.7),
	Vector3(-11, -42, 5.5), Vector3(-10.5, -41.5, 5.3),
	Vector3(-10.8, -41.45, 5.24),
]
# Let the ribs follow the push and fold slightly as the deck comes up.
# This track was held at a single angle throughout the imported jump.
const SPINE_ROTATION := [
	Vector3(0, 0.47, -0.95), Vector3(2.6, 0.3, -1.7),
	Vector3(1.2, 0, -1.2), Vector3(-2.8, 0.6, -0.3),
	Vector3(-4.6, 1.6, 0.6), Vector3(-3.7, 2, 0.2),
	Vector3(-0.9, 1.3, -0.3), Vector3(0.5, 0.6, -1.4),
	Vector3(-1.0, 0.25, -1.6), Vector3(-2.8, 0.42, -1.1),
	Vector3(-3.15, 0.47, -0.95),
]
# Keep the bar forward and slightly to the rider's right as the deck comes up.
# Pulling it against the chest forces the gripping forearm through the jacket.
const MAST_ROTATION := [
	Vector3(-15.8, -37.4, 11.8), Vector3(-16.5, -37, 12),
	Vector3(-20, -38, 12), Vector3(-25, -40, 12),
	Vector3(-26.8, -42, 11), Vector3(-26.5, -43, 13),
	Vector3(-24.7, -44, 15), Vector3(-21.2, -44, 17),
	Vector3(-17.8, -43.5, 17), Vector3(-17, -42.7, 15),
	Vector3(-17, -42, 14.5),
]


func _initialize() -> void:
	var library := load(LIBRARY) as AnimationLibrary
	if library == null or not library.has_animation(&"Eve_Jump"):
		push_error("Missing Eve_Jump in " + LIBRARY)
		quit(1)
		return
	var clip := library.get_animation(&"Eve_Jump")
	if not (
		_key_track(clip, BOARD, Animation.TYPE_POSITION_3D, DECK_POSITION)
		and _key_track(clip, BOARD, Animation.TYPE_ROTATION_3D, DECK_ROTATION)
		and _key_track(clip, HIPS, Animation.TYPE_POSITION_3D, HIP_POSITION)
		and _key_track(clip, HIPS, Animation.TYPE_ROTATION_3D, HIP_ROTATION)
		and _key_track(clip, SPINE, Animation.TYPE_ROTATION_3D, SPINE_ROTATION)
		and _key_track(clip, MAST, Animation.TYPE_ROTATION_3D, MAST_ROTATION)
		and _key_arms(clip, library)
	):
		quit(1)
		return
	var err := ResourceSaver.save(library, LIBRARY)
	if err != OK:
		push_error("Could not save jump animation: " + error_string(err))
	quit(int(err != OK))


func _key_arms(clip: Animation, library: AnimationLibrary) -> bool:
	if not library.has_animation(&"Eve_Forward") or not library.has_animation(&"Eve_Glide"):
		push_error("Missing riding or gliding pose for the jump")
		return false
	var ride := library.get_animation(&"Eve_Forward")
	var glide := library.get_animation(&"Eve_Glide")
	# MastGrip follows the bar using the animated elbow plane and wrist angle.
	# Ease between the two braced poses and settle before the glide crossfade.
	for side in ["Right", "Left"]:
		for bone in ["Arm", "ForeArm", "Hand"]:
			var path := NodePath("GliderRoot/Hero_Rig/Skeleton3D:mixamorig_" + side + bone)
			var track := clip.find_track(path, Animation.TYPE_ROTATION_3D)
			var first := ride.find_track(path, Animation.TYPE_ROTATION_3D)
			var last := glide.find_track(path, Animation.TYPE_ROTATION_3D)
			if track < 0 or first < 0 or last < 0 or clip.track_get_key_count(track) < 2:
				push_error("Missing arm keys for " + str(path))
				return false
			var start := ride.rotation_track_interpolate(first, 0.0)
			var finish := glide.rotation_track_interpolate(last, 0.0)
			for i in clip.track_get_key_count(track):
				var t := clip.track_get_key_time(track, i) / clip.length
				clip.track_set_key_value(track, i, start.slerp(finish, smoothstep(0.0, 0.88, t)))
	return true


func _key_track(clip: Animation, path: NodePath, type: Animation.TrackType, keys: Array) -> bool:
	var index := clip.find_track(path, type)
	if index < 0:
		push_error("Missing jump track " + str(path))
		return false
	while clip.track_get_key_count(index) > 0:
		clip.track_remove_key(index, clip.track_get_key_count(index) - 1)
	clip.track_set_interpolation_type(index, Animation.INTERPOLATION_CUBIC)
	clip.track_set_interpolation_loop_wrap(index, false)
	for i in keys.size():
		var time := clip.length * i / (keys.size() - 1)
		var value: Vector3 = keys[i]
		if type == Animation.TYPE_ROTATION_3D:
			clip.rotation_track_insert_key(index, time, Quaternion.from_euler(value * (PI / 180.0)))
		else:
			clip.position_track_insert_key(index, time, value)
	return true
