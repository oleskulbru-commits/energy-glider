extends SceneTree

const PlayerDamageFeedbackScript := preload("res://scripts/player/player_damage_feedback.gd")
const PlayerHealthScript := preload("res://scripts/player/player_health.gd")
const GliderPlayerScript := preload("res://scripts/player/glider_player.gd")
const GliderScene := preload("res://scenes/player/glider.tscn")
const RunRandom := preload("res://scripts/game/run_random.gd")

var _failed := false


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var rig_scene := FileAccess.get_file_as_string("res://scenes/player/player_rig.tscn")
	_fail_unless(
		rig_scene.find("PlayerDamageFeedback") != -1,
		"PlayerRig should include PlayerDamageFeedback"
	)
	var blast_source := FileAccess.get_file_as_string("res://scripts/enemies/drone_laser_blast.gd")
	_fail_unless(
		blast_source.find("_trigger_hit_hue") == -1,
		"Laser blast should rely on PlayerDamageFeedback instead of direct HUD hue"
	)
	var hud_source := FileAccess.get_file_as_string("res://scripts/ui/glider_hud.gd")
	_fail_unless(
		hud_source.find("play_damage_flash") != -1,
		"GliderHUD should expose play_damage_flash for damage feedback"
	)
	_fail_unless(
		is_equal_approx(PlayerDamageFeedbackScript.shake_strength_for(35), 0.85),
		"Heavy hits should use explosion-scale camera shake"
	)
	_fail_unless(
		PlayerDamageFeedbackScript.shake_strength_for(2) < PlayerDamageFeedbackScript.shake_strength_for(35),
		"Light hits should shake less than heavy hits"
	)

	var root_node := Node.new()
	root.add_child(root_node)
	var glider := GliderScene.instantiate() as GliderPlayerScript
	glider.freeze = true
	root_node.add_child(glider)
	glider.set_piloted(false)
	var health := PlayerHealthScript.new()
	health.name = "PlayerHealth"
	health.glider_path = ^"../Glider"
	var feedback := PlayerDamageFeedbackScript.new()
	feedback.health_path = NodePath("../PlayerHealth")
	root_node.add_child(health)
	root_node.add_child(feedback)
	await process_frame
	_fail_unless(_is_connected_to_feedback(health, feedback), "PlayerDamageFeedback should listen to damaged")

	var blood := feedback._blood
	var batch := blood.multimesh
	var sparks := feedback._sparks
	var skin := feedback._skin
	GameSettings.preferences["reduced"] = false
	_fail_unless(sparks.get_parent().name == &"GliderBoard", "Sparks should bank with the deck")
	_fail_unless(skin._damage_surfaces.size() == 3, "Wear should affect the board, suit and panel")
	for mat in skin._damage_surfaces:
		_fail_unless(mat.get_shader_parameter("damage_mask") is Texture2D, "Missing damage mask")
	health.invulnerable = true
	health.take_damage(15)
	health.invulnerable = false
	_fail_unless(not blood.visible and not blood.is_physics_processing(), "Blocked hits should not bleed")
	_fail_unless(not sparks.visible and not sparks.is_physics_processing(), "Blocked hits should not spark")
	_check_wear(feedback, 0.0)

	var combat_state := RunRandom.combat.state
	var loot_state := RunRandom.loot.state
	var skeleton := glider.get_node("Visual/GliderSkin/Model/GliderRoot/Hero_Rig/Skeleton3D") as Skeleton3D
	var torso := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_Spine1")).origin)
	glider.linear_velocity = Vector3(0, 0, 26)
	health.take_damage(2)
	var light_sparks := sparks.amount
	var first_seed := sparks.seed
	_fail_unless(sparks.visible and sparks.emitting and light_sparks > 0, "A hit should spark")
	_check_wear(feedback, 2.0 / 50.0)
	_fail_unless(blood.visible and blood.global_position.distance_to(torso) < 0.16,
		"A light hit should spray from the animated torso")
	var light_count := batch.visible_instance_count
	_fail_unless(light_count > 0 and light_count < batch.instance_count, "Light hit should use fewer drops")
	var start := blood.global_position
	blood._physics_process(0.05)
	health.take_damage(2)
	_fail_unless(sparks.seed == first_seed, "Rapid light hits should leave the first burst running")
	_fail_unless(blood.global_position.z > start.z and blood.global_position.z < start.z + 1.3,
		"Rapid contacts should let the first spray carry on behind the moving rider")

	glider.set("_state", GliderPlayerScript.State.GROUNDED)
	health.take_damage(PlayerDamageFeedbackScript.HEAVY_DAMAGE_THRESHOLD)
	_fail_unless(sparks.amount > light_sparks, "A heavy hit should interrupt a light burst")
	_check_wear(feedback, 14.0 / 50.0)
	_fail_unless(not glider.is_landing(), "Damage must not create a false touchdown")
	_fail_unless(blood.multimesh == batch and batch.visible_instance_count == batch.instance_count,
		"Heavy hit should immediately reuse the full spray")
	_fail_unless(RunRandom.combat.state == combat_state and RunRandom.loot.state == loot_state,
		"Player damage feedback changed gameplay rolls")
	# Both effects retire on physics ticks, even when the first render stalls.
	for tick in ceili(0.4 * Engine.physics_ticks_per_second):
		await physics_frame
	health.heal(5)
	_fail_unless(not blood.visible and not blood.is_physics_processing(), "Spray should retire and stay off on heal")
	_fail_unless(not sparks.visible and not sparks.is_physics_processing(), "Healing should not replay sparks")
	_check_wear(feedback, 9.0 / 50.0)
	var state := RunUpgradeState.new()
	root_node.add_child(state)
	state.max_health_bonus = 10
	health.add_bonus_health(10)
	_check_wear(feedback, 9.0 / 60.0)
	glider.set_piloted(true)
	health.take_damage(36)
	glider.clear_accumulated_sand()
	_check_wear(feedback, 0.75)
	sparks._physics_process(2.5)
	_fail_unless(not sparks.visible and not feedback.is_processing(), "Exactly 25% should be outside critical health")
	health.take_damage(1)
	sparks._physics_process(1.15)
	_fail_unless(sparks.visible and sparks.amount < light_sparks, "Critical damage should occasionally spit a few sparks")
	health.take_damage(1)
	_fail_unless(sparks.amount == light_sparks, "Low-health flickers should never mask a real hit")
	health.heal(2)
	sparks._physics_process(2.5)
	_fail_unless(not sparks.visible and not sparks.is_physics_processing(), "Recovering to 25% should stop flickers")
	GameSettings.preferences["reduced"] = true
	health.take_damage(2)
	_fail_unless(sparks.amount < light_sparks, "Reduced effects should thin hit sparks")
	sparks._physics_process(2.5)
	_fail_unless(not sparks.visible, "Reduced effects should suppress low-health flickers")
	skin._deposit(120.0)
	health.reset_full()
	_check_wear(feedback, 0.0)
	_fail_unless(skin._exposure > 0.0 and not sparks.is_physics_processing(), "Respawn should clear damage and preserve sand")
	await _check_hit_reaction(glider, health, skeleton)
	await _check_hit_directions(glider, health, skeleton)
	await _check_charger_reaction(glider, health, skeleton)
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(root_node)
	root_node.queue_free()
	await process_frame
	_fail_unless(await audio.wait_for_release(self), "Glider playback survived feedback teardown")
	if not _failed:
		print("Player damage feedback verification passed.")
	quit(int(_failed))


