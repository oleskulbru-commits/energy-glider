extends SceneTree

## Offline only. Rebuild after exporting the rig with
## godot --headless --script res://scripts/tools/bake_glider_boost.gd
const MODEL := "res://assets/3dmodels/player_models/Glider/The_Glider_Animated_Skin.glb"
const LIBRARY := "res://resources/anims/glider_skin_anim_library.res"
const SHOULDER := ^"GliderRoot/Hero_Rig/Skeleton3D:mixamorig_LeftShoulder"
const ARM := ^"GliderRoot/Hero_Rig/Skeleton3D:mixamorig_LeftArm"
const FOREARM := ^"GliderRoot/Hero_Rig/Skeleton3D:mixamorig_LeftForeArm"
const HAND := ^"GliderRoot/Hero_Rig/Skeleton3D:mixamorig_LeftHand"
const REACH := deg_to_rad(-30.0)
const ELBOW_TURN := deg_to_rad(55.0)


func _initialize() -> void:
	# Read the original rotations from the GLB so re-baking never adds the correction twice.
	var model := (load(MODEL) as PackedScene).instantiate()
	var player := model.get_node("AnimationPlayer") as AnimationPlayer
	var sk := model.get_node("GliderRoot/Hero_Rig/Skeleton3D") as Skeleton3D
	var library := load(LIBRARY) as AnimationLibrary
	for clip: StringName in [&"Eve_Forward_To_Boost", &"Eve_Boost"]:
		var entering := clip == &"Eve_Forward_To_Boost"
		if not _bake(player.get_animation(clip), library.get_animation(clip), sk, entering):
			push_error("Missing left arm tracks for " + clip)
			model.free()
			quit(1)
			return
	model.free()
	var err := ResourceSaver.save(library, LIBRARY)
	if err != OK:
		push_error("Could not save boost animation: " + error_string(err))
	quit(int(err != OK))


func _bake(source: Animation, clip: Animation, sk: Skeleton3D, entering: bool) -> bool:
	if source == null or clip == null:
		return false
	var arm := source.find_track(ARM, Animation.TYPE_ROTATION_3D)
	var fore := source.find_track(FOREARM, Animation.TYPE_ROTATION_3D)
	var hand := source.find_track(HAND, Animation.TYPE_ROTATION_3D)
	if arm < 0 or fore < 0 or hand < 0:
		return false
	var rest := sk.get_bone_rest(sk.find_bone(&"mixamorig_LeftShoulder")).basis.get_rotation_quaternion()
	var elbow := sk.get_bone_rest(sk.find_bone(&"mixamorig_LeftForeArm")).origin
	var wrist := sk.get_bone_rest(sk.find_bone(&"mixamorig_LeftHand")).origin
	var shoulder := clip.find_track(SHOULDER, Animation.TYPE_ROTATION_3D)
	if shoulder >= 0:
		clip.remove_track(shoulder)
	shoulder = clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(shoulder, SHOULDER)
	for path: NodePath in [ARM, HAND]:
		var track := clip.find_track(path, Animation.TYPE_ROTATION_3D)
		if track < 0:
			return false
		for i in clip.track_get_key_count(track):
			var time := clip.track_get_key_time(track, i)
			# The entry also plays backwards on release. Brace just before full tuck.
			var weight := smoothstep(0.03, 0.44, time) if entering else 1.0
			var reach := Quaternion(Vector3.UP, REACH * weight) * rest
			var upper := rest * source.rotation_track_interpolate(arm, time)
			var lower := upper * source.rotation_track_interpolate(fore, time)
			# Rotate the elbow plane about the shoulder-to-wrist line in chest space.
			# MastGrip uses this plane to bend the arm while following the moving bar.
			var axis := (upper * elbow + lower * wrist).normalized()
			var turn := Quaternion(axis, ELBOW_TURN * weight)
			if path == ARM:
				if entering or i == 0:
					clip.rotation_track_insert_key(shoulder, time, reach)
				clip.track_set_key_value(track, i, reach.inverse() * turn * upper)
			else:
				# Counter-rotate the wrist so the glove keeps its original grip.
				var glove := lower * source.rotation_track_interpolate(hand, time)
				clip.track_set_key_value(track, i, (turn * lower).inverse() * glove)
	return true
