extends SceneTree

const EonDirectorScript = preload("res://scripts/game/eon_director.gd")
const DayNightCycleScript = preload("res://scripts/world/day_night_cycle.gd")
const Transfer := preload("res://scripts/vfx/eon_transfer.gd")
var _failed := false


class HomePeak extends TerrainManager:
	func sample_height(world_x: float, world_z: float) -> float:
		return -Vector2(world_x, world_z).distance_to(run_origin)


func _init() -> void:
	call_deferred("_run_tests")


func _fail_unless(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failed = true


func _run_tests() -> void:
	_verify_home_tower_clearance()
	_verify_pickup_model()
	_verify_transfer()
	_verify_integrity_loss()
	_verify_try_again_gate()
	_verify_difficulty_bonus()
	_verify_scaled_stat()
	_verify_day_night_difficulty()
	_verify_objective_text()
	_verify_pickup_blocked_while_dead()
	_verify_integrity_loss_requires_pickup()
	_verify_sticky_integrity_after_first_collect()
	_verify_eon_tracker_always_while_awaiting()
	_verify_retry_pickup_heal()
	if not _failed:
		print("E.O.N verification passed.")
	quit(int(_failed))


func _verify_pickup_model() -> void:
	var director := EonDirectorScript.new()
	root.add_child(director)
	director.integrity = 66
	director._spawn_eon_at_ground(Vector3.ZERO)
	var pickup := director._eon
	var body := pickup.get_node("Visual/Body") as MeshInstance3D
	var far := pickup.get_node("Visual/FarBody") as MeshInstance3D
	_fail_unless(body.get_node(body.visibility_parent) == far and far.visibility_range_begin > 0.0,
		"The distant E.O.N. should replace the detailed mesh")
	_fail_unless(body.get_active_material(1) is ShaderMaterial and
		is_equal_approx(body.get_instance_shader_parameter(&"integrity"), 0.66),
		"The dropped E.O.N. should show its remaining integrity")
	director.integrity_changed.emit(32)
	for mesh: MeshInstance3D in [body, far, pickup.get_node("Visual/SkyBeam")]:
		_fail_unless(is_equal_approx(mesh.get_instance_shader_parameter(&"integrity"), 0.32),
			"Missing a recovery should update both heart models and the halo")
	var rider := Node3D.new()
	director.add_child(rider)
	rider.position = Vector3(7.1, 0.0, 0.0)
	_fail_unless(not pickup.try_collect(rider), "The halo should not expand pickup range")
	_fail_unless(not rider.has_node("EonTransfer"), "A near miss should not trigger the pickup effect")
	rider.position = Vector3(7.0, 5.0, 0.0)
	_fail_unless(pickup.try_collect(rider), "The pickup should still use horizontal distance")
	director.free()


func _verify_transfer() -> void:
	var original := GameSettings.preferences
	GameSettings.preferences = original.duplicate()
	for reduced in [false, true]:
		GameSettings.preferences.reduced = reduced
		var pickup := EonDirectorScript.EonPickupScene.instantiate() as EonPickup
		var rider := Node3D.new()
		root.add_child(pickup)
		root.add_child(rider)
		pickup.position = Vector3(12, 1, -7)
		rider.position = Vector3(12, 1, 0)
		var heart := pickup.get_node("Visual/Body") as MeshInstance3D
		var source := heart.global_position
		_fail_unless(pickup.try_collect(rider), "Missing pickup on approach")
		_fail_unless(not pickup.try_collect(rider), "One heart should trigger only one transfer")
		pickup.free()
		var fx := rider.get_node_or_null("EonTransfer") as Transfer
		_fail_unless(fx != null, "Transfer must outlive the core")
		if fx != null:
			rider.position.z -= 3.0
			rider.rotation.y = 0.7
			fx._process(0.14)
			var start: Vector3 = fx.get_instance_shader_parameter(&"source")
			_fail_unless(heart.global_position.is_equal_approx(source) and fx.to_global(start).is_equal_approx(source),
				"The flying ribbons must start at the heart even as the player moves")
			_fail_unless(heart.get_instance_shader_parameter(&"harvest") > 0.0, "Missing release animation")
			_fail_unless(fx.multimesh.instance_count == (1 if reduced else 3)
					and fx._sparks.get_instance_shader_parameter(&"reduced") == reduced,
				"Reduced effects should keep one trail and suppress the flashes")
			rider.position.z -= 19.0
			fx._process(0.05)
			_fail_unless(fx._age >= Transfer.TRAILS_END and heart.is_queued_for_deletion(),
				"At full boost only the rider's orbit and sparks should remain")
			fx._process(Transfer.DURATION)
			_fail_unless(fx.is_queued_for_deletion(), "The pickup must release its effect")
		rider.free()
	GameSettings.preferences = original


func _verify_home_tower_clearance() -> void:
	var terrain := HomePeak.new()
	terrain.run_origin = Vector2(120.0, 45.0)
	var director := EonDirectorScript.new()
	director._terrain = terrain
	# Place the highest point under the tower, both at the center and on the search ring.
	var home := Vector3(terrain.run_origin.x, 0, terrain.run_origin.y)
	for offset in [0.0, EonDirectorScript.EON_RIDGE_SAMPLE_RADIUS_M]:
		var pickup := director._pick_ridge_xz(home + Vector3.LEFT * offset)
		_fail_unless(
			pickup.distance_to(terrain.run_origin) >= EonDirectorScript.EON_HOME_CLEARANCE_M,
			"The first E.O.N must stay outside the home tower"
		)
	director.free()
	terrain.free()


func _verify_integrity_loss() -> void:
	_fail_unless(
		EonDirectorScript.apply_death_integrity_loss(100) == 66,
		"First death should reduce integrity to 66"
	)
	_fail_unless(
		EonDirectorScript.apply_death_integrity_loss(66) == 32,
		"Second death should reduce integrity to 32"
	)
	_fail_unless(
		EonDirectorScript.apply_death_integrity_loss(32) == 0,
		"Third death should clamp integrity at 0"
	)
	_fail_unless(
		EonDirectorScript.apply_death_integrity_loss(0) == 0,
		"Zero integrity should stay at 0"
	)


func _verify_try_again_gate() -> void:
	_fail_unless(
		EonDirectorScript.can_try_again_with_integrity(100),
		"Try again should be allowed at 100 integrity"
	)
	_fail_unless(
		EonDirectorScript.can_try_again_with_integrity(32),
		"Try again should be allowed at 32 integrity"
	)
	_fail_unless(
		not EonDirectorScript.can_try_again_with_integrity(0),
		"Try again should be blocked at 0 integrity"
	)


func _verify_difficulty_bonus() -> void:
	_fail_unless(
		is_equal_approx(EonDirectorScript.difficulty_bonus_for_retry_count(0), 0.0),
		"No retries should be 0% difficulty"
	)
	_fail_unless(
		is_equal_approx(EonDirectorScript.difficulty_bonus_for_retry_count(1), 0.0),
		"Retry difficulty is disabled"
	)
	_fail_unless(
		is_equal_approx(EonDirectorScript.difficulty_bonus_for_retry_count(2), 0.0),
		"Retry difficulty stays 0 after two retries"
	)
	_fail_unless(
		is_equal_approx(EonDirectorScript.difficulty_bonus_for_retry_count(3), 0.0),
		"Retry difficulty stays 0 after three retries"
	)
	var director: EonDirector = EonDirectorScript.new()
	root.add_child(director)
	_fail_unless(is_equal_approx(director.difficulty_bonus(), 0.0), "Fresh director bonus is 0")
	_fail_unless(
		is_equal_approx(director.next_try_again_bonus(), 0.0),
		"Try Again preview should stay 0% while retry difficulty is off"
	)
	director.retry_count = 1
	_fail_unless(is_equal_approx(director.difficulty_bonus(), 0.0), "After 1 retry bonus stays 0")
	_fail_unless(
		is_equal_approx(director.next_try_again_bonus(), 0.0),
		"Next Try Again preview should stay 0%"
	)
	director.free()


func _verify_scaled_stat() -> void:
	_fail_unless(EonDirectorScript.scaled_stat(20.0, 0.0) == 20, "0% should leave HP unchanged")
	_fail_unless(EonDirectorScript.scaled_stat(20.0, 0.10) == 22, "10% of 20 HP should floor to 22")
	_fail_unless(EonDirectorScript.scaled_stat(8.0, 0.10) == 8, "10% of 8 speed should floor to 8")
	_fail_unless(EonDirectorScript.scaled_stat(8.0, 0.15) == 9, "15% of 8 speed should floor to 9")
	_fail_unless(EonDirectorScript.scaled_stat(5.0, 0.10) == 5, "10% of 5 damage should floor to 5")
	_fail_unless(EonDirectorScript.scaled_stat(5.0, 0.20) == 6, "20% of 5 damage should floor to 6")
	_fail_unless(EonDirectorScript.scaled_stat(25.0, 0.10) == 27, "10% of 25 HP should floor to 27")
	_fail_unless(EonDirectorScript.scaled_stat(12.0, 0.15) == 13, "15% of 12 damage should floor to 13")


func _verify_day_night_difficulty() -> void:
	var cycle: DayNightCycle = DayNightCycleScript.new()
	root.add_child(cycle)
	cycle.day_phase_sec = 240.0
	cycle.night_phase_sec = 240.0
	cycle.apply_difficulty_bonus(0.10)
	_fail_unless(
		is_equal_approx(cycle.day_phase_sec, 216.0),
		"10% difficulty should shorten day to 216s"
	)
	_fail_unless(
		is_equal_approx(cycle.night_phase_sec, 216.0),
		"10% difficulty should shorten night to 216s"
	)
	cycle.apply_difficulty_bonus(0.15)
	_fail_unless(
		is_equal_approx(cycle.day_phase_sec, 204.0),
		"15% difficulty should shorten day to 204s from base"
	)
	cycle.free()


func _verify_objective_text() -> void:
	var progress := LevelProgress.new()
	var director := EonDirectorScript.new()
	var hud := preload("res://scenes/ui/glider_hud.tscn").instantiate() as GliderHUD
	root.add_child(progress)
	root.add_child(director)
	root.add_child(hud)
	var readouts := hud._readouts
	_fail_unless(director.get_objective_text() == "Retrieve the E.O.N"
			and readouts._title == "RETRIEVE THE E.O.N" and readouts._integrity == -1,
			"First pickup should show the retrieval objective without integrity")
	director._on_eon_collected()
	_fail_unless(director.get_objective_text() == "Travel west and get to upgrade tower 1"
			and readouts._title == "GET TO UPGRADE TOWER 01", "First tower objective")
	director._connect_level_progress()
	progress.current_level = 5
	progress.level_changed.emit(5)
	_fail_unless(readouts._title == "GET TO UPGRADE TOWER 05", "Tower objective should advance")
	director.integrity = 66
	director.awaiting_death_choice = true
	director.request_try_again()
	_fail_unless(readouts._title == "RETRIEVE THE E.O.N" and readouts._integrity == 66,
			"Try Again should direct the player back to E.O.N. and retain its integrity")
	director._on_eon_collected()
	_fail_unless(readouts._title == "GET TO UPGRADE TOWER 05", "Reclaiming E.O.N. restores the current tower")
	hud.free()
	director.free()
	progress.free()


func _verify_pickup_blocked_while_dead() -> void:
	_fail_unless(
		EonDirectorScript.can_collect_eon_while(false, false),
		"Pickup should be allowed while alive and not on death screen"
	)
	_fail_unless(
		not EonDirectorScript.can_collect_eon_while(true, false),
		"Pickup should be blocked while awaiting death choice"
	)
	_fail_unless(
		not EonDirectorScript.can_collect_eon_while(false, true),
		"Pickup should be blocked while run is ended"
	)
	_fail_unless(
		not EonDirectorScript.can_collect_eon_while(true, true),
		"Pickup should be blocked while dead and awaiting choice"
	)


func _verify_integrity_loss_requires_pickup() -> void:
	_fail_unless(
		not EonDirectorScript.should_apply_integrity_loss_on_death(false),
		"Integrity should not drop before the E.O.N has been collected"
	)
	_fail_unless(
		EonDirectorScript.should_apply_integrity_loss_on_death(true),
		"Integrity should drop on death after the E.O.N has been collected"
	)


func _verify_sticky_integrity_after_first_collect() -> void:
	# After first pickup, deaths while awaiting re-pickup still cost integrity,
	# but the grounded E.O.N only moves if it was collected again this attempt.
	_fail_unless(
		EonDirectorScript.should_apply_integrity_loss_on_death(true),
		"Integrity should keep dropping on death while awaiting re-pickup"
	)
	_fail_unless(
		EonDirectorScript.should_respawn_eon_at_death(true),
		"E.O.N should re-drop at death when it was picked up this attempt"
	)
	_fail_unless(
		not EonDirectorScript.should_respawn_eon_at_death(false),
		"E.O.N should stay put when dying before re-pickup"
	)
	var integrity := 100
	integrity = EonDirectorScript.apply_death_integrity_loss(integrity)
	_fail_unless(integrity == 66, "First post-collect death should leave 66 integrity")
	integrity = EonDirectorScript.apply_death_integrity_loss(integrity)
	_fail_unless(
		integrity == 32,
		"Second death while awaiting re-pickup should still deteriorate to 32"
	)


func _verify_eon_tracker_always_while_awaiting() -> void:
	_fail_unless(
		EonDirectorScript.should_show_eon_tracker_for(true, true),
		"Tracker/compass should show while awaiting with an E.O.N present"
	)
	_fail_unless(
		not EonDirectorScript.should_show_eon_tracker_for(true, false),
		"Tracker should hide when no E.O.N exists"
	)
	_fail_unless(
		not EonDirectorScript.should_show_eon_tracker_for(false, true),
		"Tracker should hide after E.O.N is collected (run active)"
	)


func _verify_retry_pickup_heal() -> void:
	_fail_unless(
		EonDirectorScript.RETRY_PICKUP_HEAL == 50,
		"Re-collecting the E.O.N after death should restore 50 HP"
	)
	_fail_unless(
		not EonDirectorScript.should_heal_on_eon_pickup(false),
		"First E.O.N pickup of a run should not apply the retry heal"
	)
	_fail_unless(
		EonDirectorScript.should_heal_on_eon_pickup(true),
		"E.O.N re-pickup after Try Again should apply the retry heal"
	)
