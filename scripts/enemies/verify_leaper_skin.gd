extends SceneTree

const LeaperPillScene := preload("res://scenes/enemies/leaper_pill.tscn")
const TerrainManagerScript := preload("res://scripts/terrain/terrain_manager.gd")

var _ok := true

const REQUIRED_CLIPS := [
	&"Leaper_ClimbUp",
	&"Leaper_Start_Run",
	&"Leaper_Run",
	&"Leaper_StopRun",
	&"Leaper_Jump",
	&"Leaper_Air",
	&"Leaper_Landing",
	&"Leaper_StandUp",
]


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var terrain: TerrainManager = TerrainManagerScript.new()
	terrain.stream_chunks = false
	root.add_child(terrain)

	var pill: LeaperPill = LeaperPillScene.instantiate() as LeaperPill
	root.add_child(pill)

	var target := Node3D.new()
	root.add_child(target)
	# Keep the target outside charge range until the test has observed the run.
	target.global_position = Vector3(LeaperPill.LEAP_RANGE_MAX_M + 50.0, 0.0, 0.0)
	pill.configure(terrain, target)

	await process_frame
	await process_frame

	_fail_unless(pill.get_node_or_null("Visual") != null, "LeaperPill should keep Visual")
	_fail_unless(pill.get_node_or_null("Pill") == null, "LeaperPill should not spawn a capsule mesh")

	var anim := pill.get_node_or_null("Visual/LeaperAnimController") as LeaperAnimController
	_fail_unless(anim != null, "Missing LeaperAnimController")

	var tree := pill.get_node_or_null("Visual/AnimationTree") as AnimationTree
	_fail_unless(tree != null and tree.active, "Leaper AnimationTree should be active")

	var sm := tree.tree_root as AnimationNodeStateMachine
	_fail_unless(sm != null, "Leaper AnimationTree root should be a state machine")
	for state in [
		&"climb", &"start_run", &"run", &"stop_run", &"jump", &"air", &"land", &"stand_up"
	]:
		_fail_unless(sm.has_node(state), "State machine missing node %s" % state)

	_fail_unless(sm.has_transition(&"run", &"stop_run"), "run should travel to stop_run")
	_fail_unless(sm.has_transition(&"start_run", &"stop_run"), "start_run should travel to stop_run")
	_fail_unless(sm.has_transition(&"stop_run", &"jump"), "stop_run should travel to jump")
	_fail_unless(sm.has_transition(&"jump", &"air"), "jump should auto-advance to air")
	_fail_unless(sm.has_transition(&"air", &"land"), "air should travel to land")
	_fail_unless(sm.has_transition(&"land", &"stand_up"), "land should auto-advance to stand_up")
	_fail_unless(sm.has_transition(&"stand_up", &"run"), "stand_up should auto-advance to run")

	var player := pill.get_node_or_null("Visual/Model/AnimationPlayer") as AnimationPlayer
	_fail_unless(player != null, "Missing leaper AnimationPlayer")
	for clip in REQUIRED_CLIPS:
		_fail_unless(player.has_animation(String(clip)), "Missing clip %s" % clip)

	var mesh := pill.find_child("leaper_moidel", true, false) as MeshInstance3D
	_fail_unless(mesh != null, "Missing leaper skinned mesh")
	_fail_unless(mesh.skin != null, "Leaper mesh should have a Skin")

	var model := pill.get_node_or_null("Visual/Model") as Node3D
	_fail_unless(model != null, "Missing Visual/Model")
	var rig := pill.get_node(LeaperPill.LEAPER_RIG_PATH) as Node3D
	_fail_unless(
		rig.global_basis.get_scale().abs().is_equal_approx(Vector3.ONE * 1.15 * 0.75),
		"Leaper rig should be 75% of its original size after undoing armature shrink"
	)

	var air_streaks := pill.get_node_or_null("Visual/LeaperAirStreaks") as LeaperAirStreaks
	_fail_unless(air_streaks != null, "Leaper skin should include air streaks")
	_fail_unless(
		not air_streaks.visible and air_streaks.mesh.get_surface_count() == 0,
		"Leaper should spawn with no trail geometry"
	)

	var col := pill.get_node_or_null("CollisionShape3D") as CollisionShape3D
	_fail_unless(col != null and col.shape is CapsuleShape3D, "Leaper should keep a capsule hitbox")
	var capsule := col.shape as CapsuleShape3D
	_fail_unless(
		is_equal_approx(capsule.height, 0.9 * 0.75) and is_equal_approx(capsule.radius, 0.4 * 0.75),
		"Leaper capsule should shrink by the same 25% as the model"
	)
	_fail_unless(is_zero_approx(pill._collision_bottom_y), "Terrain snap should use the feet")

	if player.has_animation("Leaper_ClimbUp"):
		_fail_unless(anim.is_spawn_active(), "Spawn gate should stay active while ClimbUp plays")
		var waited := 0.0
		while waited < 5.0 and anim.is_spawn_active():
			await create_timer(0.1).timeout
			waited += 0.1
		_fail_unless(not anim.is_spawn_active(), "Spawn gate should unlock after ClimbUp finishes")
	else:
		_fail_unless(not anim.is_spawn_active(), "Spawn gate should unlock when ClimbUp is absent")

	if not _ok:
		return

	var playback := tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	_fail_unless(playback != null, "Missing state-machine playback")
	var after_spawn := StringName(playback.get_current_node())
	_fail_unless(
		after_spawn == &"start_run" or after_spawn == &"run",
		"Leaper should start run after climb (got %s)" % after_spawn
	)

	await _wait_for_state(playback, [&"run"], 1.0)
	_verify_torso_target(pill, &"run")
	anim.play_stop_run()
	var stop_node := await _wait_for_state(playback, [&"stop_run"], 0.6)
	_fail_unless(
		stop_node == &"stop_run",
		"play_stop_run should travel toward stop_run (got %s)" % stop_node
	)

	await create_timer(0.6).timeout
	_verify_torso_target(pill, &"stop_run")
	anim.play_leap(2.0)
	var leap_node := await _wait_for_state(playback, [&"jump", &"air"], 0.6)
	_fail_unless(
		leap_node == &"jump" or leap_node == &"air",
		"play_leap should travel to jump or air (got %s)" % leap_node
	)

	await create_timer(0.3).timeout
	_verify_torso_target(pill, &"jump")
	await _wait_for_state(playback, [&"air"], 1.0)
	await create_timer(0.25).timeout
	_verify_torso_target(pill, &"air")
	_verify_wake(pill, air_streaks)
	anim.play_land()
	await process_frame
	_fail_unless(anim.is_recover_active(), "play_land should hold recover until stand-up finishes")
	_fail_unless(
		anim.recover_duration() > LeaperPill.RECOVER_SEC,
		"Recover wait should cover land + stand-up clips"
	)
	await _wait_for_state(playback, [&"stand_up"], 0.6)
	_verify_torso_target(pill, &"stand_up")

	if not _ok:
		return
	print("Leaper skin / AnimationTree verification passed.")
	quit(0)


