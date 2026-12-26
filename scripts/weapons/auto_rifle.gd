class_name AutoRifle
extends Node

## Invisible Megabonk-style rifle. Only the tracer is visible.

signal fired(bullet: RifleBullet, speed_mps: float)

enum ShotPhase { SINGLE, FIRST, MIDDLE, LAST }

const RifleBulletScene := preload("res://scenes/weapons/rifle_bullet.tscn")
const SceneUtilScript := preload("res://scripts/util/scene_util.gd")

const DAMAGE := 20
const RANGE_M := 75.0
const RANGE_ABSOLUTE_MAX := 200.0
const FIRE_INTERVAL_SEC := 2.3
const CDR_CAP := 0.80
const SPEED_CAP := 0.80
const BURST_GAP_SEC := 0.12
const MUZZLE_UP_M := 0.85

var _rig: PlayerRig
var _targeting: WeaponTargeting
var _cooldown := 0.0
var _volley_exclude := {}
var _burst_remaining := 0
var _burst_gap := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rig = get_parent() as PlayerRig
	_targeting = _rig.weapon_targeting if _rig != null else WeaponTargeting.new()
	_rng.randomize()


func _physics_process(delta: float) -> void:
	var upgrades := _upgrade_state()
	if upgrades != null:
		delta *= upgrades.combat_bonus.attack_rate()
	_cooldown = maxf(_cooldown - delta, 0.0)
	_burst_gap = maxf(_burst_gap - delta, 0.0)
	if not _can_fire():
		_burst_remaining = 0
		_burst_gap = 0.0
		return
	if _burst_remaining > 0:
		_tick_burst()
		return
	if _cooldown > 0.0:
		return
	if not _try_start_burst():
		return


func get_projectile_count() -> int:
	return projectile_count_for(_extra_projectiles())


func get_weapon_level() -> int:
	var state := _upgrade_state()
	return state.weapon_level(UpgradeCatalog.FAMILY_RIFLE) if state != null else 0


## During fired, the opening shot hasn't scheduled its remaining rounds yet.
## Follow-up slots count down immediately after the signal, including empty slots.
func current_shot_phase() -> ShotPhase:
	if _burst_remaining == 0:
		return ShotPhase.FIRST if get_projectile_count() > 1 else ShotPhase.SINGLE
	return ShotPhase.LAST if _burst_remaining == 1 else ShotPhase.MIDDLE


func _extra_projectiles() -> int:
	var state := _upgrade_state()
	if state == null:
		return 0
	return state.extra_projectiles_for(UpgradeCatalog.FAMILY_RIFLE)


func _attack_speed_reduction() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.attack_speed_reduction_for(UpgradeCatalog.FAMILY_RIFLE)


func _damage_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.damage_bonus_for(UpgradeCatalog.FAMILY_RIFLE)


func _crit_chance() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return clampf(state.crit_chance_for(UpgradeCatalog.FAMILY_RIFLE), 0.0, UpgradeCatalog.CRIT_CAP)


func _projectile_speed_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.projectile_speed_bonus_for(UpgradeCatalog.FAMILY_RIFLE)


func _pushback_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.pushback_bonus_for(UpgradeCatalog.FAMILY_RIFLE)


func _bounce_count() -> int:
	var state := _upgrade_state()
	if state == null:
		return 0
	return state.bounce_count_for(UpgradeCatalog.FAMILY_RIFLE)


func _range_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.range_bonus_for(UpgradeCatalog.FAMILY_RIFLE)


func _current_range() -> float:
	return range_for(RANGE_M, _range_bonus())


func _upgrade_state() -> RunUpgradeState:
	return get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState


func _try_start_burst() -> bool:
	_volley_exclude.clear()
	if not _fire_at_current_target():
		return false
	var upgrades := _upgrade_state()
	if upgrades != null and upgrades.combat_bonus.extra_attack():
		_fire_at_current_target()
	var remaining := get_projectile_count() - 1
	if remaining > 0:
		_burst_remaining = remaining
		_burst_gap = BURST_GAP_SEC
	else:
		_cooldown = fire_interval_for(_attack_speed_reduction())
	return true


func _tick_burst() -> void:
	if _burst_gap > 0.0:
		return
	_fire_at_current_target()
	_burst_remaining -= 1
	if _burst_remaining > 0:
		_burst_gap = BURST_GAP_SEC
	else:
		_cooldown = fire_interval_for(_attack_speed_reduction())


