class_name KeepGoingRewards
extends RefCounted

## Bronze, silver, then gold on west towers. Keep Going promises the shown
## reward at the next tower. Arrival pays it and reveals the next tier.
## Wait drops the promise and returns the streak to bronze. Try Again
## preserves the current reward row even when the player returns to spawn.

const TIER_BRONZE := 0
const TIER_SILVER := 1
const TIER_GOLD := 2
const TIER_COUNT := 3
const FIRST_TOWER := 1
const LAST_TOWER := 40
const VESTIGE := &"vestige"
const EXTRA_UPGRADE := &"extra_upgrade"
const FORTUNE := &"fortune"
const SECOND_OPINION := &"second_opinion"
const SATISFACTION := &"satisfaction_guaranteed"
const EXTRA_CHOICES := &"extra_choices"
const SOLAR_EXTENSION := &"solar_extension"
const SOLAR_SECONDS := [30, 60]
const ETERNAL_SUMMER := &"eternal_summer"
const GUARANTEED_RARITIES := [UpgradeCatalog.RARITY_RARE, UpgradeCatalog.RARITY_EPIC, UpgradeCatalog.RARITY_LEGENDARY]
const PERMANENT := {
	&"vampirism": [1, 3, 5],
	&"critical_eye": [1, 2, 3],
	&"giant_slayer": [5, 10, 15],
	&"first_strike": [5, 10, 20],
	&"finisher": [5, 10, 15],
	&"field_medic": [10, 20, 30],
	ETERNAL_SUMMER: [5, 10, 15],
}
const PERMANENT_TEXT := {
	&"vampirism": "Heal for %d%% of all damage dealt.\nStacks with other Vampirism rewards.",
	&"critical_eye": "Gain +%d%% critical hit chance.",
	&"giant_slayer": "Deal %d%% more damage to bosses.",
	&"first_strike": "Deal %d%% more damage to enemies at full HP.",
	&"finisher": "Deal %d%% more damage to enemies below 25%% HP.",
	&"field_medic": "Restore %d%% more HP at towers.",
	ETERNAL_SUMMER: "Starting next dawn, each day lasts %d%% longer.",
}
const FORTUNE_LUCK := [5, 10, 20]
const CombatBonus := preload("res://scripts/game/combat_bonus.gd")
const SHIELD_IDS := [&"shield_bronze", &"shield_silver", &"shield_gold"]
const SHIELD_ICONS := [
	preload("res://assets/ui/upgrade_menu/shield_bronze.png"),
	preload("res://assets/ui/upgrade_menu/shield_silver.png"),
	preload("res://assets/ui/upgrade_menu/shield_gold.png"),
]
const SHIELD_HP := 25
const TEMPORARY_LEVELS := 3
const TIER_COLORS := [Color("ee9960"), Color("c3d7ef"), Color("ffc653")]
const WILD_IDS := [&"wild_bronze", &"wild_silver", &"wild_gold"]
const WILD_HP := {&"wild_bronze": 6, &"wild_silver": 8, &"wild_gold": 10}
const WILD_ICONS := [
	preload("res://assets/ui/upgrade_menu/wild_bronze.png"),
	preload("res://assets/ui/upgrade_menu/wild_silver.png"),
	preload("res://assets/ui/upgrade_menu/wild_gold.png"),
]
const VESTIGE_ICON := preload("res://assets/ui/upgrade_menu/reward_vestige.jpg")

var roll_salt := 0
var applied: Array[StringName] = []
var last_payout_amount := 0

var _streak := TIER_BRONZE
var _claimed := {}
var new_row_pending := true
var _promise_tower := -1
var _promise_tier := -1
var _promise_id := StringName()
var _rolls: Dictionary = {}
var _amounts: Dictionary = {}
var _upgrade_ids := {}
var _families := UpgradeCatalog.eligible_shop_families(false, false)
var _pools: Array[PackedStringArray] = [
	PackedStringArray(),
	PackedStringArray(),
	PackedStringArray(),
]
var _icons: Dictionary = {}
var _reward_names := {VESTIGE: "Vestige"}
var _retry_pending := false


