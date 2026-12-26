class_name AutoTesla
extends Node

## Instant sky-strikes. Chamber clock matches the shotgun; hops are lightning-fast.

signal struck(hops: int, critical: bool)

const DAMAGE := 37
const RANGE_M := 20.0
const FIRE_INTERVAL_SEC := 3.5
const BURST_GAP_SEC := 0.12
const STUN_SEC := 1.0
const StunArcs := preload("res://scripts/vfx/stun_arcs.gd")


var _rig: PlayerRig
var _targeting: WeaponTargeting
var _recent_shots := WeaponTargeting.RecentShots.new()
var _cooldown := 0.0
var _burst_gap := 0.0
var _burst_remaining := 0
var _volley_exclude: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(WeaponTargeting.RETICLE_SOURCES)
	_rig = get_parent() as PlayerRig
	_targeting = _rig.weapon_targeting if _rig != null else WeaponTargeting.new()
	_targeting.track(self, UpgradeCatalog.FAMILY_TESLA)
	_rng.randomize()


func append_reticle_targets(targets: Array[Node3D]) -> void:
	_recent_shots.append_to(targets)


func _physics_process(delta: float) -> void:
	_recent_shots.advance(delta)
	var upgrades := _upgrade_state()
	if upgrades != null:
		delta *= upgrades.combat_bonus.attack_rate()
	_cooldown = maxf(_cooldown - delta, 0.0)
	_burst_gap = maxf(_burst_gap - delta, 0.0)
	if not _can_fire():
		_burst_remaining = 0
		_burst_gap = 0.0
		_volley_exclude.clear()
		return
	if _burst_remaining > 0:
		if _burst_gap > 0.0:
			return
		_tick_burst()
		return
	if _cooldown > 0.0:
		return
	if not _try_start_burst():
		return


func get_projectile_count() -> int:
	return AutoRifle.projectile_count_for(_extra_projectiles())


func _try_start_burst() -> bool:
	_volley_exclude.clear()
	if not _fire_one():
		return false
	var upgrades := _upgrade_state()
	if upgrades != null and upgrades.combat_bonus.extra_attack():
		_fire_one()
	_burst_remaining = get_projectile_count() - 1
	if _burst_remaining <= 0:
		_cooldown = fire_interval_for(_attack_speed_reduction())
	else:
		_burst_gap = BURST_GAP_SEC
	return true


func _tick_burst() -> void:
	# Keep leftover strikes chambered until they fire. Cooldown starts only when empty.
	if not _fire_one():
		return
	_burst_remaining -= 1
	if _burst_remaining <= 0:
		_cooldown = fire_interval_for(_attack_speed_reduction())
	else:
		_burst_gap = BURST_GAP_SEC


func _fire_one() -> bool:
	var origin := _muzzle_origin()
	var facing := _facing_xz()
	var range_m := _current_range()
	var scan := _targeting.scan_for(get_tree(), origin, facing)
	var aimed := _is_aiming()
	var target: Node3D
	if get_projectile_count() > 1:
		target = scan.volley_pick(UpgradeCatalog.FAMILY_TESLA, range_m, aimed, _volley_exclude)
	else:
		target = scan.pick(UpgradeCatalog.FAMILY_TESLA, range_m, aimed)
	if target == null:
		return false
	var bounce_n := _bounce_count()
	var bounce_range := AutoRifle.bounce_range_for(range_m)
	var bonus := _damage_bonus()
	var crit := _crit_chance()
	_recent_shots.record(target, self)
	_strike_chain(target, scan.pills, bounce_n, bounce_range, bonus, crit, origin)
	scan.invalidate()
	_volley_exclude[target.get_instance_id()] = true
	return true


func _strike_chain(
	start: Node3D,
	pills: Array,
	bounce_n: int,
	bounce_range: float,
	bonus: float,
	crit: float,
	origin: Vector3
) -> void:
	var any_crit := _strike(start, bonus, crit, origin)
	var hops := AutoRifle.build_bounce_chain(start, pills, bounce_n, bounce_range, _rng)
	var from := WeaponTargeting.lock_point(start, origin)
	for hop in hops:
		var to := WeaponTargeting.lock_point(hop, from)
		TeslaStrike.spawn_link(get_tree(), from, to)
		if _hurt(hop, bonus, crit):
			any_crit = true
		from = to
	struck.emit(hops.size(), any_crit)


func _strike(target: Node3D, bonus: float, crit: float, origin: Vector3) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	TeslaStrike.spawn(get_tree(), TeslaStrike.aim_point_for(target, origin))
	return _hurt(target, bonus, crit)


