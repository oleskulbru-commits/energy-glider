class_name AutoLaser
extends Node

## Always-on second weapon. Independent clock from the rifle.

signal beam_started(beam: LaserBeam)

const DAMAGE := 7
const RANGE_M := 45.0
const FIRE_SEC := 2.0
const CHARGE_SEC := 2.0
const CHARGE_FLOOR := 0.5
const TICK_SEC := 0.5
const BOUNCE_DAMAGE_KEEP := 0.7

var _rig: PlayerRig
var _targeting: WeaponTargeting
var _charge := 0.0
var _pending := 0
var _stagger := 0.0
var _in_volley := false
var _beams: Array[LaserBeam] = []
var _rng := RandomNumberGenerator.new()

# The rod follows the sail's lean, including when it is folded.
@onready var _emitter_socket := get_node_or_null(
	^"../Glider/Visual/GliderSkin/Model/GliderRoot/SailPivot/MastBase/MastBaseRod"
) as Node3D


func _ready() -> void:
	_rig = get_parent() as PlayerRig
	_targeting = _rig.weapon_targeting if _rig != null else WeaponTargeting.new()
	_rng.randomize()


func _physics_process(delta: float) -> void:
	if not _can_fire():
		_abort()
		return
	_tick_beams(delta)
	delta *= _upgrade_state().combat_bonus.attack_rate()
	_prune_finished()
	_tick_stagger(delta)
	if _in_volley:
		if _pending <= 0 and _beams.is_empty():
			_charge = charge_for(_attack_speed_reduction())
			_in_volley = false
		return
	_charge = maxf(_charge - delta, 0.0)
	if _charge > 0.0:
		return
	_try_start_volley()


func get_projectile_count() -> int:
	return AutoRifle.projectile_count_for(_extra_projectiles())


func _try_start_volley() -> bool:
	if not _spawn_beam():
		return false
	var upgrades := _upgrade_state()
	if upgrades != null and upgrades.combat_bonus.extra_attack():
		_spawn_beam(true)
	_in_volley = true
	_pending = get_projectile_count() - 1
	_stagger = AutoRifle.BURST_GAP_SEC if _pending > 0 else 0.0
	return true


func _tick_stagger(delta: float) -> void:
	if _pending <= 0:
		return
	_stagger = maxf(_stagger - delta, 0.0)
	if _stagger > 0.0:
		return
	# Keep leftover beams chambered until they fire. Charge waits until the volley empties.
	if not _spawn_beam():
		return
	_pending -= 1
	if _pending > 0:
		_stagger = AutoRifle.BURST_GAP_SEC


func _spawn_beam(allow_repeat := false) -> bool:
	var origin := _muzzle_origin()
	var facing := _facing_xz()
	var range_m := _current_range()
	var scan := _targeting.scan_for(get_tree(), origin, facing)
	var aimed := _is_aiming()
	var exclude := {} if allow_repeat or aimed else _claimed_lock_ids()
	var target: Node3D
	if get_projectile_count() > 1:
		target = scan.volley_pick(UpgradeCatalog.FAMILY_LASER, range_m, aimed, _claimed_lock_ids())
	else:
		target = scan.pick(UpgradeCatalog.FAMILY_LASER, range_m, aimed, null, exclude)
	if target == null:
		return false
	var beam := LaserBeam.new()
	beam.emitter_socket = _emitter_socket
	add_child(beam)
	beam_started.emit(beam)
	beam.begin(
		fire_time_for(_duration_bonus()),
		target,
		_damage_bonus(),
		_crit_chance(),
		_rng,
		_bounce_count(),
		AutoRifle.bounce_range_for(range_m),
		scan.pills,
		range_m,
		origin
	)
	scan.invalidate()
	_targeting.track(beam, UpgradeCatalog.FAMILY_LASER)
	_beams.append(beam)
	return true


func has_active_beam() -> bool:
	for beam in _beams:
		if is_instance_valid(beam) and beam.has_contact():
			return true
	return false


func _claimed_lock_ids(skip: LaserBeam = null) -> Dictionary:
	var exclude: Dictionary = {}
	# Multiple beams may share a primary during aimed fire or Double Trouble.
	for beam in _beams:
		if is_instance_valid(beam) and beam != skip and not beam.finished and beam._is_target_alive():
			exclude[beam._target.get_instance_id()] = true
	return exclude


## A standalone beam (including previews) still uses the nearest eligible lock.
class LockScan:
	var shared: WeaponTargeting.Scan
	var aimed := true
	var spread := false

	func invalidate() -> void:
		if shared != null:
			shared.invalidate()

	func closest(
		pills: Array, origin: Vector3, facing: Vector3, range_m: float, exclude: Dictionary,
		current: Node3D = null
	) -> Node3D:
		if shared == null:
			shared = WeaponTargeting.Scan.new(pills, origin, facing)
		if spread:
			return shared.volley_pick(UpgradeCatalog.FAMILY_LASER, range_m, aimed, exclude, null if aimed else current)
		return shared.pick(UpgradeCatalog.FAMILY_LASER, range_m, aimed, null, exclude, current)


