class_name LaserDrone
extends "res://scripts/enemies/combat_drone.gd"

## Glass-cannon drone: shrinking ground reticle telegraph, then one unavoidable 35-damage blast.

const GliderPhysicsScript = preload("res://scripts/player/glider_physics.gd")
const LaserDroneTelegraphScript = preload("res://scripts/enemies/laser_drone_telegraph.gd")
const LaserGroundReticleScript = preload("res://scripts/enemies/laser_ground_reticle.gd")
const DroneLaserBlastScript = preload("res://scripts/enemies/drone_laser_blast.gd")
const Optics := preload("res://scripts/vfx/drone_laser_optics.gd")

const LASER_MAX_HEALTH := 15
const TELEGRAPH_TOTAL_SEC := (
	LaserDroneTelegraphScript.SHRINK_SEC + LaserDroneTelegraphScript.BLINK_SEC
)
const TRACKING_REMINDERS := [
	LaserDroneTelegraphScript.SHRINK_SEC * 0.5,
	LaserDroneTelegraphScript.SHRINK_SEC * 0.8,
]
const BLAST_DAMAGE := 35
const RELOAD_SEC := 5.0
## Inside this radius the drone flees; between here and chase range is engage (hold).
const ENGAGE_INNER_M := 50.0
## Chase the player until this XZ distance, then hold.
const CHASE_UNTIL_M := 150.0
## Reticle countdown starts once the player closes within this XZ distance.
const LOCK_ON_RANGE_M := 180.0

enum AttackPhase { CHARGE, RELOAD }

var _attack_phase := AttackPhase.CHARGE
var _telegraph_armed := false
var _telegraph_elapsed := 0.0
var _telegraph_cue: StringName = &""
var _reload_left := 0.0
var _has_fired_blast := false
var _ground_reticle_active := false
var _ground_reticle: Node3D
var _reticle_power_off_left := 0.0
var _active_blast: Node3D
var _flare: Node3D
var _optics: Optics


func _ready() -> void:
	_cube_color = Color(0.9, 0.12, 0.1)
	super._ready()
	_max_health = LASER_MAX_HEALTH
	_hp = LASER_MAX_HEALTH
	_flare = get_type_flare()
	if _visual:
		var socket := _visual.find_child("MuzzleFlash", true, false) as MuzzleFlash
		var pivot := _visual.find_child("Weapon_Pivot", true, false) as Node3D
		if socket and pivot:
			_optics = Optics.new()
			_optics.name = "LaserOptics"
			add_child(_optics)
			_optics.setup(socket, pivot)
	add_to_group("laser_drone")


func _exit_tree() -> void:
	_clear_reticle()


func apply_difficulty(bonus: float) -> void:
	if bonus <= 0.0:
		return
	move_speed = float(_scaled_stat(move_speed, bonus))


func can_despawn_when_behind() -> bool:
	return _has_fired_blast


static func is_within_lock_on_range(dist_m: float) -> bool:
	return dist_m <= LOCK_ON_RANGE_M


static func movement_zone_for_distance(dist_m: float) -> String:
	if dist_m > CHASE_UNTIL_M:
		return "acquire"
	if dist_m >= ENGAGE_INNER_M:
		return "engage"
	return "flee"


static func acquire_speed_for_player_bonus(speed_bonus: float = 0.0) -> float:
	return GliderPhysicsScript.flat_max_speed(false, speed_bonus)


func _is_player_in_lock_on_range() -> bool:
	return is_within_lock_on_range(xz_distance_to_target())


func _weapon_origin(at: Vector3) -> Vector3:
	return _optics.muzzle_at(at) if _optics else global_position


func _player_cruise_speed_mps() -> float:
	var bonus := 0.0
	if _target is GliderPlayer:
		var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
		if state != null:
			bonus = state.glider_speed_bonus
	return acquire_speed_for_player_bonus(bonus)


