extends RefCounted

const ATLAS := preload("res://assets/ui/upgrade_menu/combat_bonuses.svg")
const BLAST_RADIUS := 8.0
const BLAST_PERCENT := [30, 50, 70]
# Values are percentages except protection (seconds).
const VALUES := {
	&"overdrive": [25, 40, 60],
	&"double_trouble": [15, 30, 50],
	&"executioner": [10, 15, 25],
	&"chain_reaction": [30, 60, 100],
	&"berserker": [5, 8, 12],
	&"phantom": [15, 25, 35],
	&"ironclad": [15, 25, 40],
	&"emergency_protocol": [0.5, 1.0, 1.5],
	&"overcharged_thrusters": [15, 25, 40],
}
const DESCRIPTIONS := {
	&"overdrive": "Attack %s%% faster.",
	&"double_trouble": "%s%% chance to fire an extra attack.",
	&"executioner": "Finish enemies below %s%% HP on hit.\nBosses are immune to Executioner.",
	&"chain_reaction": "%s%% chance for slain enemies to explode,\ndealing %d%% of their max HP as damage\nto enemies within %d m.",
	&"berserker": "Deal %s%% more damage for every\n10%% of your missing health.",
	&"phantom": "%s%% chance to dodge incoming damage.",
	&"ironclad": "Take %s%% less damage.",
	&"emergency_protocol": "After taking damage, become\ninvulnerable for %s s.",
	&"overcharged_thrusters": "Boost %s%% longer on the same charge.",
}

var powers: Dictionary[StringName, float] = {}
var immunity := 0.0
var _blocked_fraction := 0
var _blast_percent := 0
var _explosions: Array[Dictionary] = []
var _resolving := false


static func describe(id: StringName, tier: int) -> String:
	var value := str(VALUES[id][tier])
	if id == &"chain_reaction":
		return DESCRIPTIONS[id] % [value, BLAST_PERCENT[tier], int(BLAST_RADIUS)]
	return DESCRIPTIONS[id] % value


func clear() -> void:
	powers.clear()
	immunity = 0.0
	_blocked_fraction = 0
	_blast_percent = 0
	_explosions.clear()


func expire(id: StringName) -> void:
	powers.erase(id)
	match id:
		&"emergency_protocol": immunity = 0.0
		&"ironclad": _blocked_fraction = 0
		&"chain_reaction": _blast_percent = 0


func activate(id: StringName, tier: int) -> void:
	powers[id] = maxf(powers.get(id, 0.0), VALUES[id][tier])
	if id == &"chain_reaction":
		_blast_percent = maxi(_blast_percent, BLAST_PERCENT[tier])


func hud_text(kind: StringName) -> String:
	if not powers.has(kind):
		return ""
	var power := powers[kind]
	var detail := "%d%%" % int(power)
	if kind == &"emergency_protocol":
		detail = "%.1fs" % power
	elif kind == &"overcharged_thrusters":
		return "Boost Duration   +" + detail
	return String(kind).capitalize() + "   " + detail


func boost_duration_multiplier() -> float:
	return 1.0 + powers.get(&"overcharged_thrusters", 0.0) / 100.0


func attack_rate() -> float:
	return 1.0 + powers.get(&"overdrive", 0.0) / 100.0


func extra_attack() -> bool:
	return powers.has(&"double_trouble") and randi_range(1, 100) <= powers[&"double_trouble"]


func incoming(amount: int) -> int:
	if immunity > 0.0 or (powers.has(&"phantom") and randi_range(1, 100) <= powers[&"phantom"]):
		return 0
	if powers.has(&"ironclad"):
		# Carry fractional prevention across hits so even 1 HP hits count.
		_blocked_fraction += amount * int(powers[&"ironclad"])
		amount -= floori(_blocked_fraction / 100.0)
		_blocked_fraction %= 100
	if amount > 0 and powers.has(&"emergency_protocol"):
		immunity = powers[&"emergency_protocol"]
	return amount


func outgoing(tree: SceneTree, amount: int, hp: int, cap: int, is_boss := false) -> int:
	if powers.has(&"berserker"):
		var health := tree.get_first_node_in_group("player_health") as PlayerHealth
		if health != null:
			var maximum := health.get_max()
			var steps := floori(10.0 * (maximum - health.current) / maximum)
			amount = roundi(amount * (1.0 + steps * powers[&"berserker"] / 100.0))
	if powers.has(&"executioner") and not is_boss and (hp - amount) * 100 < cap * powers[&"executioner"]:
		return maxi(hp, amount)
	return amount


func blast_damage(max_hp: int) -> int:
	return maxi(1, roundi(max_hp * _blast_percent / 100.0))


func on_kill(tree: SceneTree, origin: Vector3, weapon: StringName, max_hp: int) -> void:
	if not powers.has(&"chain_reaction") or randi_range(1, 100) > powers[&"chain_reaction"]:
		return
	# Secondary kills append to the same work list instead of recursing.
	_explosions.append({"center": origin, "damage": blast_damage(max_hp)})
	if _resolving:
		return
	_resolving = true
	var targets := tree.get_nodes_in_group("swarm_pill")
	var grid: WeaponTargeting.NearbyTargets
	var first := true
	while not _explosions.is_empty():
		var blast: Dictionary = _explosions.pop_back()
		var center: Vector3 = blast.center
		AerialExplosionVfx.spawn_chain_flash(tree, center)
		var nearby := grid.near(center) if grid != null else targets
		for enemy in nearby:
			if not is_instance_valid(enemy) or not enemy is SwarmPill or enemy.is_queued_for_deletion():
				continue
			if not enemy.is_alive() or enemy is SunEaterFinger:
				continue
			if enemy.within_blast(center, BLAST_RADIUS):
				enemy.take_damage(blast.damage, Vector3.ZERO, false, 0.0, weapon)
		# Skip building an index for a single kill. Remove the first wave of
		# casualties once, before processing secondary blasts in original order.
		if first and not _explosions.is_empty():
			first = false
			targets = targets.filter(func(node: Node) -> bool:
				return is_instance_valid(node) and node is SwarmPill and node.is_alive()
			)
			if targets.size() >= WeaponTargeting.NearbyTargets.MIN_TARGETS and _explosions.size() > 1:
				grid = WeaponTargeting.NearbyTargets.new(targets, BLAST_RADIUS)
	_resolving = false