func _init() -> void:
	roll_salt = randi()
	# Keep the SVG column order independent of reward duration.
	var combat_ids := PackedStringArray([
		"overdrive", "double_trouble", "executioner", "chain_reaction", "berserker",
		"phantom", "ironclad", "vampirism", "emergency_protocol", FORTUNE, SECOND_OPINION,
		"critical_eye", "giant_slayer", "first_strike", "finisher", "field_medic",
		ETERNAL_SUMMER, SATISFACTION, EXTRA_CHOICES, SOLAR_EXTENSION,
		"overcharged_thrusters",
	])
	for i in combat_ids.size():
		var icon := AtlasTexture.new()
		icon.atlas = CombatBonus.ATLAS
		icon.region = Rect2(i * 128, 0, 128, 128)
		icon.filter_clip = true
		register_icon(combat_ids[i], icon)
	for tier in TIER_COUNT:
		var pool := PackedStringArray([VESTIGE, EXTRA_UPGRADE, WILD_IDS[tier], SHIELD_IDS[tier]]) + combat_ids
		if tier == TIER_GOLD:
			pool.erase(SOLAR_EXTENSION)
		set_pool(tier, pool)
		register_icon(SHIELD_IDS[tier], SHIELD_ICONS[tier])
		register_icon(WILD_IDS[tier], WILD_ICONS[tier])
	register_icon(VESTIGE, VESTIGE_ICON)


func set_pool(tier: int, ids: PackedStringArray) -> void:
	if tier < 0 or tier >= TIER_COUNT:
		return
	_pools[tier] = ids


func register_icon(id: StringName, texture: Texture2D, display_name := "") -> void:
	if id == &"" or texture == null:
		return
	_icons[id] = texture
	if not display_name.is_empty():
		_reward_names[id] = display_name


func offer_tip(id: StringName, amount: int, steps := 1, tier := -1) -> String:
	var when_text := 'Choose "Keep going" and reach the next tower to get:' if steps == 1 else "Choose Keep Going for %d towers in a row." % steps
	return when_text + "\n" + _reward_description(id, amount, tier if tier >= 0 else _streak + steps - 1)


func _reward_description(id: StringName, amount: int, tier: int) -> String:
	if id == SOLAR_EXTENSION:
		return "Solar Extension\nGain %d extra seconds of daylight.\nAt night, applies to the next day." % SOLAR_SECONDS[tier]
	if id == EXTRA_CHOICES:
		return "Extra Upgrade\nChoose %d upgrades instead of one." % amount
	if id == SATISFACTION:
		return "Satisfaction Guaranteed\n%d guaranteed %s upgrades.\nOther cards roll normally." % [
			amount, String(GUARANTEED_RARITIES[tier]).capitalize()]
	if PERMANENT.has(id):
		var effect: String = PERMANENT_TEXT[id] % PERMANENT[id][tier]
		return "%s\n%s\nLasts entire run" % [String(id).capitalize(), effect]
	if id == FORTUNE:
		return "Fortune   /   +%d Luck\nApplies once to the next new set of cards\nat a non-boss westbound tower." % FORTUNE_LUCK[tier]
	if id == SECOND_OPINION:
		var count := tier + 1
		return "Second Opinion   /   %s\nReroll all upgrades at this tower.\nEach card keeps its rarity.\nWeapon unlocks stay in place." % (
			"1 reroll" if count == 1 else "%d rerolls" % count)
	if CombatBonus.VALUES.has(id):
		var effect := CombatBonus.describe(id, tier)
		return "%s\n%s\nLasts %d levels." % [String(id).capitalize(), effect, TEMPORARY_LEVELS]
	var charges := SHIELD_IDS.find(id) + 1
	if charges > 0:
		return "Shockwave Shield   /   %s\nSurvive a lethal hit with %d HP and\nblast enemies away with a shockwave.\nLasts %d levels or until depleted." % [
			"1 charge" if charges == 1 else "%d charges" % charges, SHIELD_HP, TEMPORARY_LEVELS]
	if WILD_HP.has(id):
		return "Wild Regeneration\nRestore %d HP every 3 seconds.\nPersists through damage.\nLasts %d levels." % [WILD_HP[id], TEMPORARY_LEVELS]
	if is_extra_upgrade(id):
		return "Bonus Upgrade   /   %s\n%s" % [
			UpgradeCatalog.rarity_display_name(id), UpgradeCatalog.display_name(id)]
	var title: String = _reward_names.get(id, String(id).capitalize())
	var prefix := "%d " % amount if amount > 0 else ""
	return prefix + title