func desired_velocity_xz() -> Vector3:
	if _target == null or not is_instance_valid(_target):
		return Vector3.ZERO
	if _stun_left > 0.0:
		return Vector3.ZERO
	if garrisoned:
		return _garrison_laser_velocity()
	var dist := xz_distance_to_target()
	match movement_zone_for_distance(dist):
		"acquire":
			var toward := _target.global_position - global_position
			toward.y = 0.0
			if toward.length_squared() < 0.0001:
				return Vector3.ZERO
			return toward.normalized() * _player_cruise_speed_mps()
		"engage":
			return Vector3.ZERO
		_:
			var away := global_position - _target.global_position
			away.y = 0.0
			if away.length_squared() < 0.0001:
				away = Vector3(1.0, 0.0, 0.0)
			else:
				away = away.normalized()
			return away * _get_move_speed()


func _garrison_laser_velocity() -> Vector3:
	tick_garrison_aggro(_target.global_position)
	if not _garrison_aggroed:
		return _hold_garrison_home()
	var dist := xz_distance_to_target()
	var desired := Vector3.ZERO
	match movement_zone_for_distance(dist):
		"acquire":
			return _hold_garrison_home()
		"engage":
			desired = Vector3.ZERO
		_:
			var away := global_position - _target.global_position
			away.y = 0.0
			if away.length_squared() < 0.0001:
				away = Vector3(1.0, 0.0, 0.0)
			else:
				away = away.normalized()
			desired = away * _get_move_speed()
	var from_anchor := Vector2(global_position.x - garrison_anchor.x, global_position.z - garrison_anchor.z)
	if from_anchor.length() > GARRISON_LEASH_M * 0.85:
		return _hold_garrison_home()
	return desired


func _hold_garrison_home() -> Vector3:
	var to := garrison_home - Vector3(global_position.x, 0.0, global_position.z)
	to.y = 0.0
	if to.length_squared() < 0.25:
		return Vector3.ZERO
	return to.normalized() * _get_move_speed()


func _update_fly_state() -> void:
	pass


func _steer(delta: float) -> void:
	var desired := desired_velocity_xz()
	if desired.length_squared() < 0.0001:
		velocity = Vector3(velocity.x, 0.0, velocity.z).lerp(Vector3.ZERO, minf(delta * 6.0, 1.0))
		velocity.y = 0.0
		return
	var desired_dir := desired.normalized()
	var target_speed := desired.length()
	var turn_rate := FLIGHT_TURN_RATE_DEG
	if movement_zone_for_distance(xz_distance_to_target()) == "flee":
		turn_rate *= 1.25
	_steer_heading_toward(desired_dir, turn_rate, delta)
	_apply_flight_velocity(target_speed, delta)


func _update_weapons(delta: float) -> void:
	if _target == null or not is_instance_valid(_target) or _stun_left > 0.0:
		if _telegraph_armed and _reticle_power_off_left <= 0.0 and not _has_clear_aim():
			_cancel_lock()
			return
		if _skin_vfx:
			_skin_vfx.set_laser_focus(0.0)
		_set_telegraph_cue(&"")
		if _optics and _telegraph_armed and _reticle_power_off_left <= 0.0:
			_optics.cancel()
		return
	if garrisoned and not _garrison_aggroed:
		_tick_shield_siege(delta)
		return

	match _attack_phase:
		AttackPhase.RELOAD:
			_tick_reload(delta)
		_:
			_tick_charge(delta)


func reset_garrison_weapons() -> void:
	_attack_phase = AttackPhase.CHARGE
	_reload_left = 0.0
	_cancel_lock()


func _cancel_lock() -> void:
	if _optics:
		_optics.cancel()
	_telegraph_armed = false
	_telegraph_elapsed = 0.0
	_clear_reticle()
	_update_flare()


