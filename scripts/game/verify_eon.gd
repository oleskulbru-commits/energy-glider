extends SceneTree

signal cancel_processed

const EonDirectorScript = preload("res://scripts/game/eon_director.gd")
const DayNightCycleScript = preload("res://scripts/world/day_night_cycle.gd")


var _failed := false


func _init() -> void:
	call_deferred("_run_tests")


func _fail_unless(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failed = true


func _run_tests() -> void:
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
	await _verify_rescue()
	if _failed:
		quit(1)
		return
	print("E.O.N verification passed.")
	quit(0)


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
	_fail_unless(
		EonDirectorScript.OBJECTIVE_RETRIEVE == "Retrieve the E.O.N",
		"Retrieve objective should use E.O.N display name"
	)
	_fail_unless(
		("Travel west and get to upgrade tower %s" % "1")
		== "Travel west and get to upgrade tower 1",
		"Travel objective should include tower number"
	)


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
	director._run_bootstrapped = true
	director._respawn_eon_at_death = true
	director.death_position = Vector3(-18000, 0, 25)
	director.awaiting_death_choice = true
	director.request_try_again()
	_fail_unless(rig.get_tracking_position().x == start.x, "Unbeaten boss must not unlock a checkpoint")
	_fail_unless(director.is_rescuing_eon(), "Try Again should enter rescue")
	director.integrity = 66
	clock.time_normalized = clock.get_day_fraction()
	_fail_unless(is_equal_approx(director.integrity_at_dawn(), 31.0), "Waiting costs 35 points at sunset")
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
	_fail_unless(menu._reward_tip_label.text.contains("27.0%"), "Hover should forecast remaining integrity")
	menu._on_wait_pressed()
	_fail_unless(menu._wait_confirmation.visible and director.integrity == 62, "Wait must require confirmation")
	menu._wait_confirmation.get_cancel_button().pressed.emit()
	cancel_processed.emit.call_deferred()
	await cancel_processed
	_fail_unless(menu.visible and not menu._wait_confirmation.visible and director.integrity == 62, "Backing out keeps the tower choice open")
	menu._on_wait_pressed()
	menu._wait_confirmation.get_ok_button().pressed.emit()
	_fail_unless(not menu.visible and director.integrity_text() == "27.0%", "Confirmed wait should charge exactly the forecast")
	_fail_unless(menu._wait_warning(director).contains("end this run"), "Warn when waiting is fatal")
	clock.time_normalized = 0.75
	director.integrity = 62
	director.wait_under_attack()
	_fail_unless(director.integrity == 27, "Waiting mid-night still costs 35 points")
	clock._process(60.0)
	_fail_unless(director.integrity_text() == "20.0%" and director.integrity_text(true) == "0.0%", "Natural night costs seven per minute and another wait is fatal")
	menu.free()
	var dropped := director.get_eon_position()
	_fail_unless(dropped.x == -18000 and director.should_show_eon_tracker(start), "Track the dropped E.O.N")
	var hud := rig.get_node("GliderHUD") as GliderHUD
	hud._director = director
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	camera.global_position = dropped + Vector3(0, 0.45, 18000)
	hud._update_eon_tracker()
	_fail_unless(hud._rescue_marker_active and hud._eon_tracker.visible, "Show rescue marker")
	_fail_unless(hud._rescue_scale == 1.0, "Keep the distant marker full size")
	var panel := hud._eon_tracker
	var center := panel.position + Vector2(panel.size.x * 0.5, -hud.RESCUE_LABEL_OFFSET)
	_fail_unless(center.is_equal_approx(root.get_visible_rect().size * 0.5), "Center on distant E.O.N")
	_fail_unless(hud._eon_tracker_label.text.begins_with("E.O.N  ") and hud._eon_tracker_label.text.ends_with(" km"), "Show kilometers")
	camera.global_position = dropped + Vector3(100, 0, -20)
	hud._update_eon_tracker()
	_fail_unless(hud._rescue_arrow == Vector2.LEFT and panel.position.x >= 0, "Guide turns behind the camera")
	rig.get_glider().global_position = dropped + Vector3.RIGHT * 50
	hud._update_eon_tracker(0.25)
	_fail_unless(hud._rescue_scale > 0.52 and hud._rescue_scale < 0.6, "Shrink on approach")
	_fail_unless(hud._rescue_phase > 0.0, "Animate while tracking")
	_fail_unless(hud._eon_tracker_label.text == "E.O.N  50 m", "Refresh distance in meters")
	director._process(0.0)
	_fail_unless(director._horde.units.size() == 14, "Spawn attackers on approach")
	for i in 7:
		director._horde.units[i].queue_free()
	_fail_unless(director._horde.strength() == 0.5, "Fewer attackers should reduce damage")
	director.integrity = 55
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
	director._respawn_eon_at_death = true
	director.awaiting_death_choice = true
	director.request_try_again()
	var expected := PlayerRig.in_front_xz(tower.global_position)
	var actual := rig.get_tracking_position()
	_fail_unless(Vector2(actual.x, actual.z) == expected, "Respawn at the defeated boss tower")
	director.awaiting_death_choice = true
	director.death_position = actual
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
	director._connect_player()
	director.wait_under_attack()
	_fail_unless(rig.get_glider().is_run_ended() and not director.can_try_again(), "Fatal wait must end the run")
	clock.free()
	tower.free()
	bosses.free()
	director.free()
	rig.free()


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
	for distance in [500, 250, 150, 75, 25]:
		player.global_position = dropped + Vector3.RIGHT * distance
		for kind in representatives:
			var unit := representatives[kind] as SwarmPill
			unit._physics_process(0.016)
			var threshold := 150 if unit is CombatDrone else (25 if kind == Horde.Kind.CRAWLER else 75)
			_fail_unless(unit._intercepting == (distance <= threshold), "Wrong activation range for enemy %d at %d m" % [kind, distance])
			_fail_unless(not unit.is_queued_for_deletion(), "Guards must persist on approach")
