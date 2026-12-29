extends SceneTree

signal cancel_processed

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
	_verify_drop_location()
	_verify_eon_tracker_always_while_awaiting()
	_verify_retry_pickup_heal()
	await _verify_rescue()
	if _failed:
		quit(1)
		return
	print("E.O.N verification passed.")
	quit(0)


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
	hud._player = GliderPlayer.new()
	root.add_child(hud._player)
	hud._player.linear_velocity = Vector3.LEFT * 2.0
	hud._update_retrieval(2.0, hud._player_started_moving())
	_fail_unless(readouts._title.is_empty() and not hud._tracker_ready(), "Wait for movement")
	hud._update_retrieval(0.1, true)
	_fail_unless(readouts._title == "RE_" and readouts._helper.is_empty(), "Type the objective")
	_fail_unless(hud._typing_tick.playing and hud._typing_tick.bus == &"UI", "Play typing sound on UI bus")
	hud._update_retrieval(0.72, false)
	_fail_unless(readouts._helper == "E.O_" and not hud._tracker_ready(), "Type the helper")
	hud._update_retrieval(0.6, false)
	_fail_unless(readouts._helper.begins_with("E.O.N picked up 0/1") and not hud._tracker_ready(), "Helper before marker")
	hud._update_retrieval(0.3, false)
	_fail_unless(hud._tracker_ready(), "Enable pickup marker")
	_fail_unless(director.get_objective_text() == "Retrieve the E.O.N"
			and readouts._title == "RETRIEVE THE E.O.N" and readouts._integrity == -1,
			"First pickup should show the retrieval objective without integrity")
	director._on_eon_collected()
	hud._typing_tick.stop()
	hud._refresh_mission(2.4)
	_fail_unless(readouts._title.is_empty() and readouts._helper.is_empty() and readouts._integrity == -1, "Leave time for dialogue")
	hud._refresh_mission(0.2)
	_fail_unless(readouts._title == "GE_" and hud._typing_tick.playing, "Type and sound first tower instruction")
	hud._refresh_mission(1.0)
	_fail_unless(readouts._helper.begins_with("Tower") and readouts._helper.ends_with("_"), "Type first subtask")
	hud._refresh_mission(1.5)
	_fail_unless(readouts._helper == "Tower 1 reached 0/1\nUpgrade chosen 0/1" and readouts._integrity >= 0, "Show both tasks above integrity")
	var upgrades := RunUpgradeState.new()
	hud._tower_state = upgrades
	upgrades.mark_visited_this_life(1)
	hud._refresh_mission()
	_fail_unless(readouts._helper == "Tower 1 reached 1/1\nUpgrade chosen 0/1", "Visit alone does not count as a choice")
	upgrades.pick_offer(1, 0)
	hud._refresh_mission()
	_fail_unless(readouts._helper.ends_with("Upgrade chosen 1/1"), "Record upgrade")
	_fail_unless(director.get_objective_text() == "Travel west and get to upgrade tower 1"
			and readouts._title == "GET TO UPGRADE TOWER 01", "First tower objective")
	var tower := UpgradeTower.new()
	tower.tower_index = 1
	tower.position.x = LevelLayout.tower_x_offsets_from_origin()[0]
	root.add_child(tower)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	hud._update_eon_tracker()
	_fail_unless(hud._tower_pointer.visible and not hud._eon_tracker.visible, "Guide first pickup with only the tower triangle")
	_fail_unless(hud._tower_chime.playing, "Chime on first tower guidance")
	hud._tower_chime.stop()
	hud._update_eon_tracker()
	_fail_unless(not hud._tower_chime.playing, "Tracking the same tower stays silent")
	hud._player.global_position = tower.global_position
	hud._update_eon_tracker()
	_fail_unless(not hud._tower_pointer.visible, "Clear tower marker on arrival")
	camera.free()
	tower.free()
	hud._player.free()
	director._connect_level_progress()
	progress.current_level = 5
	progress.level_changed.emit(5)
	hud._refresh_mission(2.6)
	_fail_unless(readouts._title == "GE_", "Restart typing on tower change")
	hud._refresh_mission(2.5)
	_fail_unless(readouts._helper == "Tower 5 reached 0/1\nUpgrade chosen 0/1", "Fresh tower tasks")
	_fail_unless(readouts._title == "GET TO UPGRADE TOWER 05", "Tower objective should advance")
	director.integrity = 66
	director.awaiting_death_choice = true
	director.request_try_again()
	hud._refresh_mission(0.1)
	_fail_unless(readouts._title == "RA_", "Type recovery instruction")
	hud._refresh_mission(1.1)
	hud._typing_tick.stop()
	hud._refresh_mission()
	_fail_unless(not hud._typing_tick.playing, "Integrity refresh stays quiet")
	_fail_unless(director.is_rescuing_eon()
			and readouts._title == "RACE BACK TO RECOVER THE E.O.N" and readouts._integrity == 66,
			"Try Again should direct the player back to E.O.N. and retain its integrity")
	director._on_phase_elapsed(15.0, false)
	_fail_unless(readouts._integrity == 65 and readouts._loss_points == 1, "Timed loss matches displayed drop")
	_fail_unless(hud._loss_alert.playing and hud._loss_alert.bus == &"UI", "Sound the timed loss alert")
	hud._loss_alert.stop()
	readouts._process(1.2)
	_fail_unless(readouts._loss_points == 0, "Loss fades away")
	director.wait_under_attack()
	_fail_unless(not hud._loss_alert.playing, "Waiting does not sound the timed loss alert")
	_fail_unless(readouts._loss_points == 0, "Waiting costs do not trigger timed loss animation")
	director._on_eon_collected()
	hud._refresh_mission(3.5)
	upgrades.free()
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


