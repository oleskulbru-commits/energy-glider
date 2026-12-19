extends SceneTree

var failed := false


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _run() -> void:
	var state := RunUpgradeState.new()
	var health := PlayerHealth.new()
	root.add_child(state)
	root.add_child(health)
	var bonus := state.combat_bonus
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
			check(bonus.kind == id and bonus.power == bonus.VALUES[id][tier], "Incorrect tier")
		state.pay_keep_going_arrival(5, false)
		check(bonus.kind == &"", "Bonus did not expire")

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
	bonus.activate(&"vampirism", 2)
	for i in 10:
		bonus.on_kill(self, Vector3.ZERO, &"rifle", 100)
	check(health.current == 12 and bonus.kills == 0, "Vampirism")
	seed(841)
	for id in [&"double_trouble", &"phantom"]:
		for tier in 3:
			bonus.activate(id, tier)
			var hits := 0
			for i in 10000:
				if bonus.extra_attack() or bonus.incoming(10) == 0:
					hits += 1
			check(absf(hits / 100.0 - bonus.power) < 2.0, String(id))
	for tier in 3:
		bonus.activate(&"chain_reaction", tier)
		check(bonus.power == [30, 60, 100][tier], "Chain Reaction chance")
		check(bonus.blast_damage(200) == [60, 100, 140][tier], "Chain Reaction damage")
	var enemies: Array[SwarmPill] = []
	for x in [0, 7, 14, 30]:
		var enemy := SwarmPill.new()
		root.add_child(enemy)
		enemy.position.x = x
		enemy._max_health = 40 if x == 7 else 100
		enemy._hp = 15 if x == 0 else enemy._max_health
		enemies.append(enemy)
	enemies[0].take_damage(15, Vector3.ZERO, false, 0, &"rifle")
	check(not enemies[1].is_alive() and enemies[2].get_health() == 72, "Secondary blast uses 40 max HP")
	check(enemies[3].get_health() == 100, "Chain Reaction range")
	state._on_player_died(Vector3.ZERO)
	check(bonus.kind == &"", "Death did not clear bonus")
	if not failed:
		print("Combat bonus verification passed")
	quit(1 if failed else 0)