func _verify_torso_target(pill: LeaperPill, state: StringName) -> void:
	var tree := pill.get_node("Visual/AnimationTree") as AnimationTree
	var playback := tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	_fail_unless(playback.get_current_node() == state, "Expected pose %s" % state)
	var skeleton := pill.get_node("Visual/Model/Leaper_Rig/Skeleton3D") as Skeleton3D
	var chest := skeleton.get_bone_global_pose(skeleton.find_bone("spine.004")).origin
	var torso := skeleton.to_global(chest)
	var col := pill.get_node("CollisionShape3D") as CollisionShape3D
	var aim := WeaponTargeting.lock_point(pill, pill.global_position + Vector3.RIGHT * 30.0)
	_fail_unless(col.global_position.distance_to(torso) < 0.1, "%s hitbox missed the torso" % state)
	_fail_unless(aim.distance_to(torso) <= pill.hit_radius() + 0.01, "%s aim missed the torso" % state)
	_fail_unless(is_zero_approx(pill._collision_bottom_y), "Posing should not move the feet")


func _verify_wake(pill: LeaperPill, wake: LeaperAirStreaks) -> void:
	# Step a known path without having render frame rate determine the sample count.
	var step := 1.0 / 60.0
	pill.set_physics_process(false)
	pill.global_basis = Basis.looking_at(Vector3.RIGHT)
	pill.leap_state = LeaperPill.LeapState.LEAP
	for i in 15:
		pill.global_position += Vector3(1.5, 0.35 - 0.05 * i, 0.0)
		wake._physics_process(step)
	wake._process(step)
	_fail_unless(wake.visible and wake.mesh.get_surface_count() == 3, "Expected three airborne ribbons")
	var bounds := wake.global_transform * wake.get_aabb()
	_fail_unless(bounds.size.x > 10.0 and bounds.size.x < 16.0, "Wake should retain only recent motion")

	pill.global_position += Vector3(1.5, -0.4, 0.0)
	pill.leap_state = LeaperPill.LeapState.RECOVER
	wake._physics_process(step)
	wake._process(step)
	var landed := wake.global_transform * wake.get_aabb()
	_fail_unless(landed.end.x > bounds.end.x + 1.0, "Wake should reach the landing point")
	pill.global_position += Vector3.RIGHT * 3.0
	wake._physics_process(step)
	wake._process(step)
	var faded := wake.global_transform * wake.get_aabb()
	_fail_unless(
		wake.visible and is_equal_approx(faded.end.x, landed.end.x) and faded.size.x < landed.size.x,
		"The wake should fade in place after landing"
	)
	for _i in 12:
		wake._physics_process(step)
	wake._process(step)
	_fail_unless(not wake.visible and wake.mesh.get_surface_count() == 0, "Clear spent ribbons")


func _wait_for_state(
	playback: AnimationNodeStateMachinePlayback, names: Array, timeout_sec: float
) -> StringName:
	var waited := 0.0
	var current := StringName(playback.get_current_node())
	while waited < timeout_sec:
		for name in names:
			if current == name:
				return current
		await physics_frame
		waited += 1.0 / Engine.physics_ticks_per_second
		current = StringName(playback.get_current_node())
	return current


func _fail_unless(condition: bool, message: String) -> void:
	if condition:
		return
	_ok = false
	push_error(message)
	quit(1)
