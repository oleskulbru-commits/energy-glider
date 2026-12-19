extends SceneTree

const KeepGoingRewardsScript = preload("res://scripts/game/keep_going_rewards.gd")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failed := false
	failed = _check_pay_reveal_and_gold() or failed
	failed = _check_wait_keeps_rolls() or failed
	failed = _check_retry_preserves_rewards() or failed
	failed = _check_bonus_towers() or failed
	failed = _check_vestige_reward() or failed
	failed = _check_extra_upgrade() or failed
	failed = _check_future_rewards() or failed
	failed = _check_wild_regeneration() or failed
	failed = _check_shield() or failed
	failed = _check_icons_only_when_registered() or failed
	if failed:
		push_error("Keep Going reward verification failed")
		quit(1)
		return
	print("Keep Going reward verification passed")
	quit(0)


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
	var before := health.current
	health._process(6.0)
	if health.current != before or state.wild_regen_hp != 0:
		failed = true
	rewards.keep_going(5, false)
	state.pay_keep_going_arrival(6, false)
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