func _tick_beams(delta: float) -> void:
	if _beams.is_empty():
		return
	var scan := LockScan.new()
	var acquire_range := _current_range()
	var origin := _muzzle_origin()
	var facing := _facing_xz()
	scan.shared = _targeting.scan_for(get_tree(), origin, facing)
	scan.aimed = _is_aiming()
	scan.spread = get_projectile_count() > 1
	var pills := scan.shared.pills
	var bonus := _damage_bonus()
	var crit := _crit_chance()
	for beam in _beams:
		if not is_instance_valid(beam) or beam.finished:
			continue
		beam.advance(delta, origin, facing, pills, _rng, bonus, crit, acquire_range, scan)


func _prune_finished() -> void:
	var keep: Array[LaserBeam] = []
	for beam in _beams:
		if is_instance_valid(beam) and not beam.finished:
			keep.append(beam)
	_beams = keep


func _abort() -> void:
	for beam in _beams:
		if is_instance_valid(beam):
			beam.queue_free()
	_beams.clear()
	_pending = 0
	_stagger = 0.0
	_in_volley = false
	_charge = 0.0


func _can_fire() -> bool:
	if _rig == null:
		return false
	var state := _upgrade_state()
	if state == null or not state.has_laser:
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


func is_weapon_aiming() -> bool:
	return _rig != null and _rig.is_weapon_aiming()


func _is_aiming() -> bool:
	return is_weapon_aiming()


func _extra_projectiles() -> int:
	var state := _upgrade_state()
	if state == null:
		return 0
	return state.extra_projectiles_for(UpgradeCatalog.FAMILY_LASER)


func _attack_speed_reduction() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.attack_speed_reduction_for(UpgradeCatalog.FAMILY_LASER)


func _damage_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.damage_bonus_for(UpgradeCatalog.FAMILY_LASER)


func _duration_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.duration_bonus_for(UpgradeCatalog.FAMILY_LASER)


func _bounce_count() -> int:
	var state := _upgrade_state()
	if state == null:
		return 0
	return state.bounce_count_for(UpgradeCatalog.FAMILY_LASER)


func _range_bonus() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return state.range_bonus_for(UpgradeCatalog.FAMILY_LASER)


func _current_range() -> float:
	return AutoRifle.range_for(RANGE_M, _range_bonus())


func _crit_chance() -> float:
	var state := _upgrade_state()
	if state == null:
		return 0.0
	return clampf(state.crit_chance_for(UpgradeCatalog.FAMILY_LASER), 0.0, UpgradeCatalog.CRIT_CAP)


func _upgrade_state() -> RunUpgradeState:
	return get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState


static func fire_time_for(duration_bonus: float) -> float:
	return FIRE_SEC * (1.0 + maxf(duration_bonus, 0.0))


static func tick_count_for(fire_time: float) -> int:
	return maxi(0, int(floor(maxf(fire_time, 0.0) / TICK_SEC)))


static func charge_for(reduction: float) -> float:
	return maxf(CHARGE_SEC * (1.0 - maxf(reduction, 0.0)), CHARGE_FLOOR)


static func damage_for(bonus: float) -> int:
	return maxi(1, int(round(float(DAMAGE) * (1.0 + maxf(bonus, 0.0)))))


## hop_index 0 is the primary beam. Each later hop keeps 70% of that first-tick damage.
static func bounce_tick_damage(base: int, hop_index: int) -> int:
	var hop := maxi(hop_index, 0)
	if hop == 0:
		return maxi(0, base)
	return maxi(1, int(round(float(base) * pow(BOUNCE_DAMAGE_KEEP, hop))))


## Closest enemy still in front. Other beams' claims are skipped so a passed
## lock does not stack every beam on the same crawler. Magnets still steal.
static func pick_active_target(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	exclude: Dictionary
) -> Node3D:
	return LockScan.new().closest(pills, origin, facing, range_m, exclude)


## Primary lock only. Bounce hops may still overlap other beams' targets.
static func pick_unique_target(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float,
	exclude: Dictionary,
	rng: RandomNumberGenerator,
	aimed: bool = false
) -> Node3D:
	## Held aim stays on the reticle lock, even if another beam already claimed it.
	if aimed:
		return preview_primary_target(pills, origin, facing, range_m)
	var magnet := WeaponTargeting.find_magnet(pills, origin, facing, range_m)
	if magnet != null:
		return magnet
	var candidates: Array[Node3D] = []
	for pill in AutoRifle.collect_candidates(pills, origin, facing, range_m):
		if exclude.has(pill.get_instance_id()):
			continue
		candidates.append(pill)
	if candidates.is_empty():
		return null
	if rng == null:
		return candidates[0]
	return candidates[rng.randi_range(0, candidates.size() - 1)]


## One primary lock for HUD (not one per beam). No bounce hops.
static func preview_primary_target(
	pills: Array,
	origin: Vector3,
	facing: Vector3,
	range_m: float
) -> Node3D:
	return AutoRifle.preview_primary_target(pills, origin, facing, range_m)


func preview_volley() -> Array[Node3D]:
	var state := _upgrade_state()
	if state == null or not state.has_laser or _in_volley:
		return []
	var scan := _targeting.scan_for(get_tree(), _muzzle_origin(), _facing_xz())
	return scan.preview_volley(UpgradeCatalog.FAMILY_LASER, _current_range(), get_projectile_count())


func preview_lock() -> Node3D:
	var state := _upgrade_state()
	if state == null or not state.has_laser:
		return null
	var tree := get_tree()
	if tree == null:
		return null
	var scan := _targeting.scan_for(tree, _muzzle_origin(), _facing_xz())
	return scan.pick(UpgradeCatalog.FAMILY_LASER, _current_range(), true)
