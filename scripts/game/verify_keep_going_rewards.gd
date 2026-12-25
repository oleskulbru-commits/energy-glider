extends SceneTree

const KeepGoingRewardsScript = preload("res://scripts/game/keep_going_rewards.gd")
const RunRandom := preload("res://scripts/game/run_random.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failed := false
	failed = _check_reward_stream() or failed
	failed = _check_pay_reveal_and_gold() or failed
	failed = _check_wait_keeps_rolls() or failed
	failed = _check_reward_reels() or failed
	failed = _check_reduced_gold_and_reset() or failed
	failed = _check_retry_preserves_rewards() or failed
	failed = _check_bonus_towers() or failed
	failed = _check_vestige_reward() or failed
	failed = _check_extra_upgrade() or failed
	failed = _check_extra_choices() or failed
	failed = _check_future_rewards() or failed
	failed = _check_fortune() or failed
	failed = _check_second_opinion() or failed
	failed = _check_permanent_rewards() or failed
	failed = _check_daylight_rewards() or failed
	failed = _check_satisfaction() or failed
	failed = _check_wild_regeneration() or failed
	failed = _check_shield() or failed
	failed = _check_icons_only_when_registered() or failed
	if failed:
		push_error("Keep Going reward verification failed")
		quit(1)
		return
	print("Keep Going reward verification passed")
	quit(0)


func _check_reward_stream() -> bool:
	RunRandom.reseed(817)
	var combat := RunRandom.combat.state
	var effects := RunRandom.effects.state
	var expected := RandomNumberGenerator.new()
	expected.state = RunRandom.loot.state
	var rewards := KeepGoingRewards.new()
	if rewards.roll_salt != expected.randi() or rewards.amount_for(KeepGoingRewards.VESTIGE, 0) != expected.randi_range(1, 3):
		push_error("Reward salt and payout should use the loot stream")
		return true
	var supplied := RandomNumberGenerator.new()
	supplied.seed = 7
	rewards.amount_for(KeepGoingRewards.VESTIGE, 1, supplied)
	rewards.amount_for(KeepGoingRewards.SATISFACTION, 0, supplied)
	if RunRandom.loot.state != expected.state or RunRandom.combat.state != combat or RunRandom.effects.state != effects:
		push_error("Explicitly seeded rewards consumed a shared roll")
		return true
	return false


func _fresh() -> KeepGoingRewards:
	var rewards: KeepGoingRewards = KeepGoingRewardsScript.new()
	rewards.roll_salt = 17
	rewards.set_pool(KeepGoingRewards.TIER_BRONZE, PackedStringArray([&"bronze_a", &"bronze_b"]))
	rewards.set_pool(KeepGoingRewards.TIER_SILVER, PackedStringArray([&"silver_a", &"silver_b"]))
	rewards.set_pool(KeepGoingRewards.TIER_GOLD, PackedStringArray([&"gold_a", &"gold_b"]))
	return rewards


func _check_pay_reveal_and_gold() -> bool:
	var rewards := _fresh()
	if rewards.arrive(1, false) != &"":
		push_error("first arrival paid a reward that was never promised")
		return true
	if rewards.shown_tier(1, false) != KeepGoingRewards.TIER_BRONZE:
		push_error("first tower should show bronze")
		return true
	var bronze := rewards.preview_id(1, false)
	if bronze != rewards.preview_id(1, false):
		push_error("bronze preview changed without a new run")
		return true
	if bronze != &"bronze_a" and bronze != &"bronze_b":
		push_error("bronze preview left the bronze pool")
		return true
	rewards.keep_going(1, false)
	if rewards.promise_tower() != 2:
		push_error("Keep Going should promise the next west tower")
		return true
	if rewards.arrive(5, false) != &"":
		push_error("arriving at the wrong tower paid the promise")
		return true
	if rewards.arrive(2, false) != bronze:
		push_error("arrival should pay the promised bronze reward")
		return true
	if rewards.applied != [&"bronze_a"] and rewards.applied != [&"bronze_b"]:
		push_error("paid bronze was not applied")
		return true
	if rewards.shown_tier(2, false) != KeepGoingRewards.TIER_SILVER:
		push_error("paying bronze should reveal silver")
		return true
	var silver := rewards.preview_id(2, false)
	rewards.keep_going(2, false)
	if rewards.arrive(3, false) != silver:
		push_error("arrival should pay the promised silver reward")
		return true
	if rewards.shown_tier(3, false) != KeepGoingRewards.TIER_GOLD:
		push_error("paying silver should reveal gold")
		return true
	var gold := rewards.preview_id(3, false)
	rewards.keep_going(3, false)
	if rewards.arrive(4, false) != gold:
		push_error("arrival should pay the promised gold reward")
		return true
	if rewards.shown_tier(4, false) != KeepGoingRewards.TIER_BRONZE:
		push_error("paying gold should start a new bronze")
		return true
	if rewards.promise_tower() != -1:
		push_error("a paid promise should be cleared")
		return true
	var next_bronze := rewards.preview_id(4, false)
	if next_bronze != &"bronze_a" and next_bronze != &"bronze_b":
		push_error("the restarted chain should show bronze")
		return true
	rewards.keep_going(40, false)
	if rewards.promise_tower() != -1:
		push_error("tower 40 has no next west tower to promise")
		return true
	if rewards.shown_tier(40, false) != -1:
		push_error("tower 40 should not show another reward")
		return true
	return false


func _check_reduced_gold_and_reset() -> bool:
	var menu = load("res://scenes/ui/upgrade_tower_menu.tscn").instantiate()
	var state := RunUpgradeState.new()
	var tower := UpgradeTower.new()
	root.add_child(state)
	root.add_child(menu)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	for tier in 3:
		rewards.set_pool(tier, PackedStringArray(["ironclad"]))
		rewards.keep_going(tier + 1, false)
		if tier < 2:
			state.pay_keep_going_arrival(tier + 2, false)
	var previous: bool = GameSettings.preferences.get("reduced", false)
	GameSettings.preferences["reduced"] = true
	tower.tower_index = 4
	state._offers[4] = PackedStringArray(["health_common"])
	menu.open_for(tower, state, null)
	menu._on_card_pressed(0)
	var failed: bool = menu._rolling_rewards or not menu._completed_row.is_empty() or menu._wait_button.disabled
	failed = failed or rewards.applied.size() != 3 or rewards.streak() != 0
	menu._on_keep_pressed()
	GameSettings.preferences["reduced"] = previous
	rewards.arrive(5, false)
	rewards.keep_going(5, false)
	state.reset_run()
	var fresh: KeepGoingRewards = state.keep_going_rewards
	failed = failed or fresh.streak() != 0 or fresh.promise_tower() != -1 or not fresh.applied.is_empty()
	failed = failed or fresh.peek_roll(6, 1) != &"" or not fresh.new_row_pending
	menu.free()
	state.free()
	tower.free()
	if failed:
		push_error("Reduced motion gold should allow instant confirmation and a new run must clear rewards")
	return failed


func _check_reward_reels() -> bool:
	var menu = load("res://scenes/ui/upgrade_tower_menu.tscn").instantiate()
	var state := RunUpgradeState.new()
	var tower := UpgradeTower.new()
	root.add_child(state)
	root.add_child(menu)
	state.grant_weapon(UpgradeCatalog.FAMILY_RIFLE)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	GameSettings.preferences["reduced"] = false
	var failed := false
	for index in [1, 1002, 2]:
		tower.tower_index = index
		tower.is_bonus = index == 1002
		state._offers[index] = PackedStringArray(["health_common"])
		menu.open_for(tower, state, null)
		if menu._rolling_rewards == tower.is_bonus:
			failed = true
		menu._on_card_pressed(0)
		if tower.is_bonus:
			menu._on_keep_pressed()
			continue
		var expected := rewards.preview_id(index, false)
		menu._process(0.4)
		if menu._reward_reels.size() != 3 or not menu._wait_button.disabled:
			failed = true
		menu._process(1.0)
		if menu._rolling_rewards or menu._wait_button.disabled or rewards.preview_id(index, false) != expected:
			failed = true
		menu._on_wait_pressed()
		if not rewards.new_row_pending:
			failed = true
	GameSettings.preferences["reduced"] = reduced
	tower.free()
	menu.free()
	state.free()
	if failed:
		push_error("Fresh reward reels should play once and survive bonus stops after waiting")
	return failed


func _check_wait_keeps_rolls() -> bool:
	var rewards := _fresh()
	rewards.keep_going(1, false)
	var bronze := rewards.arrive(2, false)
	var silver := rewards.preview_id(2, false)
	rewards.wait_until_dawn()
	if rewards.promise_tower() != -1:
		push_error("Wait should drop the promise")
		return true
	if rewards.shown_tier(2, false) != KeepGoingRewards.TIER_BRONZE:
		push_error("Wait should return the streak to bronze")
		return true
	if rewards.applied.size() != 1 or rewards.applied[0] != bronze:
		push_error("Wait should leave the reward that was already paid")
		return true
	if rewards.peek_roll(3, KeepGoingRewards.TIER_SILVER) != silver:
		push_error("Wait should keep the silver roll already made")
		return true
	var bronze_again := rewards.preview_id(2, false)
	if bronze_again != rewards.peek_roll(3, KeepGoingRewards.TIER_BRONZE):
		push_error("the bronze roll should stay stable after Wait")
		return true
	rewards.keep_going(6, false)
	rewards.wait_until_dawn()
	if rewards.arrive(7, false) != &"":
		push_error("Wait should stop the next tower from paying")
		return true
	return false


func _check_retry_preserves_rewards() -> bool:
	var rewards := _fresh()
	rewards.set_pool(1, PackedStringArray([KeepGoingRewards.VESTIGE]))
	rewards.keep_going(7, false)
	var bronze := rewards.arrive(8, false)
	var silver := rewards.preview_amount(8, false)
	var gold := rewards.preview_id(8, false, 2)
	rewards.keep_going(8, false)
	rewards.note_death()
	rewards.arrive(1004, true)
	if rewards.arrive(1, false) != &"" or rewards.paid_id(1, 0, false) != bronze:
		push_error("Retry should show claimed bronze without paying it again")
		return true
	if rewards.preview_amount(1, false) != silver or rewards.preview_id(1, false, 2) != gold:
		push_error("Retry changed the upcoming rewards")
		return true
	rewards.keep_going(1, false)
	if rewards.arrive(2, false) != KeepGoingRewards.VESTIGE or rewards.last_payout_amount != silver:
		push_error("Silver should pay at the next tower after retry")
		return true
	if not rewards.claimed_tip(1).begins_with("%d " % silver):
		push_error("Claimed silver should show the actual Vestige payout")
		return true
	rewards.keep_going(2, false)
	rewards.note_death()
	if rewards.arrive(3, false) != gold or rewards.arrive(3, false) != &"":
		push_error("Returning directly to the promised tower should pay exactly once")
		return true
	return rewards.applied.size() != 3 or rewards.streak() != KeepGoingRewards.TIER_BRONZE


func _check_bonus_towers() -> bool:
	var rewards := _fresh()
	rewards.keep_going(3, false)
	if rewards.arrive(1004, true) != &"":
		push_error("a bonus tower should not pay a west promise")
		return true
	if rewards.promise_tower() != 4:
		push_error("a bonus arrival should leave the west promise in place")
		return true
	rewards.keep_going(1004, true)
	if rewards.promise_tower() != 4:
		push_error("Keep Going at a bonus tower should not replace the west promise")
		return true
	if rewards.shown_tier(1004, true) != -1 or rewards.preview_id(1004, true) != &"":
		push_error("bonus towers should not show a Keep Going reward")
		return true
	if rewards.arrive(4, false) == &"":
		push_error("the west tower should still pay after a bonus stop")
		return true
	return false


func _check_shield() -> bool:
	var state := RunUpgradeState.new()
	var health := PlayerHealth.new()
	var world := Node3D.new()
	root.add_child(world)
	world.add_child(state)
	world.add_child(health)
	var enemies: Array[SwarmPill] = []
	for side in [-1, 1]:
		var enemy := SwarmPill.new()
		world.add_child(enemy)
		enemy.position.x = side * 2.0
		enemies.append(enemy)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	var failed := false
	for tier in 3:
		var id: StringName = KeepGoingRewards.SHIELD_IDS[tier]
		rewards.set_pool(tier, PackedStringArray([id]))
		rewards.keep_going(tier + 1, false)
		state.pay_keep_going_arrival(tier + 2, false)
		state.pay_keep_going_arrival(1004, true)
		health.current = 10
		health.take_damage(1)
		if state.shield_charges != tier + 1 or health.current != 9 or rewards.icon_for(id) == null:
			failed = true
		for hit in tier + 1:
			health.take_damage(9 if hit == 0 else 500)
			if health.current != 25 or state.shield_charges != tier - hit or health._death_triggered:
				failed = true
		for enemy in enemies:
			enemy._physics_process(0.1)
			if absf(enemy.position.x) < 8.0:
				failed = true
	if health.get_child_count() != 6:
		failed = true
	rewards.keep_going(4, false)
	state.pay_keep_going_arrival(5, false)
	state.pay_keep_going_arrival(6, false)
	state.pay_keep_going_arrival(7, false)
	if state.shield_charges != 1:
		failed = true
	state.pay_keep_going_arrival(8, false)
	health.take_damage(100)
	if state.shield_charges != 0 or not health._death_triggered:
		failed = true
	world.free()
	if failed:
		push_error("Shockwave Shield failed its charges, rescue, shockwave or expiry check")
	return failed


func _check_wild_regeneration() -> bool:
	var state := RunUpgradeState.new()
	var health := PlayerHealth.new()
	root.add_child(state)
	root.add_child(health)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	var failed := false
	for tier in 3:
		var id: StringName = KeepGoingRewards.WILD_IDS[tier]
		rewards.set_pool(tier, PackedStringArray([id]))
		if rewards.icon_for(id) == null or not "Persists through damage" in rewards.offer_tip(id, 0):
			failed = true
		rewards.keep_going(tier + 1, false)
		state.pay_keep_going_arrival(tier + 2, false)
		health.current = 25
		health._process(2.5)
		health.take_damage(5)
		state.pay_keep_going_arrival(1004, true)
		health._process(0.5)
		if health.current != 20 + [6, 8, 10][tier]:
			failed = true
		health._process(1.0)
	state.pay_keep_going_arrival(5, false)
	state.pay_keep_going_arrival(6, false)
	if state.wild_regen_hp != 10 or state.duration_text(&"wild") != "1 level":
		failed = true
	state.pay_keep_going_arrival(7, false)
	var before := health.current
	health._process(6.0)
	if health.current != before or state.wild_regen_hp != 0:
		failed = true
	rewards.keep_going(7, false)
	state.pay_keep_going_arrival(8, false)
	state._on_player_died(Vector3.ZERO)
	if state.wild_regen_hp != 0:
		failed = true
	root.remove_child(state)
	root.remove_child(health)
	state.free()
	health.free()
	if failed:
		push_error("Wild Regeneration failed its icon, damage, timing or expiry check")
	return failed


func _check_extra_choices() -> bool:
	var menu = load("res://scenes/ui/upgrade_tower_menu.tscn").instantiate()
	root.add_child(menu)
	var tower := UpgradeTower.new()
	var failed := false
	for tier in 3:
		var state := RunUpgradeState.new()
		root.add_child(state)
		state.grant_weapon(UpgradeCatalog.FAMILY_RIFLE)
		var rewards: KeepGoingRewards = state.keep_going_rewards
		var count := tier + 2
		tower.tower_index = count
		for i in tier + 1:
			rewards.set_pool(i, PackedStringArray([KeepGoingRewards.EXTRA_CHOICES]))
			if rewards.preview_amount(i + 1, false) != i + 2:
				failed = true
			rewards.keep_going(i + 1, false)
			if i < tier:
				rewards.arrive(i + 2, false)
		state._offers[count] = PackedStringArray([UpgradeCatalog.ID_UNLOCK_LASER,
			"health_common", "damage_common", "glide_common", "crit_common"])
		menu.open_for(tower, state, null)
		if menu._actions.visible:
			push_error("Actions should stay hidden until the first pick")
			failed = true
		menu._on_card_pressed(0)
		menu._animate_actions(0.6, false)
		if tier == 2:
			menu._tick_reward_roll(0.8, false)
			for mark in menu._reward_checks:
				if not mark.visible:
					failed = true
			if not menu._keep_button.disabled or not menu._rolling_rewards:
				failed = true
			menu._tick_reward_roll(0.6, false)
			if menu._reward_reels.size() != 3:
				failed = true
			menu._tick_reward_roll(1.0, false)
			if menu._rolling_rewards or menu._preview_slot != 0 or not menu._reward_reels.is_empty():
				failed = true
		elif menu._rolling_rewards:
			failed = true
		if not menu._actions.visible or not menu._actions.scale.is_equal_approx(Vector2.ONE):
			push_error("First pick should unfold the actions even with more picks remaining")
			failed = true
		if tier < 2:
			menu._show_reward_tip(menu._reward_slots[tier])
			if not menu._claimed_panel.visible or not menu._reward_tip_label.text.begins_with("Extra Upgrade\nChoose %d" % count):
				failed = true
			menu._show_reward_tip(menu._reward_slots[tier + 1])
			if menu._claimed_panel.visible:
				failed = true
		for i in range(1, count):
			menu._on_card_pressed(i)
		menu._on_card_pressed(1)
		menu._on_keep_pressed()
		if not menu._keep_button.disabled or not menu._wait_button.disabled or state.remaining_count(count) != 5:
			failed = true
		menu._on_card_pressed(1)
		menu._on_keep_pressed()
		if state.remaining_count(count) != 5 - count or state.unlock_pity_steps != 0:
			failed = true
		if menu.visible:
			menu._close()
		menu.open_for(tower, state, null)
		if menu._pick_limit != 1 or menu._actions.visible:
			failed = true
		menu._close()
		if tier == 2:
			state.grant_weapon(&"tesla")
			state.grant_weapon(&"rocket")
			tower.tower_index += 1
			state._offers[tower.tower_index] = PackedStringArray([
				UpgradeCatalog.EMPTY_OFFER, UpgradeCatalog.ID_UNLOCK_SHOTGUN, "health_common"])
			rewards.keep_going(count, false)
			menu.open_for(tower, state, null)
			menu._on_card_pressed(2)
			if menu._keep_button.disabled or state.remaining_count(tower.tower_index) != 1:
				failed = true
			menu._close()
			state._offers[tower.tower_index] = PackedStringArray([UpgradeCatalog.EMPTY_OFFER])
			menu.open_for(tower, state, null)
			menu._animate_actions(0.0, true)
			if not menu._actions.visible or menu._actions.scale != Vector2.ONE or menu._keep_button.disabled:
				push_error("An empty shop must allow leaving without a pick")
				failed = true
			menu._close()
		state.free()
	tower.free()
	menu.free()
	return failed


func _check_satisfaction() -> bool:
	var counts := [[0, 0, 0], [0, 0, 0], [0, 0, 0]]
	var expected := [&"rare", &"epic", &"legendary"]
	var state := RunUpgradeState.new()
	root.add_child(state)
	state.grant_weapon(UpgradeCatalog.FAMILY_RIFLE)
	var failed := false
	for sample in 600:
		var rewards := KeepGoingRewards.new()
		state.keep_going_rewards = rewards
		rewards.roll_salt = sample
		for tier in 3:
			rewards.set_pool(tier, PackedStringArray([KeepGoingRewards.SATISFACTION]))
			var tower := tier + 2
			var count := rewards.preview_amount(tower - 1, false)
			if count < 2 or count > 4:
				state.free()
				return true
			counts[tier][count - 2] += 1
			rewards.keep_going(tower - 1, false)
			var original := PackedStringArray(["damage_common", "health_common", "glide_common",
				UpgradeCatalog.encode_weapon_offer(&"rifle_common", &"damage_common", &"crit_common"),
				UpgradeCatalog.ID_UNLOCK_LASER])
			state._offers[tower] = original
			state.pay_keep_going_arrival(tower, false)
			var cards := state.get_offers(tower)
			var changed := 0
			for i in cards.size():
				if cards[i] == original[i]:
					continue
				changed += 1
				if UpgradeCatalog.rarity_of(cards[i]) != expected[tier]:
					failed = true
				for part in UpgradeCatalog.weapon_parts(cards[i]):
					if UpgradeCatalog.rarity_of(part) != expected[tier]:
						failed = true
			if changed != count or cards[4] != original[4] or rewards.last_payout_amount != count:
				failed = true
	for row in counts:
		for frequency in row:
			if frequency < 150 or frequency > 250:
				failed = true
	print("Satisfaction Guaranteed counts for 2/3/4 cards: ", counts)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	rewards.keep_going(6, false)
	var promised := rewards.preview_amount(6, false)
	state._offers[7] = PackedStringArray(["", "", "", "", "health_common"])
	state.pay_keep_going_arrival(7, false)
	state.pay_keep_going_arrival(1001, true)
	state._offers[8] = PackedStringArray(["damage_common", "glide_common", "crit_common", "health_common"])
	state.pay_keep_going_arrival(8, false)
	if state.remaining_count(7) != 1 or not state.guarantee_summary.begins_with("%d RARE" % (promised - 1)):
		failed = true
	state.free()
	if failed:
		push_error("Guaranteed rarity, count, unlock or overflow mismatch")
	return failed


func _check_daylight_rewards() -> bool:
	var state := RunUpgradeState.new()
	var cycle := DayNightCycle.new()
	root.add_child(state)
	root.add_child(cycle)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	var failed := false
	for tier in 3:
		var pool: PackedStringArray = rewards._pools[tier]
		if (KeepGoingRewards.SOLAR_EXTENSION in pool) != (tier < 2) or KeepGoingRewards.ETERNAL_SUMMER not in pool:
			failed = true
		var id := KeepGoingRewards.SOLAR_EXTENSION if tier < 2 else KeepGoingRewards.ETERNAL_SUMMER
		rewards.set_pool(tier, PackedStringArray([id]))
		if rewards.icon_for(id) == null:
			failed = true
	# One second of normal daylight left. Bronze must add exactly 30 seconds.
	cycle._process(219.0)
	var sun := cycle.time_normalized
	rewards.keep_going(1, false)
	state.pay_keep_going_arrival(2, false)
	state.pay_keep_going_arrival(2, false)
	if cycle.time_normalized != sun:
		failed = true
	cycle._process(30.5)
	if cycle.is_night():
		failed = true
	cycle._process(1.0)
	if not cycle.is_night():
		failed = true
	# Silver at night and permanent gold should yield 240 * 1.15 + 60.
	for tower in [2, 3]:
		rewards.keep_going(tower, false)
		state.pay_keep_going_arrival(tower + 1, false)
	cycle._process(239.0)
	if not cycle.is_night():
		failed = true
	cycle._process(1.0)
	if cycle.is_night():
		failed = true
	cycle._process(335.0)
	if cycle.is_night():
		failed = true
	cycle._process(1.0)
	if not cycle.is_night():
		failed = true
	cycle.apply_difficulty_bonus(0.25)
	cycle.extend_daylight(30)
	cycle.skip_to_dawn()
	cycle.extend_daylight(60)
	# The 20-second spawn offset leaves 160 * 1.15 + 90 seconds.
	cycle._process(273.5)
	if cycle.is_night():
		failed = true
	cycle._process(1.0)
	if not cycle.is_night():
		failed = true
	cycle.extend_daylight(60)
	state.reset_run()
	cycle.skip_to_dawn()
	cycle._process(160.5)
	if not cycle.is_night():
		failed = true
	cycle.free()
	state.free()
	if failed:
		push_error("Daylight reward pools, timing, stacking or reset failed")
	return failed


func _check_permanent_rewards() -> bool:
	var state := RunUpgradeState.new()
	root.add_child(state)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	var failed := false
	var tower := 1
	for id in KeepGoingRewards.PERMANENT:
		if not rewards.lasts_entire_run(id) or rewards.icon_for(id) == null:
			failed = true
		var total := 0
		for tier in 3:
			rewards.set_pool(tier, PackedStringArray([id]))
			rewards.keep_going(tower, false)
			tower += 1
			total += KeepGoingRewards.PERMANENT[id][tier]
			if id == &"field_medic" and state.tower_healing(100, tower, false) != 100 + total:
				failed = true
			if state.pay_keep_going_arrival(tower, false) != id:
				failed = true
			state.pay_keep_going_arrival(tower, false)
			if state.permanent_bonuses.get(id, 0) != total:
				failed = true
	state._on_player_died(Vector3.ZERO)
	if not is_equal_approx(state.crit_chance_for(&"rifle"), 0.06) or state.tower_healing(100, 1002, true) != 160:
		failed = true
	if state.permanent_damage(100, 100, 100, true) != 165 or state.permanent_damage(100, 100, 100, false) != 135:
		failed = true
	if state.permanent_damage(100, 25, 100, false) != 100 or state.permanent_damage(100, 24, 100, true) != 160:
		failed = true
	state.reset_run()
	if not state.permanent_bonuses.is_empty() or state.crit_chance != 0.0 or state.tower_healing(100, 1, false) != 100:
		failed = true
	state.free()
	if failed:
		push_error("Permanent reward stacking, payout, damage thresholds or lifetime failed")
	return failed


func _check_second_opinion() -> bool:
	var state := RunUpgradeState.new()
	root.add_child(state)
	state.grant_weapon(UpgradeCatalog.FAMILY_RIFLE)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	rewards.roll_salt = 123
	var failed := false
	for tier in 3:
		var tower := tier + 2
		rewards.set_pool(tier, PackedStringArray([KeepGoingRewards.SECOND_OPINION]))
		rewards.keep_going(tower - 1, false)
		state.pay_keep_going_arrival(tower, false)
		if state.rerolls_left != tier + 1:
			failed = true
		state._offers[tower] = PackedStringArray(["damage_common", "health_uncommon",
			"glide_rare", "crit_epic", "steering_legendary", ""])
		for attempt in tier + 1:
			var before := state.get_offers(tower).duplicate()
			if not state.reroll_tower(tower):
				failed = true
			var after := state.get_offers(tower)
			for i in 5:
				var rarity := UpgradeCatalog.rarity_of(before[i])
				if UpgradeCatalog.rarity_of(after[i]) != rarity or UpgradeCatalog.family_of(before[i]) == UpgradeCatalog.family_of(after[i]):
					failed = true
				for part in UpgradeCatalog.weapon_parts(after[i]):
					if UpgradeCatalog.rarity_of(part) != rarity:
						failed = true
			if after[5] != "":
				failed = true
		if state.reroll_tower(tower) or state.rerolls_left != 0:
			failed = true
	rewards.set_pool(0, PackedStringArray([KeepGoingRewards.SECOND_OPINION]))
	rewards.keep_going(5, false)
	state.pay_keep_going_arrival(6, false)
	state.pay_keep_going_arrival(7, false)
	state._offers[7] = PackedStringArray(["damage_common", "health_uncommon",
		"glide_rare", "crit_epic", "steering_legendary", ""])
	if state.rerolls_left != 1 or not state.reroll_tower(7) or state.rerolls_left != 0:
		failed = true
	rewards.set_pool(1, PackedStringArray([KeepGoingRewards.SECOND_OPINION]))
	rewards.keep_going(7, false)
	state.pay_keep_going_arrival(8, false)
	rewards.set_pool(2, PackedStringArray([KeepGoingRewards.SECOND_OPINION]))
	rewards.keep_going(8, false)
	state.pay_keep_going_arrival(9, false)
	if state.rerolls_left != 5:
		failed = true
	state._on_player_died(Vector3.ZERO)
	if state.rerolls_left != 5:
		failed = true
	state.reset_run()
	if state.rerolls_left != 0:
		failed = true
	var locked := PackedStringArray(["", UpgradeCatalog.ID_UNLOCK_LASER])
	var families := UpgradeCatalog.eligible_shop_families(true, false)
	if UpgradeCatalog.reroll_shop(locked, families, RandomNumberGenerator.new()) != locked:
		failed = true
	state.free()
	if failed:
		push_error("Second Opinion changed rarity, locked slots or reroll limits")
	return failed


func _check_fortune() -> bool:
	var state := RunUpgradeState.new()
	root.add_child(state)
	var rewards: KeepGoingRewards = state.keep_going_rewards
	var failed := false
	state.luck_bonus = 2
	var world := LevelRun.world_seed()
	if world < 0:
		world = 42
	for tier in 3:
		var amount: int = [5, 10, 20][tier]
		rewards.set_pool(tier, PackedStringArray([KeepGoingRewards.FORTUNE]))
		rewards.keep_going(tier + 1, false)
		state.pay_keep_going_arrival(tier + 2, false)
		if state.fortune_used != amount or state.luck_bonus != 2:
			failed = true
		if state.get_offers(tier + 2) != UpgradeCatalog.roll_shop(world, tier + 2, 2 + amount):
			failed = true
	if state.get_offers(5) != UpgradeCatalog.roll_shop(world, 5, 2):
		failed = true
	rewards.keep_going(7, false)
	state.pay_keep_going_arrival(8, false)
	state.pay_keep_going_arrival(1004, true)
	state.pay_keep_going_arrival(5, false)
	if state.pending_fortune.size() != 1 or state.fortune_used != 0:
		failed = true
	state.pay_keep_going_arrival(10, false)
	if state.fortune_used != 5 or not state.pending_fortune.is_empty():
		failed = true
	state.free()
	if failed:
		push_error("Fortune should boost one fresh regular shop without changing permanent Luck")
	return failed


func _check_future_rewards() -> bool:
	var rewards := KeepGoingRewards.new()
	rewards.set_pool(1, PackedStringArray([KeepGoingRewards.VESTIGE]))
	rewards.set_pool(2, PackedStringArray([KeepGoingRewards.EXTRA_UPGRADE]))
	var silver := rewards.preview_amount(1, false, 2)
	var gold := rewards.preview_id(1, false, 3)
	if silver < 4 or not rewards.is_extra_upgrade(gold) or rewards.promise_tower() != -1:
		return true
	if rewards.preview_id(39, false, 2) != &"" or rewards.preview_id(1, true, 3) != &"":
		return true
	rewards.keep_going(1, false)
	rewards.arrive(2, false)
	if rewards.preview_amount(2, false) != silver or rewards.preview_id(2, false, 2) != gold:
		return true
	rewards.keep_going(2, false)
	rewards.arrive(3, false)
	return rewards.last_payout_amount != silver or rewards.preview_id(3, false) != gold


func _check_extra_upgrade() -> bool:
	var allowed := [[&"uncommon", &"rare"], [&"epic"], [&"epic", &"legendary"]]
	var counts := [0, 0, 0]
	for seed_value in 512:
		var rewards := KeepGoingRewards.new()
		rewards.set_upgrade_families(UpgradeCatalog.eligible_shop_families(true, true, true, true, true))
		rewards.roll_salt = seed_value
		for tier in 3:
			rewards.set_pool(tier, PackedStringArray([KeepGoingRewards.EXTRA_UPGRADE]))
			var tower := tier + 1
			var id := rewards.preview_id(tower, false)
			var rarity := UpgradeCatalog.rarity_of(id)
			if rarity not in allowed[tier] or not rewards.is_extra_upgrade(id):
				push_error("Invalid extra upgrade %s at tier %d" % [id, tier])
				return true
			if rarity == allowed[tier][0]:
				counts[tier] += 1
			if not ResourceLoader.exists(UpgradeCatalog.icon_path_for(id)):
				push_error("Missing rarity icon for %s" % id)
				return true
			rewards.keep_going(tower, false)
			if rewards.arrive(tower + 1, false) != id:
				push_error("Extra upgrade changed on arrival")
				return true
	for tier in [0, 2]:
		if counts[tier] < 205 or counts[tier] > 307:
			push_error("Expected an even rarity split, got %s" % str(counts))
			return true
	var state := RunUpgradeState.new()
	root.add_child(state)
	var roller: KeepGoingRewards = state.keep_going_rewards
	roller.set_pool(0, PackedStringArray([KeepGoingRewards.EXTRA_UPGRADE]))
	roller.set_upgrade_families([UpgradeCatalog.FAMILY_DAMAGE])
	var preview := roller.preview_id(1, false)
	var offers := state.get_offers(2).duplicate()
	roller.keep_going(1, false)
	state.pay_keep_going_arrival(2, false)
	state.pay_keep_going_arrival(2, false)
	var expected := UpgradeCatalog.damage_percent(UpgradeCatalog.rarity_of(preview))
	var ok := is_equal_approx(state.damage_bonus, expected) and state.get_offers(2) == offers
	root.remove_child(state)
	state.free()
	if not ok:
		push_error("Expected one automatic damage bonus and unchanged tower offers")
	return not ok


func _check_vestige_reward() -> bool:
	var rewards: KeepGoingRewards = KeepGoingRewardsScript.new()
	rewards.set_pool(0, PackedStringArray([KeepGoingRewards.VESTIGE]))
	if rewards.preview_id(1, false) != KeepGoingRewards.VESTIGE:
		push_error("a vestige-only pool should show the vestige reward")
		return true
	if rewards.icon_for(KeepGoingRewards.VESTIGE) == null:
		push_error("the vestige reward should have its crystal icon")
		return true
	if rewards.amount_for(&"bronze_a", KeepGoingRewards.TIER_BRONZE) != 0:
		push_error("an unknown reward should pay nothing")
		return true
	if not _covers_choices(rewards, KeepGoingRewards.TIER_BRONZE, [1, 2, 3]):
		push_error("bronze vestige should pay 1, 2, or 3 with each amount appearing")
		return true
	if not _covers_choices(rewards, KeepGoingRewards.TIER_SILVER, [4, 5, 6]):
		push_error("silver vestige should pay 4, 5, or 6 with each amount appearing")
		return true
	for _i in 20:
		if rewards.amount_for(KeepGoingRewards.VESTIGE, KeepGoingRewards.TIER_GOLD) != 10:
			push_error("gold vestige should always pay 10")
			return true
	var shown := rewards.preview_amount(8, false)
	if shown < 1 or shown > 3:
		push_error("the bronze square should show 1, 2, or 3 vestiges")
		return true
	if rewards.preview_amount(8, false) != shown:
		push_error("the shown vestige count should stay put")
		return true
	rewards.keep_going(8, false)
	if rewards.arrive(9, false) != KeepGoingRewards.VESTIGE:
		push_error("arrival should pay the promised vestige reward")
		return true
	if rewards.last_payout_amount != shown:
		push_error("arrival should pay the vestige count shown on the square")
		return true
	if rewards.paid_id(9, KeepGoingRewards.TIER_BRONZE, false) != KeepGoingRewards.VESTIGE:
		push_error("the paid bronze square should keep its vestige icon")
		return true
	if rewards.shown_tier(9, false) != KeepGoingRewards.TIER_SILVER:
		push_error("paying bronze vestige should reveal silver")
		return true
	return false


func _covers_choices(rewards: KeepGoingRewards, tier: int, choices: Array) -> bool:
	var seen := {}
	for _i in 90:
		var amount := rewards.amount_for(KeepGoingRewards.VESTIGE, tier)
		if not choices.has(amount):
			return false
		seen[amount] = true
	for choice in choices:
		if not seen.has(choice):
			return false
	return true


func _check_icons_only_when_registered() -> bool:
	var rewards := _fresh()
	var id := rewards.preview_id(1, false)
	if rewards.icon_for(id) != null:
		push_error("a reward should have no icon until one is registered")
		return true
	var texture := PlaceholderTexture2D.new()
	rewards.register_icon(id, texture)
	if rewards.icon_for(id) != texture:
		push_error("a registered reward icon should be returned")
		return true
	if rewards.icon_for(&"missing") != null:
		push_error("an unknown reward should have no icon")
		return true
	return false
