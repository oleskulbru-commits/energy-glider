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
	var anim_source := FileAccess.get_file_as_string("res://scripts/player/glider_anim_controller.gd")
	_fail_unless(
		anim_source.find("force_landing_reaction") != -1,
		"GliderAnimController should force landing on heavy hits"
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
	health.invulnerable = true
	health.take_damage(15)
	health.invulnerable = false
	_fail_unless(not blood.visible and not blood.is_physics_processing(), "Blocked hits should not bleed")

	var combat_state := RunRandom.combat.state
	var loot_state := RunRandom.loot.state
	var skeleton := glider.get_node("Visual/GliderSkin/Model/GliderRoot/Hero_Rig/Skeleton3D") as Skeleton3D
	var torso := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_Spine1")).origin)
	glider.linear_velocity = Vector3(0, 0, 26)
	health.take_damage(2)
	_fail_unless(blood.visible and blood.global_position.distance_to(torso) < 0.16,
		"A light hit should spray from the animated torso")
	var light_count := batch.visible_instance_count
	_fail_unless(light_count > 0 and light_count < batch.instance_count, "Light hit should use fewer drops")
	var start := blood.global_position
	blood._physics_process(0.05)
	health.take_damage(2)
	_fail_unless(blood.global_position.z > start.z and blood.global_position.z < start.z + 1.3,
		"Rapid contacts should let the first spray carry on behind the moving rider")

	glider.set("_state", GliderPlayerScript.State.GROUNDED)
	health.take_damage(PlayerDamageFeedbackScript.HEAVY_DAMAGE_THRESHOLD)
	_fail_unless(glider.is_landing(), "Heavy hit reaction should start landing stabilize timer")
	_fail_unless(blood.multimesh == batch and batch.visible_instance_count == batch.instance_count,
		"Heavy hit should immediately reuse the full spray")
	_fail_unless(RunRandom.combat.state == combat_state and RunRandom.loot.state == loot_state,
		"Player damage feedback changed gameplay rolls")
	await create_timer(0.4).timeout
	health.heal(5)
	_fail_unless(not blood.visible and not blood.is_physics_processing(), "Spray should retire and stay off on heal")
	root_node.queue_free()
	await process_frame
	if not _failed:
		print("Player damage feedback verification passed.")
	quit(int(_failed))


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
