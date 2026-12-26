class_name AutoRocket
extends Node

## Lofted homing missiles. Chamber clock matches the shotgun.

signal launched(missile: RocketMissile)

const RocketMissileScene := preload("res://scenes/weapons/rocket_missile.tscn")
const SceneUtilScript := preload("res://scripts/util/scene_util.gd")

const DAMAGE := 28
const RANGE_M := 75.0
const FIRE_INTERVAL_SEC := 3.3
const LOCK_STEP_SEC := 0.05
const LOCK_SETTLE_SEC := 0.13
const BURST_GAP_SEC := 0.12
const KNOCKBACK_SPEED := 20.0
const AIM_AHEAD_BIAS := 0.35
const AIM_FAR_BIAS := 0.65


var _rig: PlayerRig
var _targeting: WeaponTargeting
var _cooldown := 0.0
var _burst_gap := 0.0
var _burst_remaining := 0
var _locks: Array[Node3D] = []
var _fired_ids := {}
var _lock_wait := 0.0
var _acquisition_time := 0.0
var _acquiring := false
var _settling := false
var _volley_size := 1
var _launch_side := 1.0


func _ready() -> void:
	add_to_group(WeaponTargeting.RETICLE_SOURCES)
	_rig = get_parent() as PlayerRig
	_targeting = _rig.weapon_targeting if _rig != null else WeaponTargeting.new()


func _physics_process(delta: float) -> void:
	var upgrades := _upgrade_state()
	if upgrades != null:
		delta *= upgrades.combat_bonus.attack_rate()
	_cooldown = maxf(_cooldown - delta, 0.0)
	_burst_gap = maxf(_burst_gap - delta, 0.0)
	if not _can_fire():
		_acquiring = false
		_locks.clear()
		_burst_remaining = 0
		_burst_gap = 0.0
		return
	if _acquiring:
		_advance_locks(delta)
		return
	if _burst_remaining > 0:
		if _burst_gap > 0.0:
			return
		_tick_burst()
		return
	if _cooldown > 0.0:
		return
	_begin_locks()


func get_projectile_count() -> int:
	return AutoRifle.projectile_count_for(_extra_projectiles())


func _extra_projectiles() -> int:
	var state := _upgrade_state()
	if state == null:
		return 0
	return state.extra_projectiles_for(UpgradeCatalog.FAMILY_ROCKET)


func _attack_speed_reduction() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.attack_speed_reduction_for(UpgradeCatalog.FAMILY_ROCKET)


func _damage_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.damage_bonus_for(UpgradeCatalog.FAMILY_ROCKET)


func _crit_chance() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return clampf(state.crit_chance_for(UpgradeCatalog.FAMILY_ROCKET), 0.0, UpgradeCatalog.CRIT_CAP)


func _projectile_speed_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.projectile_speed_bonus_for(UpgradeCatalog.FAMILY_ROCKET)


func _pushback_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.pushback_bonus_for(UpgradeCatalog.FAMILY_ROCKET)


func _range_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.range_bonus_for(UpgradeCatalog.FAMILY_ROCKET)


func _current_range() -> float:
	return AutoRifle.range_for(RANGE_M, _range_bonus())


func _upgrade_state() -> RunUpgradeState:
	return get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState


func append_reticle_targets(targets: Array[Node3D]) -> void:
	for unit in _locks:
		if is_instance_valid(unit) and WeaponTargeting.can_target(unit):
			targets.append(unit)


func _begin_locks() -> void:
	_volley_size = get_projectile_count()
	_fired_ids.clear()
	_locks.clear()
	_settling = false
	_acquiring = true
	_acquisition_time = 0.0
	_lock_wait = 0.0
	_advance_locks(0.0)


func _pick_lock(used: Dictionary, reserved: Node3D = null) -> Node3D:
	var scan := _targeting.scan_for(get_tree(), _muzzle_origin(), _facing_xz())
	var aimed := _rig != null and _rig.is_weapon_aiming()
	if _volley_size == 1 and reserved == null:
		return scan.pick(UpgradeCatalog.FAMILY_ROCKET, _current_range(), aimed)
	return scan.volley_pick(UpgradeCatalog.FAMILY_ROCKET, _current_range(), aimed, used, reserved)


func _advance_locks(delta: float) -> void:
	_acquisition_time += delta
	_lock_wait -= delta
	if _lock_wait > 0.00001:
		return
	if _settling:
		_acquiring = false
		if not _try_start_burst():
			_locks.clear()
		return
	var used := {}
	for unit in _locks:
		if is_instance_valid(unit) and WeaponTargeting.can_target(unit):
			used[unit.get_instance_id()] = true
	var next := _pick_lock(used)
	if next == null and _locks.is_empty():
		_acquiring = false
		return
	if next != null and not used.has(next.get_instance_id()):
		_locks.append(next)
		if _locks.size() < _volley_size:
			_lock_wait += LOCK_STEP_SEC
			return
	_settling = true
	_lock_wait = LOCK_SETTLE_SEC


func _try_start_burst() -> bool:
	if not _fire_one():
		return false
	var upgrades := _upgrade_state()
	if upgrades != null and upgrades.combat_bonus.extra_attack():
		_fire_one(false)
	_burst_remaining = _volley_size - 1
	if _burst_remaining <= 0:
		_finish_burst()
	else:
		_burst_gap = BURST_GAP_SEC
	return true


func _tick_burst() -> void:
	# Keep leftover missiles chambered until they fire. Cooldown starts only when empty.
	if not _fire_one():
		return
	_burst_remaining -= 1
	if _burst_remaining <= 0:
		_finish_burst()
	else:
		_burst_gap = BURST_GAP_SEC