func _tick_shield_siege(delta: float) -> void:
	_clear_reticle()
	_telegraph_armed = false
	_update_flare()
	_reload_left = maxf(_reload_left - delta, 0.0)
	if _reload_left > 0.0:
		return
	if garrison_shield() == null:
		return
	if _fire_blast_at_point(_shield_siege_aim()):
		_reload_left = RELOAD_SEC
		_attack_phase = AttackPhase.RELOAD


func _tick_reload(delta: float) -> void:
	_update_flare()
	_reload_left = maxf(_reload_left - delta, 0.0)
	if _reload_left > 0.0:
		return
	_attack_phase = AttackPhase.CHARGE
	_telegraph_armed = false
	_telegraph_elapsed = 0.0


func _set_telegraph_cue(cue: StringName, offset_sec := 0.0) -> void:
	if _telegraph_cue == cue:
		return
	if _telegraph_cue == &"laser_charge":
		EnemyAudio.stop(self, &"laser_lock")
	if _telegraph_cue != &"":
		EnemyAudio.stop(self, _telegraph_cue)
	_telegraph_cue = cue
	if cue != &"":
		EnemyAudio.follow(self, cue, offset_sec)


func _tick_charge(delta: float) -> void:
	if _reticle_power_off_left > 0.0:
		_tick_reticle_power_off(delta)
		return
	if garrisoned:
		tick_garrison_aggro(_target.global_position)
		if not _garrison_aggroed:
			_update_flare()
			return
	if not _telegraph_armed and not _is_player_in_lock_on_range():
		_update_flare()
		return
	# Cover breaks the countdown even on the last warning tick. The rider
	# must get a full warning again when the beam has a clear path.
	if not _has_clear_aim():
		if _telegraph_armed:
			_cancel_lock()
		return
	if not _telegraph_armed:
		_telegraph_armed = true
		_telegraph_elapsed = 0.0
		EnemyAudio.follow(self, &"laser_lock")
	_ensure_reticle()
	var previous := _telegraph_elapsed
	_telegraph_elapsed += delta
	_update_reticle(delta)
	_update_flare()
	if _optics:
		_optics.focus(_target.global_position, _telegraph_elapsed)
	# A stun freezes the countdown. Resume at the current point of the reticle animation.
	if _telegraph_elapsed < LaserDroneTelegraphScript.SHRINK_SEC:
		_set_telegraph_cue(&"laser_charge", _telegraph_elapsed)
		# Use the reticle clock so stuns and pauses cannot advance the pings.
		for at: float in TRACKING_REMINDERS:
			if previous < at and _telegraph_elapsed >= at:
				EnemyAudio.follow(self, &"laser_lock", EnemyAudio.LASER_REMINDER_OFFSET)
				break
		return
	if _telegraph_elapsed < TELEGRAPH_TOTAL_SEC:
		_set_telegraph_cue(&"laser_warning", _telegraph_elapsed - LaserDroneTelegraphScript.SHRINK_SEC)
		return
	_set_telegraph_cue(&"")
	if _fire_blast():
		_has_fired_blast = true
		_begin_reticle_power_off()
		if _reticle_power_off_left <= 0.0:
			_finish_charge_after_telegraph()


func _begin_reticle_power_off() -> void:
	if _ground_reticle == null or not is_instance_valid(_ground_reticle):
		_reticle_power_off_left = 0.0
		return
	_ground_reticle.begin_power_off()
	_reticle_power_off_left = LaserDroneTelegraphScript.POWER_OFF_GLITCH_SEC


func _tick_reticle_power_off(delta: float) -> void:
	_reticle_power_off_left = maxf(_reticle_power_off_left - delta, 0.0)
	_update_flare()
	if not _ground_reticle_active:
		if _reticle_power_off_left <= 0.0:
			_finish_charge_after_telegraph()
		return
	if _ground_reticle == null or not is_instance_valid(_ground_reticle):
		_ground_reticle_active = false
		_ground_reticle = null
		if _reticle_power_off_left <= 0.0:
			_finish_charge_after_telegraph()
		return
	var finished: bool = _ground_reticle.tick_power_off(delta)
	if finished or _reticle_power_off_left <= 0.0:
		_finish_charge_after_telegraph()