func _fire_at_current_target() -> bool:
	var origin := _muzzle_origin()
	var facing := _facing_xz()
	var scan := _targeting.scan_for(get_tree(), origin, facing)
	var target: Node3D
	if get_projectile_count() > 1:
		target = scan.volley_pick(UpgradeCatalog.FAMILY_RIFLE, _current_range(), _is_aiming(), _volley_exclude)
	else:
		target = scan.pick(UpgradeCatalog.FAMILY_RIFLE, _current_range(), _is_aiming(), _rng)
	if target == null:
		return false
	_volley_exclude[target.get_instance_id()] = true
	_fire(origin, target)
	return true


func _can_fire() -> bool:
	if _rig == null:
		return false
	var state := _upgrade_state()
	if state == null or not state.has_rifle:
		return false
	var glider := _rig.get_glider()
	return glider != null and not glider.is_run_ended() and not glider.is_underground()


func _muzzle_origin() -> Vector3:
	var glider := _rig.get_glider() if _rig != null else null
	if glider == null:
		return Vector3.ZERO
	return glider.global_position + Vector3.UP * MUZZLE_UP_M


func _facing_xz() -> Vector3:
	if _rig != null:
		return _rig.weapon_facing_xz()
	return Vector3.ZERO


func _is_aiming() -> bool:
	return _rig != null and _rig.is_weapon_aiming()


func _fire(origin: Vector3, target: Node3D) -> void:
	var bullet: RifleBullet = RifleBulletScene.instantiate() as RifleBullet
	var parent := SceneUtilScript.world_parent(get_tree(), _rig)
	parent.add_child(bullet)
	var aim := RifleBullet.aim_point_for(target, origin) - origin
	var speed := speed_for(_projectile_speed_bonus())
	bullet.launch(
		origin,
		target,
		aim,
		damage_for(_damage_bonus()),
		speed,
		_crit_chance(),
		knockback_speed_for(_pushback_bonus()),
		_bounce_count(),
		bounce_range_for(_current_range())
	)
	_targeting.track(bullet, UpgradeCatalog.FAMILY_RIFLE)
	fired.emit(bullet, speed)


static func xz_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## True if `pos` is in the front 180° hemisphere of `facing` (XZ).
static func is_in_front(origin: Vector3, facing: Vector3, pos: Vector3) -> bool:
	var to := Vector3(pos.x - origin.x, 0.0, pos.z - origin.z)
	var fwd := Vector3(facing.x, 0.0, facing.z)
	if to.length_squared() < 0.0001 or fwd.length_squared() < 0.0001:
		return false
	return to.dot(fwd) >= 0.0


static func collect_candidates(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	points: Array[Vector3] = []
) -> Array[Node3D]:
	var found: Array[Node3D] = []
	for node in pills:
		var pill := node as Node3D
		if pill == null or not is_instance_valid(pill):
			continue
		if pill is CombatDrone and (pill as CombatDrone).invulnerable:
			continue
		if pill is SwarmPill and not (pill as SwarmPill).is_alive():
			continue
		var point := WeaponTargeting.lock_point(pill, origin)
		if xz_distance(origin, point) > range_m:
			continue
		if not WeaponTargeting.point_in_front(origin, facing, point):
			continue
		if not WeaponTargeting.has_line_of_sight(origin, pill, point):
			continue
		found.append(pill)
		points.append(point)
	return found


static func pick_target(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	rng: RandomNumberGenerator,
	aimed: bool = false
) -> Node3D:
	## Held aim fires the same lock the reticle draws. Idle fire still spreads.
	if aimed:
		return preview_primary_target(pills, origin, facing, range_m)
	var magnet := WeaponTargeting.find_magnet(pills, origin, facing, range_m)
	if magnet != null:
		return magnet
	var candidates := collect_candidates(pills, origin, facing, range_m)
	if candidates.is_empty():
		return null
	return candidates[rng.randi_range(0, candidates.size() - 1)]


## Deterministic primary lock shared by the aim reticle and held-aim fire. No bounce.
static func preview_primary_target(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float
) -> Node3D:
	var magnet := WeaponTargeting.find_magnet(pills, origin, facing, range_m)
	if magnet != null:
		return magnet
	return closest_candidate(collect_candidates(pills, origin, facing, range_m), origin)


