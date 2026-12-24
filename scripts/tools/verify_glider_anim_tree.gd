extends SceneTree

const PLAYER_RIG := "res://scenes/player/player_rig.tscn"
const GliderAnimTreeSchemaScript = preload("res://scripts/tools/glider_anim_tree_schema.gd")


func _initialize() -> void:
	var scene: PackedScene = load(PLAYER_RIG)
	var rig: Node = scene.instantiate()
	# Keep real-time audio playback out of the animation-only test.
	rig.get_node("Glider/HoverboardAudio").free()
	root.add_child(rig)
	await process_frame
	await process_frame

	var skin: Node = rig.get_node("Glider/Visual/GliderSkin")
	var tree: AnimationTree = skin.get_node("AnimationTree") as AnimationTree
	if tree == null:
		push_error("AnimationTree missing on GliderSkin")
		quit(1)
		return
	if not tree.active:
		tree.active = true
	await process_frame

	var errors := GliderAnimTreeSchemaScript.validate(tree)
	for msg in errors:
		push_error(msg)
	if not errors.is_empty():
		quit(1)
		return

	var root_bt := tree.tree_root as AnimationNodeBlendTree
	var body := root_bt.get_node(&"body") as AnimationNodeStateMachine
	var boost := body.get_node(&"boost") as AnimationNodeStateMachine
	if not boost.has_transition(&"loop", &"exit"):
		push_error("Boost nested missing loop -> exit transition")
		quit(1)
		return
	if body.has_transition(&"landing", &"jump"):
		push_error("Body must not allow landing -> jump")
		quit(1)
		return
	for i in body.get_transition_count():
		var source := body.get_transition_from(i)
		if body.get_transition_to(i) != &"jump" or source == &"jump_charge":
			continue
		var transition := body.get_transition(i)
		var curve := transition.xfade_curve
		# The old curve reached 92% in 12 ms despite having a 100 ms duration.
		if not is_equal_approx(transition.xfade_time, 0.1) or (
			curve != null and (curve.sample_baked(0.25) > 0.35 or curve.sample_baked(0.75) < 0.65)
		):
			push_error("Expected a smooth 100 ms takeoff blend from %s" % source)
			quit(1)
			return

	var controller := skin.get_node("GliderAnimController") as GliderAnimController
	var hero := skin.get_node("Model/GliderRoot/Hero_Rig/Skeleton3D") as Skeleton3D
	var error := _verify_body_poses(tree, controller, hero)
	Input.action_release("move_forward")
	if not error.is_empty():
		push_error(error)
		quit(1)
		return

	print("verify_glider_anim_tree: OK")
	quit(0)


func _verify_body_poses(tree: AnimationTree, controller: GliderAnimController, hero: Skeleton3D) -> String:
	var body := tree.get("parameters/body/playback") as AnimationNodeStateMachinePlayback
	var loco := tree.get("parameters/body/locomotion/playback") as AnimationNodeStateMachinePlayback
	var arm := hero.find_bone("mixamorig_LeftArm")
	if arm < 0:
		return "Missing hero left arm"
	var rest := hero.get_bone_rest(arm).basis.get_rotation_quaternion()
	var previous := hero.get_bone_pose_rotation(arm)

	# Step animation alone at 60 Hz so coasting physics cannot change the stop time.
	# Resume forward partway through the fade to idle.
	Input.action_press("move_forward")
	var restart := -1
	for frame in 240:
		if frame == 80:
			Input.action_release("move_forward")
		if frame == restart:
			Input.action_press("move_forward")
		controller._process(1.0 / 60.0)
		var pose := hero.get_bone_pose_rotation(arm)
		if pose.angle_to(rest) < deg_to_rad(10.0) or pose.angle_to(previous) > deg_to_rad(30.0):
			return "Hero pose discontinuity at frame %d (body=%s loco=%s)" % [
				frame, body.get_current_node(), loco.get_current_node()
			]
		previous = pose
		if frame > 80 and restart < 0 and body.get_current_node() == &"grounded":
			restart = frame + 10
		if restart >= 0 and frame == restart + 10:
			if body.get_current_node() != &"locomotion" or loco.get_current_node() != &"enter":
				return "Restarting forward during idle fade should play the enter clip"
			break
	if restart < 0 or restart + 10 >= 240:
		return "Did not complete stop and restart"

	# A root reset can also occur during an interrupted boost or brake.
	for state in [&"locomotion", &"boost", &"brake"]:
		var child := tree.get("parameters/body/%s/playback" % state) as AnimationNodeStateMachinePlayback
		body.start(state)
		child.start(&"Start")
		tree.advance(1.0 / 60.0)
		if hero.get_bone_pose_rotation(arm).angle_to(rest) < deg_to_rad(10.0):
			return "Hero returned to the rest pose on %s entry" % state
	return ""