func _finish_charge_after_telegraph() -> void:
	_reticle_power_off_left = 0.0
	_clear_reticle()
	_attack_phase = AttackPhase.RELOAD
	_reload_left = RELOAD_SEC
	_telegraph_armed = false
	_telegraph_elapsed = 0.0


func _ensure_reticle() -> void:
	if _ground_reticle_active:
		if _ground_reticle != null and is_instance_valid(_ground_reticle):
			return
		_ground_reticle = null
		_ground_reticle_active = false
	if _target == null or not is_instance_valid(_target):
		return
	var tree := get_tree()
	if tree == null:
		return
	_ground_reticle = LaserGroundReticleScript.spawn(tree, _target, _terrain)
	_ground_reticle_active = _ground_reticle != null and is_instance_valid(_ground_reticle)


func _update_reticle(_delta: float) -> void:
	if not _ground_reticle_active:
		return
	if _ground_reticle == null or not is_instance_valid(_ground_reticle):
		_ground_reticle_active = false
		_ground_reticle = null
		_ensure_reticle()
		return
	_ground_reticle.update_telegraph(_telegraph_elapsed)


func _update_flare() -> void:
	var ratio := clampf(_telegraph_elapsed / TELEGRAPH_TOTAL_SEC, 0.0, 1.0)
	if _skin_vfx:
		var charging := _telegraph_armed and _reticle_power_off_left <= 0.0
		_skin_vfx.set_laser_focus(ratio if charging else 0.0)
	if _flare == null or not is_instance_valid(_flare):
		_flare = get_type_flare()
	if _flare == null:
		return
	if _attack_phase == AttackPhase.RELOAD:
		_flare.set_reload_phase(true)
		return
	_flare.set_reload_phase(false)
	if not _telegraph_armed:
		_flare.set_acquire_phase(true)
		return
	_flare.set_acquire_phase(false)
	_flare.set_charge_phase(true, ratio)


func _fire_blast() -> bool:
	return _fire_blast_at(_target)


func _fire_blast_at(aim: Node3D) -> bool:
	if aim == null or not is_instance_valid(aim):
		return false
	var tree := get_tree()
	if tree == null:
		return false
	if _active_blast != null and is_instance_valid(_active_blast):
		_active_blast.queue_free()
	_active_blast = DroneLaserBlastScript.fire(
		tree, global_position, aim, _terrain, BLAST_DAMAGE
	)
	_discharge(aim.global_position)
	return true


func _fire_blast_at_point(impact: Vector3) -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	if _active_blast != null and is_instance_valid(_active_blast):
		_active_blast.queue_free()
	_active_blast = DroneLaserBlastScript.fire_at_point(tree, global_position, impact, BLAST_DAMAGE)
	_discharge(impact)
	return true


func _discharge(at: Vector3) -> void:
	if _skin_vfx:
		_skin_vfx.laser_discharge()
	if _optics:
		_optics.discharge(at)
	EnemyAudio.play(self, &"laser_fire", _optics.global_position if _optics else global_position)
	EnemyAudio.follow(self, &"laser_cool")


func _clear_reticle() -> void:
	_set_telegraph_cue(&"")
	if _ground_reticle != null and is_instance_valid(_ground_reticle):
		_ground_reticle.hide()
		_ground_reticle.queue_free()
	_ground_reticle = null
	_ground_reticle_active = false


func _die(from_pos: Vector3, weapon_family: StringName = &"") -> void:
	if _telegraph_armed and _reticle_power_off_left <= 0.0:
		EnemyAudio.play(self, &"laser_abort", global_position)
	if _optics:
		_optics.cancel()
	_clear_reticle()
	_active_blast = null
	super._die(from_pos, weapon_family)