func _finish_burst() -> void:
	_locks.clear()
	_fired_ids.clear()
	# Include acquisition in the reload cycle.
	_cooldown = maxf(0.0, fire_interval_for(_attack_speed_reduction()) - _acquisition_time)


func _fire_one(consume_lock := true) -> bool:
	var reserved: Node3D
	if consume_lock and not _locks.is_empty():
		if is_instance_valid(_locks[0]):
			reserved = _locks[0]
		_locks.pop_front()
	var used := _fired_ids.duplicate()
	for unit in _locks:
		if is_instance_valid(unit) and WeaponTargeting.can_target(unit):
			used[unit.get_instance_id()] = true
	var target := _pick_lock(used, reserved)
	if target == null:
		return false
	_fired_ids[target.get_instance_id()] = true
	_fire(_muzzle_origin(), target, _facing_xz(), _rig != null and _rig.is_weapon_aiming())
	return true


func _can_fire() -> bool:
	if _rig == null:
		return false
	var state := _upgrade_state()
	if state == null or not state.has_rocket:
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


func _fire(origin: Vector3, target: Node3D, facing: Vector3, aimed := false) -> void:
	var missile: RocketMissile = RocketMissileScene.instantiate() as RocketMissile
	missile.launch_side = _launch_side
	_launch_side = -_launch_side
	var parent := SceneUtilScript.world_parent(get_tree(), _rig)
	parent.add_child(missile)
	missile.launch(
		origin,
		target,
		damage_for(_damage_bonus()),
		speed_for(_projectile_speed_bonus()),
		_crit_chance(),
		knockback_speed_for(_pushback_bonus()),
		facing
	)
	missile.targeting = _targeting
	missile.aimed_at_launch = aimed
	_targeting.track(missile, UpgradeCatalog.FAMILY_ROCKET)
	launched.emit(missile)


static func aim_score(origin: Vector3, facing: Vector3, pos: Vector3, range_m: float) -> float:
	var to := Vector3(pos.x - origin.x, 0.0, pos.z - origin.z)
	var dist := to.length()
	var fwd := Vector3(facing.x, 0.0, facing.z)
	if dist < 0.0001 or fwd.length_squared() < 0.0001:
		return 0.0
	var forward_dot := to.dot(fwd.normalized()) / dist
	if forward_dot <= 0.0:
		return 0.0
	var dist_norm := 0.0
	if range_m > 0.0001:
		dist_norm = clampf(dist / range_m, 0.0, 1.0)
	return forward_dot * forward_dot * (AIM_AHEAD_BIAS + AIM_FAR_BIAS * dist_norm)


## Best living lock by aim score. Multiple rockets may share the same target.
static func pick_best_target(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float
) -> Node3D:
	var ranked := rank_targets(pills, origin, facing, range_m, 1)
	if ranked.is_empty():
		return null
	return ranked[0]


static func preview_primary_target(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float
) -> Node3D:
	return pick_best_target(pills, origin, facing, range_m)


func preview_lock() -> Node3D:
	var state := _upgrade_state()
	if state == null or not state.has_rocket:
		return null
	var tree := get_tree()
	if tree == null:
		return null
	var scan := _targeting.scan_for(tree, _muzzle_origin(), _facing_xz())
	return scan.pick(UpgradeCatalog.FAMILY_ROCKET, _current_range(), true)


static func rank_targets(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	count: int
) -> Array[Node3D]:
	var ranked: Array[Node3D] = []
	var want := maxi(count, 0)
	if want <= 0:
		return ranked
	var magnet := WeaponTargeting.find_magnet(pills, origin, facing, range_m)
	if magnet != null:
		for _i in want:
			ranked.append(magnet)
		return ranked
	var points: Array[Vector3] = []
	var candidates := AutoRifle.collect_candidates(pills, origin, facing, range_m, points)
	return rank_candidates(candidates, points, origin, facing, range_m, want)


static func rank_candidates(
	candidates: Array[Node3D], points: Array[Vector3], origin: Vector3,
	facing: Vector3, range_m: float, want: int
) -> Array[Node3D]:
	var ranked: Array[Node3D] = []
	if candidates.is_empty():
		return ranked
	var best := 0
	var tied := false
	var scores: Array[float] = []
	for i in points.size():
		scores.append(aim_score(origin, facing, points[i], range_m))
		if scores[i] > scores[best]:
			best = i
			tied = false
		elif i > 0 and scores[i] == scores[best]:
			tied = true
	if want == 1 and not tied:
		ranked.append(candidates[best])
		return ranked
	# Match the original sorting order on exact ties without recomputing aim points.
	var order := range(candidates.size())
	order.sort_custom(func(a: int, b: int) -> bool: return scores[a] > scores[b])
	var take := mini(want, candidates.size())
	for i in take:
		ranked.append(candidates[order[i]])
	return ranked


static func fire_interval_for(reduction: float) -> float:
	return FIRE_INTERVAL_SEC * (1.0 - minf(reduction, AutoRifle.CDR_CAP))


static func damage_for(bonus: float) -> int:
	return maxi(1, int(round(float(DAMAGE) * (1.0 + maxf(bonus, 0.0)))))


static func speed_for(bonus: float) -> float:
	return RocketMissile.SPEED_MPS * (1.0 + minf(maxf(bonus, 0.0), AutoRifle.SPEED_CAP))


static func knockback_speed_for(bonus: float) -> float:
	return KNOCKBACK_SPEED * (1.0 + maxf(bonus, 0.0))