func _check_hit_reaction(glider: GliderPlayer, health: PlayerHealth, sk: Skeleton3D) -> void:
	# This frozen fixture has no input node. Step rider motion explicitly
	# and sample the final pose before Godot restores the animation tracks.
	glider.set_physics_process(false)
	glider.teleport_to(Vector3.ZERO, 0.0)
	var motion := glider._rider_motion
	var pivot := sk.get_node("../../SailPivot") as Node3D
	var hips := sk.find_bone(&"mixamorig_Hips")
	var hip_heights: Array[float] = []
	var samples: Array[Vector2] = []
	var sample := func() -> void:
		var pose := (sk.get_parent() as Node3D).transform * sk.transform
		hip_heights.append((pose * sk.get_bone_global_pose(hips).origin).y)
		var gaps := Vector2.ZERO
		for i in 2:
			var bone := sk.find_bone(&"mixamorig_LeftHand" if i == 0 else &"mixamorig_RightHand")
			var palm := pose * sk.get_bone_global_pose(bone) * Vector3(0.0, 0.080, 0.032)
			var grip := pivot.get_node("Grip_L" if i == 0 else "Grip_R") as Node3D
			gaps[i] = palm.distance_to(pivot.transform * grip.position)
		samples.append(gaps)
	sk.skeleton_updated.connect(sample)
	health.take_damage(10) # Reduced motion is still on.
	motion.step(0.016, 0.5)
	_fail_unless(motion.fingers_open == 0.0, "Reduced motion should keep both hands on the bar")
	GameSettings.preferences["reduced"] = false
	health.take_damage(12)
	for frame in 78:
		if frame == 30:
			health.take_damage(10) # A second blow must not reset the release.
		motion.step(1.0 / 60.0, 0.5)
		if frame == 41:
			_fail_unless(motion.arm_release > 0.5, "Eve should still be reaching back after 0.7 seconds")
		await process_frame
	sk.skeleton_updated.disconnect(sample)
	var farthest := 0.0
	for gap in samples:
		_fail_unless(gap.is_finite() and gap.x < 0.001, "The supporting hand slipped off the mast")
		farthest = maxf(farthest, gap.y)
	_fail_unless(hip_heights.front() - hip_heights.min() > 0.13, "A hard hit should sink the hips into a crouch")
	_fail_unless(farthest > 0.22 and farthest < 0.8, "The trailing hand should slip free with a compact movement")
	_fail_unless(samples.back().y < 0.001 and motion.fingers_open == 0.0,
		"The trailing hand should regrip and settle within 1.3 seconds")
	_fail_unless(not glider.is_landing(), "Hit reactions must leave the riding state intact")
	health.take_damage(5)
	for tick in 20:
		motion.step(1.0 / 60.0, 0.5)
	_fail_unless(motion.arm_release > 0.8, "A crawler strike should knock one hand loose")
	glider.reset_for_respawn()
	_fail_unless(motion.fingers_open == 0.0 and motion.arm_release == 0.0, "Respawn retained a stumble")