func icon_for(id: StringName) -> Texture2D:
	if is_extra_upgrade(id):
		return UpgradeCatalog.icon_for(id)
	return _icons.get(id) as Texture2D


func lasts_entire_run(id: StringName) -> bool:
	return PERMANENT.has(id) or is_extra_upgrade(id)


func is_extra_upgrade(id: StringName) -> bool:
	return _upgrade_ids.has(id)


func set_upgrade_families(families: Array[StringName]) -> void:
	# Weapon cards are bundles. This reward grants one individual stat.
	_families.clear()
	for family in families:
		if not UpgradeCatalog.is_weapon_family(family):
			_families.append(family)


func _roll_upgrade(tier: int, rng: RandomNumberGenerator) -> StringName:
	var rarity := UpgradeCatalog.RARITY_EPIC
	if tier == TIER_BRONZE:
		rarity = UpgradeCatalog.RARITY_UNCOMMON if rng.randi_range(0, 1) == 0 else UpgradeCatalog.RARITY_RARE
	elif tier == TIER_GOLD and rng.randi_range(0, 1) == 1:
		rarity = UpgradeCatalog.RARITY_LEGENDARY
	var family := _families[rng.randi_range(0, _families.size() - 1)]
	var id := UpgradeCatalog.make_id(family, rarity)
	_upgrade_ids[id] = true
	return id


func note_death() -> void:
	_retry_pending = _promise_tower >= 0
	last_payout_amount = 0


func _resume_row(tower_index: int) -> void:
	_retry_pending = false
	if _promise_tower == tower_index:
		return
	# Carry the exact offers forward from the previous life. Keep Going
	# will commit the first one to the next tower from this new position.
	for tier in range(_streak, TIER_COUNT):
		var offset := tier - _streak
		var previous := _roll_key(_promise_tower + offset, tier)
		var destination := _roll_key(tower_index + 1 + offset, tier)
		if _rolls.has(previous):
			_rolls[destination] = _rolls[previous]
			_amounts[destination] = _amounts.get(previous, 0)
	_clear_promise()


func streak() -> int:
	return _streak


func incoming_field_medic(tower_index: int, is_bonus: bool) -> int:
	# Visit healing is resolved immediately before the menu pays the reward.
	if not is_bonus and _promise_tower == tower_index and _promise_id == &"field_medic":
		return PERMANENT[&"field_medic"][_promise_tier]
	return 0


func promise_tower() -> int:
	return _promise_tower


func arrive(tower_index: int, is_bonus: bool) -> StringName:
	last_payout_amount = 0
	if not _is_west_tower(tower_index, is_bonus):
		return &""
	if _retry_pending:
		_resume_row(tower_index)
	if _promise_tower != tower_index:
		return &""
	var paid := _promise_id
	var paid_tier := _promise_tier
	_clear_promise()
	apply(paid, paid_tier, tower_index)
	_claimed[paid_tier] = {"id": paid, "amount": last_payout_amount}
	if paid_tier >= TIER_GOLD:
		_claimed.clear()
		_streak = TIER_BRONZE
	else:
		_streak = paid_tier + 1
	return paid


func preview_id(tower_index: int, is_bonus: bool, steps := 1) -> StringName:
	var tier := shown_tier(tower_index, is_bonus)
	if tier < 0 or steps < 1 or tier + steps > TIER_COUNT or tower_index + steps > LAST_TOWER:
		return &""
	# Cache each preview under the same destination and tier used on arrival.
	return _roll(tower_index + steps, tier + steps - 1)