static func closest_candidate(candidates: Array, origin: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for node in candidates:
		var pill := node as Node3D
		if pill == null or not is_instance_valid(pill):
			continue
		var d := xz_distance(origin, WeaponTargeting.lock_point(pill, origin))
		if d < best_d:
			best_d = d
			best = pill
	return best


func preview_volley() -> Array[Node3D]:
	var state := _upgrade_state()
	if state == null or not state.has_rifle:
		return []
	var scan := _targeting.scan_for(get_tree(), _muzzle_origin(), _facing_xz())
	return scan.preview_volley(UpgradeCatalog.FAMILY_RIFLE, _current_range(), get_projectile_count())


func preview_lock() -> Node3D:
	var state := _upgrade_state()
	if state == null or not state.has_rifle:
		return null
	var tree := get_tree()
	if tree == null:
		return null
	var scan := _targeting.scan_for(tree, _muzzle_origin(), _facing_xz())
	return scan.pick(UpgradeCatalog.FAMILY_RIFLE, _current_range(), true)


static func range_for(base: float, bonus: float) -> float:
	return minf(maxf(base, 0.0) * (1.0 + maxf(bonus, 0.0)), RANGE_ABSOLUTE_MAX)


static func bounce_range_for(weapon_range: float) -> float:
	return maxf(weapon_range, 0.0) * 0.5


static func pick_bounce_target(
	pills: Array,
	from: Vector3,
	bounce_range: float,
	exclude: Dictionary,
	rng: RandomNumberGenerator,
	grid: WeaponTargeting.NearbyTargets = null
) -> Node3D:
	var found: Array[Node3D] = []
	var magnet: Node3D
	var priority := WeaponTargeting.MAGNET_GROUPS.size()
	for node in pills:
		var pill := node as Node3D
		if not is_instance_valid(pill) or exclude.has(pill.get_instance_id()):
			continue
		if pill is SwarmPill and not (pill as SwarmPill).is_alive():
			continue
		var rank := priority
		if grid != null:
			if not grid.in_bounce_range(from, pill, bounce_range):
				continue
			rank = grid.magnet_ranks.get(pill, priority)
		else:
			if not WeaponTargeting.in_xz_range(from, pill, bounce_range):
				continue
			rank = WeaponTargeting.magnet_rank(pill)
		if rank < priority:
			if rank == 0:
				return pill
			magnet = pill
			priority = rank
		if magnet == null:
			found.append(pill)
	if magnet != null:
		return magnet
	if found.is_empty() or rng == null:
		return null
	return found[rng.randi_range(0, found.size() - 1)]


static func build_bounce_chain(
	start: Node3D,
	pills: Array,
	bounce_count: int,
	bounce_range: float,
	rng: RandomNumberGenerator
) -> Array[Node3D]:
	var chain: Array[Node3D] = []
	if start == null or not is_instance_valid(start) or bounce_count <= 0:
		return chain
	var exclude: Dictionary = {}
	exclude[start.get_instance_id()] = true
	var from := WeaponTargeting.lock_point(start, start.global_position)
	var grid: WeaponTargeting.NearbyTargets
	if bounce_count >= 3 and pills.size() >= WeaponTargeting.NearbyTargets.MIN_TARGETS:
		grid = WeaponTargeting.NearbyTargets.new(pills, bounce_range, true)
	for _i in bounce_count:
		var nearby := grid.near(from) if grid != null else pills
		var next := pick_bounce_target(nearby, from, bounce_range, exclude, rng, grid)
		if next == null:
			break
		chain.append(next)
		exclude[next.get_instance_id()] = true
		from = WeaponTargeting.lock_point(next, from)
	return chain


static func fire_interval_for(reduction: float) -> float:
	return FIRE_INTERVAL_SEC * (1.0 - minf(reduction, CDR_CAP))


static func damage_for(bonus: float) -> int:
	return maxi(1, int(round(float(DAMAGE) * (1.0 + maxf(bonus, 0.0)))))


static func roll_crit(chance: float, rng: RandomNumberGenerator) -> bool:
	if rng == null:
		return false
	return rng.randf() < clampf(chance, 0.0, UpgradeCatalog.CRIT_CAP)


static func crit_damage_for(base: int, is_crit: bool) -> int:
	var amount := maxi(base, 1)
	if is_crit:
		return amount * 2
	return amount


static func speed_for(bonus: float) -> float:
	return RifleBullet.SPEED_MPS * (1.0 + minf(maxf(bonus, 0.0), SPEED_CAP))


static func knockback_speed_for(bonus: float) -> float:
	return SwarmPill.HIT_KNOCKBACK_SPEED * (1.0 + maxf(bonus, 0.0))


static func projectile_count_for(extra_projectiles: int) -> int:
	return 1 + maxi(extra_projectiles, 0)


static func burst_fire_times(projectile_count: int) -> PackedFloat32Array:
	var times := PackedFloat32Array()
	var count := maxi(projectile_count, 1)
	for i in count:
		times.append(float(i) * BURST_GAP_SEC)
	return times


static func burst_cooldown_start_sec(projectile_count: int) -> float:
	return float(maxi(projectile_count, 1) - 1) * BURST_GAP_SEC