func _check_hit_directions(glider: GliderPlayer, health: PlayerHealth, sk: Skeleton3D) -> void:
	# Sample the actual rider in deck space. Use a westbound heading so
	# treating the incoming world vector as a local one would fail.
	var board := sk.get_node("../../GliderBoard") as Node3D
	var neck := sk.find_bone(&"mixamorig_Neck")
	var positions: Array[Vector3] = []
	var sample := func() -> void:
		var pose := (sk.get_parent() as Node3D).transform * sk.transform
		positions.append(board.transform.affine_inverse() * pose * sk.get_bone_global_pose(neck).origin)
	sk.skeleton_updated.connect(sample)
	for push: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		health.reset_full()
		glider.teleport_to(Vector3.ZERO, -PI / 2.0)
		await process_frame
		var start: Vector3 = positions.back()
		health.take_damage(12, push.rotated(Vector3.UP, glider.get_yaw()) * 4.0 + Vector3.UP)
		for tick in 22:
			glider._rider_motion.step(1.0 / 60.0, 0.5)
		await process_frame
		var shift: Vector3 = positions.back() - start
		_fail_unless(shift.dot(push) > 0.035, "Rider should move with the shove %s, got %s" % [push, shift])
	sk.skeleton_updated.disconnect(sample)


func _check_charger_reaction(glider: GliderPlayer, health: PlayerHealth, sk: Skeleton3D) -> void:
	# On a stationary board a charger and an ordinary hit of the same
	# strength should give the same lean and regrip, with both boots planted.
	var skin := glider.get_node("Visual/GliderSkin")
	# Both controllers can advance the tree manually, even while it is inactive.
	skin.get_node("GliderAnimController").set_process(false)
	skin.get_node("SailAnimController").set_process(false)
	skin.get_node("AnimationTree").active = false
	var player := skin.get_node("Model/AnimationPlayer") as AnimationPlayer
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play("Eve_Forward", 0.0)
	var board := sk.get_node("../../GliderBoard") as Node3D
	var pivot := sk.get_node("../../SailPivot") as Node3D
	var left := sk.find_bone(&"mixamorig_LeftFoot")
	var right := sk.find_bone(&"mixamorig_RightFoot")
	var lead := sk.find_bone(&"mixamorig_LeftHand")
	var free := sk.find_bone(&"mixamorig_RightHand")
	var neck := sk.find_bone(&"mixamorig_Neck")
	var samples: Array[Vector4] = []
	var sample := func() -> void:
		var pose := (sk.get_parent() as Node3D).transform * sk.transform
		var deck := board.transform.affine_inverse() * pose
		var front := deck * sk.get_bone_global_pose(left)
		var rear := deck * sk.get_bone_global_pose(right)
		_fail_unless(front.origin.distance_to(board.get_node("Foot_L").position) < 0.001
			and rear.origin.distance_to(board.get_node("Foot_R").position) < 0.001,
			"Both boots should stay on the deck during a hit")
		var support := pose * sk.get_bone_global_pose(lead) * Vector3(0, 0.080, 0.032)
		_fail_unless(support.distance_to(pivot.transform * pivot.get_node("Grip_L").position) < 0.001,
			"Supporting glove lost the moving bar")
		var palm := pose * sk.get_bone_global_pose(free) * Vector3(0, 0.080, 0.032)
		var gap := palm.distance_to(pivot.transform * pivot.get_node("Grip_R").position)
		var head := deck * sk.get_bone_global_pose(neck).origin
		samples.append(Vector4(head.x, head.y, head.z, gap))
	sk.skeleton_updated.connect(sample)
	for push: Vector3 in [Vector3.LEFT, Vector3.RIGHT]:
		var regular: Array[Vector4] = []
		for charger: bool in [false, true]:
			health.reset_full()
			glider.teleport_to(Vector3.ZERO, 0.0)
			player.seek(0.0, true)
			await process_frame
			health.take_damage(12, push, charger)
			for frame in 78:
				glider._update_visual_tilt(1.0 / 60.0)
				glider._rider_motion.step(1.0 / 60.0, 0.5)
				player.advance(1.0 / 60.0)
				await process_frame
				_fail_unless(absf(glider.get_deck_world_basis().x.y) < 0.001, "Hit added a deck dip")
				if charger:
					_fail_unless(regular[frame].distance_to(samples.back()) < 0.001,
						"Charger should use the regular directional reaction at frame %d" % frame)
				else:
					regular.append(samples.back())
			_fail_unless(samples.back().w < 0.001 and glider._rider_motion._hit_phase == 1.0,
				"Both hits should settle within 1.3 seconds")
	GameSettings.preferences["reduced"] = true
	glider.teleport_to(Vector3.ZERO, 0.0)
	glider.play_hit_reaction(1.0, Vector3.RIGHT, true)
	for tick in 20:
		glider._rider_motion.step(1.0 / 60.0, 0.5)
	player.seek(0.0, true)
	await process_frame
	_fail_unless(samples.back().w < 0.001 and glider._rider_motion.fingers_open == 0.0,
		"Reduced motion should keep the trailing hand on the bar for charger hits too")
	GameSettings.preferences["reduced"] = false
	sk.skeleton_updated.disconnect(sample)


func _check_wear(feedback: PlayerDamageFeedback, expected: float) -> void:
	for mat in feedback._skin._damage_surfaces:
		_fail_unless(is_equal_approx(mat.get_shader_parameter("damage"), expected),
			"Damage on each surface should match the fraction of health missing")


func _is_connected_to_feedback(health: PlayerHealth, feedback: Node) -> bool:
	for conn: Dictionary in health.damaged.get_connections():
		var callable: Callable = conn["callable"]
		if callable.get_object() == feedback:
			return true
	return false


func _fail_unless(condition: bool, message: String) -> void:
	if condition:
		return
	_failed = true
	push_error(message)
	quit(1)