func _verify_drop_location() -> void:
	_fail_unless(
		EonDirectorScript.should_respawn_eon_at_death(true),
		"E.O.N should re-drop at death when it was picked up this attempt"
	)
	_fail_unless(
		not EonDirectorScript.should_respawn_eon_at_death(false),
		"E.O.N should stay put when dying before re-pickup"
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


func _verify_rescue() -> void:
	var clock := DayNightCycle.new()
	root.add_child(clock)
	var rig := preload("res://scenes/player/player_rig.tscn").instantiate() as PlayerRig
	root.add_child(rig)
	var director := EonDirectorScript.new()
	root.add_child(director)
	director._rig = rig
	var bosses := BossDirector.new()
	root.add_child(bosses)
	bosses._eon = director
	var tower := UpgradeTower.new()
	tower.tower_index = 8
	root.add_child(tower)
	tower.global_position = Vector3(-14000, 0, 10)
	var start := rig.get_spawn_position()
	director._connect_player()
	director.death_overlay_delay_sec = 0.0
	director._spawn_eon_at_ground(start + Vector3.LEFT * 25.0)
	rig.get_glider().end_run("death")
	director.request_try_again()
	director._process(0.1)
	_fail_unless(director.phase == EonDirectorScript.Phase.AWAITING_EON and not director._horde.deployed,
		"Retry before first pickup must leave the starting E.O.N unguarded")
	director._despawn_eon()
	director._run_bootstrapped = true
	director.phase = EonDirectorScript.Phase.RUNNING
	rig.get_glider().global_position = Vector3(-18000, 0, 25)
	var stats := preload("res://scripts/game/run_damage_stats.gd").new()
	root.add_child(stats)
	stats.record(&"rifle", 40)
	stats.record_kill(&"rifle")
	rig.get_glider().end_run("death")
	_fail_unless(director.remaining_integrity() == 100.0, "First death preserves full integrity")
	director.request_try_again()
	_fail_unless(stats.damage_for(&"rifle") == 40 and stats.kills_for(&"rifle") == 1,
		"Continue should keep weapon damage and kills for the whole run")
	_fail_unless(rig.get_tracking_position().x == start.x, "Unbeaten boss must not unlock a checkpoint")
	_fail_unless(director.is_rescuing_eon(), "Try Again should enter rescue")
	_fail_unless(director.remaining_integrity() == 100.0, "Retry preserves full integrity")
	stats.record(&"rifle", 15)
	stats.record_kill(&"rifle")
	director._damage_eon(33.5)
	rig.get_glider().end_run("death")
	_fail_unless(stats.damage_for(&"rifle") == 55 and stats.kills_for(&"rifle") == 2,
		"Second death should show kills and damage from the whole run")
	director.request_try_again()
	_fail_unless(director.remaining_integrity() == 66.5, "Failed rescue preserves fractional integrity")
	director._damage_eon(0.5)
	clock.time_normalized = clock.get_day_fraction()
	_fail_unless(is_equal_approx(director.integrity_at_dawn(), 46.0), "Waiting costs 20 points at sunset")
	clock.skip_to_dawn()
	clock._process(60.0)
	_fail_unless(director.integrity == 62, "Daylight should cost four points per minute")
	var menu := preload("res://scenes/ui/upgrade_tower_menu.tscn").instantiate() as UpgradeTowerMenu
	root.add_child(menu)
	paused = true
	menu._tower = tower
	menu.visible = true
	menu._wait_button.disabled = false
	menu._set_action_tips(0)
	menu._show_reward_tip(menu._wait_button)
	_fail_unless(menu._reward_tip_label.text.contains("42.0%"), "Hover should forecast remaining integrity")
	menu._on_wait_pressed()
	_fail_unless(menu._wait_confirmation.visible and director.integrity == 62, "Wait must require confirmation")
	_fail_unless(menu._wait_confirm_title.text == "WAIT UNTIL DAWN?", "Wait confirmation should use the menu title style")
	_fail_unless(menu._wait_ok.text == "WAIT UNTIL DAWN" and menu._wait_cancel.text == "GO BACK",
		"Wait confirmation should use the same button captions as the other menus")
	menu._wait_cancel.pressed.emit()
	cancel_processed.emit.call_deferred()
	await cancel_processed
	_fail_unless(menu.visible and not menu._wait_confirmation.visible and director.integrity == 62, "Backing out keeps the tower choice open")
	menu._on_wait_pressed()
	menu._wait_ok.pressed.emit()
	_fail_unless(not menu.visible and director.integrity_text() == "42.0%", "Confirmed wait should charge exactly the forecast")
	director.integrity = 20
	_fail_unless(menu._wait_warning(director).contains("end this run"), "Warn when waiting is fatal")
	clock.time_normalized = 0.75
	director.integrity = 47
	director.wait_under_attack()
	_fail_unless(director.integrity == 27, "Waiting mid-night still costs 20 points")
	clock._process(60.0)
	_fail_unless(director.integrity_text() == "20.0%" and director.integrity_text(true) == "0.0%", "Natural night costs seven per minute and another wait is fatal")
	menu.free()
	var dropped := director.get_eon_position()
	var cutoff := dropped.x + TerrainManager.JumpDune.MIN_RECOVERY_DISTANCE
	_fail_unless(not TerrainManager.JumpDune.has_clearance(director, cutoff), "Suppress the Great Jump at the rescue cutoff")
	_fail_unless(not TerrainManager.JumpDune.has_clearance(director, dropped.x - 3000.0), "Never launch away from the dropped E.O.N")
	_fail_unless(TerrainManager.JumpDune.has_clearance(director, cutoff + 1.0), "Allow distant recovery trials")
	_fail_unless(dropped.x == -18000 and director.should_show_eon_tracker(start), "Track the dropped E.O.N")
	var hud := rig.get_node("GliderHUD") as GliderHUD
	hud._director = director
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	camera.global_position = dropped + Vector3(0, 0.45, 18000)
	hud._update_eon_tracker()
	_fail_unless(hud._rescue_marker_active and hud._eon_tracker.visible, "Show rescue marker")
	_fail_unless(hud._range_ping.playing, "Ping when the range appears")
	hud._range_ping.stop()
	hud._update_eon_tracker()
	_fail_unless(not hud._range_ping.playing, "Distance updates stay silent")
	_fail_unless(hud._rescue_scale == 1.0, "Keep the distant marker full size")
	var panel := hud._eon_tracker
	var center := panel.position + Vector2(panel.size.x * 0.5, -hud.RESCUE_LABEL_OFFSET)
	_fail_unless(center.is_equal_approx(root.get_visible_rect().size * 0.5), "Center on distant E.O.N")
	_fail_unless(hud._eon_tracker_label.text.begins_with("E.O.N  ") and hud._eon_tracker_label.text.ends_with(" km"), "Show kilometers")
	camera.global_position = dropped + Vector3(100, 0, -20)
	hud._update_eon_tracker()
	_fail_unless(hud._rescue_arrow == Vector2.LEFT and panel.position.x >= 0, "Guide turns behind the camera")
	rig.get_glider().global_position = dropped + Vector3.RIGHT * 50
	hud._update_eon_tracker()
	_fail_unless(hud._rescue_scale > 0.52 and hud._rescue_scale < 0.6, "Shrink on approach")
	_fail_unless(hud._eon_tracker_label.text == "E.O.N  50 m", "Refresh distance in meters")
	director._process(0.0)
	_fail_unless(director._horde.units.size() == director._horde.size_for_level(), "Spawn attackers on approach")
	for i in range(director._horde.units.size() >> 1):
		director._horde.units[i].queue_free()
	_fail_unless(director._horde.strength() == 0.5, "Fewer attackers should reduce damage")
	director.integrity = 40
	director.wait_under_attack()
	_fail_unless(director.integrity == 20, "A smaller horde must not discount waiting")
	rig.get_glider().global_position = dropped
	director._process(0.0)
	_fail_unless(director.is_run_active(), "Immediate pickup should resume the run")
	clock._process(12.0)
	_fail_unless(director._horde.units.is_empty() and director.integrity_text() == "20.0%", "Pickup stops all attacks")
	hud._update_eon_tracker()
	_fail_unless(not panel.visible, "Hide the marker after pickup")
	camera.free()
	bosses._living_tower_index = 8
	bosses._on_boss_died()
	rig.get_glider().end_run("death")
	director.request_try_again()
	var expected := PlayerRig.in_front_xz(tower.global_position)
	var actual := rig.get_tracking_position()
	_fail_unless(Vector2(actual.x, actual.z) == expected, "Respawn at the defeated boss tower")
	rig.get_glider().end_run("death")
	director.request_try_again()
	_fail_unless(director.get_eon_position() == dropped, "A failed rescue must preserve the drop")
	_verify_late_horde(director, rig.get_glider(), dropped)
	rig.get_glider().global_position = dropped
	director._process(0.0)
	_fail_unless(director.is_run_active() and director._horde.units.is_empty(), "Recover through a full horde")
	for projectile in get_nodes_in_group("rescue_projectile"):
		_fail_unless(projectile.is_queued_for_deletion(), "Recovery clears incoming fire")
	director._respawn_eon_at_death = true
	director.awaiting_death_choice = true
	director.request_try_again()
	director.wait_under_attack()
	_fail_unless(rig.get_glider().is_run_ended() and not director.can_try_again(), "Fatal wait must end the run")
	clock.free()
	tower.free()
	bosses.free()
	director.free()
	rig.free()
	stats.free()


func _verify_late_horde(director: EonDirector, player: GliderPlayer, dropped: Vector3) -> void:
	const Horde := preload("res://scripts/game/rescue_horde.gd")
	var horde := director._horde
	var boss := SunEater.new()
	_fail_unless(Horde.kind_of(boss) == -1, "Bosses cannot join the rescue horde")
	boss.free()
	var scarab := NightScarab.new()
	_fail_unless(Horde.kind_of(scarab) == -1, "Boss scarabs cannot join the rescue horde")
	scarab.free()
	for scene in Horde.SCENES:
		var enemy := scene.instantiate() as SwarmPill
		root.add_child(enemy)
		enemy.global_position = player.global_position + Vector3.RIGHT * 30
		horde.observe(self, player.global_position)
		enemy.free()
	_fail_unless(horde.encountered.size() == 6, "Record all six enemy types")
	for level in range(1, 41):
		horde.level = level
		var total := 0
		for count in horde.composition():
			_fail_unless(count > 0, "Every encountered type must appear")
			total += count
		_fail_unless(total == 12 + level * 2, "Scale horde with drop level")
	player.global_position = dropped + Vector3.RIGHT * 501
	director._process(0.0)
	_fail_unless(not horde.deployed, "Keep distant hordes simulated")
	player.global_position = dropped + Vector3.RIGHT * 500
	director._process(0.0)
	_fail_unless(horde.units.size() == 92, "Deploy all 92 at level 40")
	var representatives := {}
	for unit in horde.units:
		representatives[Horde.kind_of(unit)] = unit
	_fail_unless(representatives.size() == 6, "Mixed horde must use the actual enemy scenes")
	for distance in [500, 250, 150, 75, 25, 8]:
		player.global_position = dropped + Vector3.RIGHT * distance
		for kind in representatives:
			var unit := representatives[kind] as SwarmPill
			unit._physics_process(0.016)
			if kind == Horde.Kind.CRAWLER:
				_fail_unless(not unit._intercepting, "Inner crawlers never intercept")
				var toward_eon := dropped - unit.global_position
				toward_eon.y = 0.0
				_fail_unless(unit._flat_seek_to_target().is_equal_approx(toward_eon), "Crawlers stay focused on the E.O.N")
				continue
			var threshold := 150 if unit is CombatDrone else 75
			_fail_unless(unit._intercepting == (distance <= threshold), "Wrong activation range for enemy %d at %d m" % [kind, distance])
			_fail_unless(not unit.is_queued_for_deletion(), "Guards must persist on approach")
