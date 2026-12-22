extends SceneTree

const RunRandom := preload("res://scripts/game/run_random.gd")

var failed := false


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _check_thrusters(state: RunUpgradeState) -> void:
	var glider := preload("res://scenes/player/glider.tscn").instantiate() as GliderPlayer
	var controls := GliderInput.new()
	controls.name = "GliderInput"
	glider.add_child(controls)
	root.add_child(glider)
	glider.set_boost_unlocked(true)
	Input.action_press("boost")
	check(glider._is_boost_active(), "Test glider must be boosting")
	var rewards := KeepGoingRewards.new()
	state.keep_going_rewards = rewards
	for tier in 3:
		rewards.set_pool(tier, PackedStringArray(["overcharged_thrusters"]))
		rewards.keep_going(tier + 1, false)
		state.pay_keep_going_arrival(tier + 2, false)
		var seconds: float = [5.75, 6.25, 7.0][tier]
		glider._charge = GliderPlayer.CHARGE_MAX
		glider._update_charge(seconds * 0.5)
		check(is_equal_approx(glider.get_charge_ratio(), 0.5), "Boost duration tier %d" % tier)
	for tower in [5, 6, 7]:
		state.pay_keep_going_arrival(tower, false)
	glider._charge = GliderPlayer.CHARGE_MAX
	glider._update_charge(2.5)
	check(is_equal_approx(glider.get_charge_ratio(), 0.5), "Boost duration after expiry")
	Input.action_release("boost")
	glider.free()