func _hurt(target: Node3D, bonus: float, crit: float) -> bool:
	var pill := target as SwarmPill
	if pill == null or not pill.is_alive():
		return false
	var is_crit := AutoRifle.roll_crit(crit, _rng)
	var amount := AutoRifle.crit_damage_for(damage_for(bonus), is_crit)
	var died := pill.take_damage(amount, Vector3.ZERO, is_crit, 0.0, UpgradeCatalog.FAMILY_TESLA)
	if not died:
		pill.apply_stun(STUN_SEC)
		StunArcs.attach(pill)
	return is_crit


func _can_fire() -> bool:
	if _rig == null:
		return false
	var state := _upgrade_state()
	if state == null or not state.has_tesla:
		return false
	var glider := _rig.get_glider()
	return glider != null and not glider.is_run_ended() and not glider.is_underground()


func _muzzle_origin() -> Vector3:
	var glider := _rig.get_glider() if _rig != null else null
	if glider == null:
		return Vector3.ZERO
	return glider.global_position + Vector3.UP * AutoRifle.MUZZLE_UP_M


func _facing_xz() -> Vector3:
	if _rig != null:
		return _rig.weapon_facing_xz()
	return Vector3.ZERO


func _is_aiming() -> bool:
	return _rig != null and _rig.is_weapon_aiming()


func _extra_projectiles() -> int:
	var state := _upgrade_state()
	if state == null:
		return 0
	return state.extra_projectiles_for(UpgradeCatalog.FAMILY_TESLA)


func _attack_speed_reduction() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.attack_speed_reduction_for(UpgradeCatalog.FAMILY_TESLA)


func _damage_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.damage_bonus_for(UpgradeCatalog.FAMILY_TESLA)


func _bounce_count() -> int:
	var state := _upgrade_state()
	if state == null:
		return 0
	return state.bounce_count_for(UpgradeCatalog.FAMILY_TESLA)


func _range_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.range_bonus_for(UpgradeCatalog.FAMILY_TESLA)


func _current_range() -> float:
	return AutoRifle.range_for(RANGE_M, _range_bonus())


func _crit_chance() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return clampf(state.crit_chance_for(UpgradeCatalog.FAMILY_TESLA), 0.0, UpgradeCatalog.CRIT_CAP)


func _upgrade_state() -> RunUpgradeState:
	return get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState


static func fire_interval_for(reduction: float) -> float:
	return FIRE_INTERVAL_SEC * (1.0 - minf(reduction, AutoRifle.CDR_CAP))


static func damage_for(bonus: float) -> int:
	return maxi(1, int(round(float(DAMAGE) * (1.0 + maxf(bonus, 0.0)))))


static func pick_unique_targets(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	count: int,
	rng: RandomNumberGenerator,
	exclude: Dictionary = {},
	aimed: bool = false
) -> Array[Node3D]:
	var found: Array[Node3D] = []
	var want := maxi(count, 0)
	if want <= 0:
		return found
	if aimed:
		var primary := preview_primary_target(pills, origin, facing, range_m)
		if primary == null:
			return found
		for _i in want:
			found.append(primary)
		return found
	if rng == null:
		return found
	var magnet := WeaponTargeting.find_magnet(pills, origin, facing, range_m)
	if magnet != null:
		for _i in want:
			found.append(magnet)
		return found
	var candidates: Array[Node3D] = []
	for pill in AutoRifle.collect_candidates(pills, origin, facing, range_m):
		if exclude.has(pill.get_instance_id()):
			continue
		candidates.append(pill)
	var n := candidates.size()
	for i in n:
		var j := rng.randi_range(i, n - 1)
		var swap: Node3D = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = swap
	var take := mini(want, n)
	for i in take:
		found.append(candidates[i])
	return found


## Single next primary for HUD. No bounce chain.
static func preview_primary_target(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float
) -> Node3D:
	return AutoRifle.preview_primary_target(pills, origin, facing, range_m)


func preview_volley() -> Array[Node3D]:
	var state := _upgrade_state()
	if state == null or not state.has_tesla:
		return []
	var scan := _targeting.scan_for(get_tree(), _muzzle_origin(), _facing_xz())
	return scan.preview_volley(UpgradeCatalog.FAMILY_TESLA, _current_range(), get_projectile_count())


func preview_lock() -> Node3D:
	var state := _upgrade_state()
	if state == null or not state.has_tesla:
		return null
	var tree := get_tree()
	if tree == null:
		return null
	var scan := _targeting.scan_for(tree, _muzzle_origin(), _facing_xz())
	return scan.pick(UpgradeCatalog.FAMILY_TESLA, _current_range(), true)