func preview_amount(tower_index: int, is_bonus: bool, steps := 1) -> int:
	if preview_id(tower_index, is_bonus, steps) == &"":
		return 0
	return int(_amounts.get(_roll_key(tower_index + steps, _streak + steps - 1), 0))


func paid_id(tower_index: int, tier: int, is_bonus: bool) -> StringName:
	if not _is_west_tower(tower_index, is_bonus):
		return &""
	if tier < 0 or tier >= _streak:
		return &""
	# After a retry the current tower no longer tells us where we earned it.
	return _claimed[tier].id if _claimed.has(tier) else &""


func claimed_tip(tier: int) -> String:
	if not _claimed.has(tier):
		return ""
	var reward: Dictionary = _claimed[tier]
	return _reward_description(reward.id, reward.amount, tier)


func shown_tier(tower_index: int, is_bonus: bool) -> int:
	if not _is_west_tower(tower_index, is_bonus):
		return -1
	if tower_index >= LAST_TOWER:
		return -1
	return _streak


func keep_going(tower_index: int, is_bonus: bool) -> void:
	var tier := shown_tier(tower_index, is_bonus)
	if tier < 0:
		return
	var pay_at := tower_index + 1
	new_row_pending = false
	_promise_tower = pay_at
	_promise_tier = tier
	_promise_id = _roll(pay_at, tier)


func wait_until_dawn() -> void:
	new_row_pending = true
	_clear_promise()
	_claimed.clear()
	_streak = TIER_BRONZE


func peek_roll(pay_tower: int, tier: int) -> StringName:
	return _rolls.get(_roll_key(pay_tower, tier), &"") as StringName


func apply(id: StringName, tier: int = -1, pay_tower: int = -1) -> void:
	if id == &"":
		return
	applied.append(id)
	var key := _roll_key(pay_tower, tier)
	if pay_tower >= 0 and _amounts.has(key):
		last_payout_amount = int(_amounts[key])
	else:
		last_payout_amount = amount_for(id, tier)


func amount_for(id: StringName, tier: int, rng: RandomNumberGenerator = null) -> int:
	if id == EXTRA_CHOICES:
		return tier + 2
	if id == SATISFACTION:
		return rng.randi_range(2, 4) if rng != null else randi_range(2, 4)
	if id != VESTIGE:
		return 0
	if tier == TIER_GOLD:
		return 10
	var choices := PackedInt32Array()
	if tier == TIER_BRONZE:
		choices = PackedInt32Array([1, 2, 3])
	elif tier == TIER_SILVER:
		choices = PackedInt32Array([4, 5, 6])
	else:
		return 0
	var index := randi() % choices.size()
	if rng != null:
		index = rng.randi_range(0, choices.size() - 1)
	return int(choices[index])


func _clear_promise() -> void:
	_retry_pending = false
	_promise_tower = -1
	_promise_tier = -1
	_promise_id = &""


func _is_west_tower(tower_index: int, is_bonus: bool) -> bool:
	return not is_bonus and tower_index >= FIRST_TOWER and tower_index <= LAST_TOWER


func _roll(pay_tower: int, tier: int) -> StringName:
	var key := _roll_key(pay_tower, tier)
	if _rolls.has(key):
		return _rolls[key]
	var pool := _pools[tier]
	var id := StringName()
	if not pool.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = absi(roll_salt) * 1000003 + pay_tower * 9176 + tier * 13
		id = pool[rng.randi_range(0, pool.size() - 1)]
		if id == EXTRA_UPGRADE:
			id = _roll_upgrade(tier, rng)
		elif id == SATISFACTION:
			_amounts[key] = amount_for(id, tier, rng)
	_rolls[key] = id
	if id != &"" and not _amounts.has(key):
		_amounts[key] = amount_for(id, tier)
	return id


func _roll_key(pay_tower: int, tier: int) -> String:
	return "%d:%d" % [pay_tower, tier]