func _run() -> void:
	var state := RunUpgradeState.new()
	var health := PlayerHealth.new()
	root.add_child(state)
	root.add_child(health)
	var bonus := state.combat_bonus
	_check_thrusters(state)
	for id in KeepGoingRewards.CombatBonus.VALUES:
		var rewards := KeepGoingRewards.new()
		state.keep_going_rewards = rewards
		for tier in 3:
			rewards.set_pool(tier, PackedStringArray([id]))
			check(rewards.icon_for(id) != null, "Missing icon for " + String(id))
			check(rewards.offer_tip(id, 0, 1, tier).contains(String(id).capitalize()), "Missing title")
			rewards.keep_going(tier + 1, false)
			state.pay_keep_going_arrival(tier + 2, false)
			state.pay_keep_going_arrival(1002, true)
			check(bonus.powers.get(id) == bonus.VALUES[id][tier], "Incorrect tier")
			check(state.duration_text(id) == "3 levels", "Repeat must refresh duration")
		state.pay_keep_going_arrival(5, false)
		state.pay_keep_going_arrival(5, false)
		check(state.duration_text(id) == "2 levels", "Reopening should not consume a level")
		state.pay_keep_going_arrival(6, false)
		check(state.duration_text(id) == "1 level", "Last level missing")
		state.pay_keep_going_arrival(7, false)
		check(bonus.powers.is_empty(), "Bonus did not expire")

	var row := KeepGoingRewards.new()
	state.keep_going_rewards = row
	var effects := [&"overdrive", &"ironclad", &"executioner"]
	for i in 3:
		row.set_pool(i, PackedStringArray([effects[i]]))
		row.keep_going(i + 1, false)
		state.pay_keep_going_arrival(i + 2, false)
	check(bonus.attack_rate() == 1.25 and bonus.incoming(100) == 75 and bonus.outgoing(self, 1, 20, 100) == 20, "Concurrent effects")
	for i in 3:
		state.pay_keep_going_arrival(i + 5, false)
		check(not bonus.powers.has(effects[i]) and bonus.powers.size() == 2 - i, "Independent expiry")

	bonus.activate(&"overdrive", 2)
	check(is_equal_approx(bonus.attack_rate(), 1.6), "Overdrive")
	bonus.activate(&"executioner", 1)
	check(bonus.outgoing(self, 5, 20, 100) == 5, "Executioner boundary")
	check(bonus.outgoing(self, 6, 20, 100) == 20, "Executioner")
	var boss := preload("res://scenes/enemies/sun_eater.tscn").instantiate() as SunEater
	root.add_child(boss)
	boss.configure_encounter(5, 1000)
	boss._hp = 90
	for tier in 3:
		bonus.activate(&"executioner", tier)
		boss.take_damage(1, Vector3.ZERO, false, 0.0, &"rifle")
		boss.apply_finger_hit(2, Vector3.ZERO, true, &"rifle")
		check(boss.get_health() == 90 - 3 * (tier + 1), "Executioner must spare bosses")
	boss.free()
	health.current = 25
	bonus.activate(&"berserker", 2)
	check(bonus.outgoing(self, 100, 500, 500) == 160, "Berserker")
	bonus.activate(&"ironclad", 0)
	for i in 20:
		health.take_damage(1)
	check(health.current == 8, "Ironclad small hits")
	bonus.activate(&"emergency_protocol", 1)
	health.take_damage(1)
	health._process(0.9)
	health.take_damage(100)
	check(health.current == 7, "Emergency Protocol")
	health._process(0.2)
	health.take_damage(1)
	check(health.current == 6, "Emergency Protocol expiry")
	bonus.clear()
	var lifesteal := KeepGoingRewards.new()
	state.keep_going_rewards = lifesteal
	var target := SwarmPill.new()
	root.add_child(target)
	target._max_health = 300
	target._hp = 300
	for tier in 3:
		lifesteal.set_pool(tier, PackedStringArray([&"vampirism"]))
		lifesteal.keep_going(tier + 1, false)
		state.pay_keep_going_arrival(tier + 2, false)
		var before := health.current
		var total: int = [1, 4, 9][tier]
		target.take_damage(99, Vector3.ZERO, false, 0, &"laser")
		check(health.current == before + total - 1, "Vampirism fractional healing")
		target.take_damage(1 if tier < 2 else 500, Vector3.ZERO, true, 0, &"rifle")
		check(health.current == before + total, "Vampirism stacking and overkill")
	state.pay_keep_going_arrival(5, false)
	state.pay_keep_going_arrival(6, false)
	state.pay_keep_going_arrival(7, false)
	var second_boss := preload("res://scenes/enemies/sun_eater.tscn").instantiate() as SunEater
	root.add_child(second_boss)
	second_boss.configure_encounter(5, 1000)
	second_boss._hp = 500
	var before_boss := health.current
	second_boss.take_damage(50, Vector3.ZERO, false, 0, &"rifle")
	second_boss.apply_finger_hit(50, Vector3.ZERO, true, &"tesla")
	check(health.current == before_boss + 9, "Vampirism on boss and redirected hits")
	second_boss.free()
	RunRandom.combat.seed = 841
	var loot_state := RunRandom.loot.state
	var effects_state := RunRandom.effects.state
	for id in [&"double_trouble", &"phantom"]:
		bonus.clear()
		for tier in 3:
			bonus.activate(id, tier)
			var hits := 0
			for i in 10000:
				if bonus.extra_attack() or bonus.incoming(10) == 0:
					hits += 1
			check(absf(hits / 100.0 - bonus.powers[id]) < 2.0, String(id))
	check(RunRandom.loot.state == loot_state and RunRandom.effects.state == effects_state,
		"Extra attacks and dodges should only advance the combat stream")
	bonus.clear()
	for tier in 3:
		bonus.activate(&"chain_reaction", tier)
		check(bonus.powers[&"chain_reaction"] == [30, 60, 100][tier], "Chain Reaction chance")
		check(bonus.blast_damage(200) == [60, 100, 140][tier], "Chain Reaction damage")
	var enemies: Array[SwarmPill] = []
	for x in [0, 7, 14, 30]:
		var enemy := SwarmPill.new()
		root.add_child(enemy)
		enemy.position.x = x
		enemy._max_health = 40 if x == 7 else 100
		enemy._hp = 15 if x == 0 else enemy._max_health
		enemies.append(enemy)
	var before_chain := health.current
	var expected := RandomNumberGenerator.new()
	expected.state = RunRandom.combat.state
	# The primary kill and the secondary kill each roll Chain Reaction once.
	for kill in 2:
		expected.randi_range(1, 100)
	enemies[0].take_damage(15, Vector3.ZERO, false, 0, &"rifle")
	check(RunRandom.combat.state == expected.state, "Chain flashes changed the next combat roll")
	check(health.current == before_chain + 7, "Vampirism on 83 damage including secondary blasts")
	check(not enemies[1].is_alive() and enemies[2].get_health() == 72, "Secondary blast uses 40 max HP")
	check(enemies[3].get_health() == 100, "Chain Reaction range")
	_check_chain_survivors(expected, 200.0, 6)
	_check_chain_survivors(expected, 400.0, WeaponTargeting.NearbyTargets.MIN_TARGETS + 5)
	state._on_player_died(Vector3.ZERO)
	check(bonus.powers.is_empty(), "Death did not clear bonus")
	check(state.permanent_bonuses.get(&"vampirism") == 9, "Death removed permanent Vampirism")
	state.reset_run()
	check(state._vampirism_remainder == 0, "New run kept fractional healing")
	if not failed:
		print("Combat bonus verification passed")
	quit(1 if failed else 0)


# The first blast kills both neighbors. Subsequent blasts travel down
# the line, with enough survivors in the larger case to use the grid.
func _check_chain_survivors(expected: RandomNumberGenerator, z: float, count: int) -> void:
	var line: Array[SwarmPill] = []
	for i in count:
		var victim := SwarmPill.new()
		root.add_child(victim)
		victim.position = Vector3(i * 7, 0, z)
		victim._max_health = 100
		victim._hp = 10 if i < 5 else 100
		line.append(victim)
	line[1].take_damage(10, Vector3.ZERO, false, 0, &"rifle")
	for i in 5:
		check(not line[i].is_alive(), "Chain skipped enemy %d" % i)
		expected.randi_range(1, 100)
	check(line[5].get_health() == 30, "Last blast missed or double-hit the survivor")
	for i in range(6, count):
		check(line[i].get_health() == 100, "Chain reached a distant enemy")
	check(RunRandom.combat.state == expected.state, "Expected one combat roll per chain kill")
