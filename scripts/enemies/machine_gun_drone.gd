class_name MachineGunDrone
extends "res://scripts/enemies/combat_drone.gd"

## Yellow strafing drone. Mirrors the rider's lane before committing to a low pass.

const DroneLaserBlastScript = preload("res://scripts/enemies/drone_laser_blast.gd")
const DroneMgRoundScript = preload("res://scripts/enemies/drone_mg_round.gd")

const CHARGE_TRIGGER_M := 100.0
const ALIGN_CATCH_UP_MPS := 80.0
const LOCK_RANGE_M := 125.0
const SPIN_UP_SEC := 0.35
const CHARGE_SPEED_MPS := 28.0
const CHARGE_TURN_RATE_DEG := 72.0
const MG_FIRE_INTERVAL_SEC := 0.05
const PASS_DAMAGE := 15
## Wider than the cube so a near-miss flyby still counts as a hit.
const PASS_HIT_HALF_XZ_M := 2.5
const PASS_HIT_ABOVE_M := CUBE_SIZE_M * DRONE_SIZE_MULT * 0.5
## Drone cruises above the player; reach down through that gap for overhead passes.
const PASS_HIT_BELOW_M := CRUISE_HEIGHT_M + 2.0
const DESPAWN_BEHIND_M := 40.0
const EXIT_DESPAWN_SEC := 1.5
const MG_AIM_PITCH_DEG := 38.0

enum FlyPhase { ALIGN, CHARGE, EXIT }

var _phase := FlyPhase.ALIGN
var _lane_forward := Vector3(-1.0, 0.0, 0.0)
var _hold_x := 0.0
var _charge_heading := Vector3(1.0, 0.0, 0.0)
var _charge_clearance_m := CRUISE_HEIGHT_M
var _pass_damage_dealt := false
var _exit_left := 0.0
var _mg_cooldown := 0.0
var _lock_announced := false
var _spin_left := 0.0
var _burst_playing := false
var _gun_barrel: Node3D
var _gun_pivot: Node3D
var _muzzle_flash: MuzzleFlash
var _tracer_size_ref: MeshInstance3D


func _ready() -> void:
	_cube_color = Color(0.22, 0.82, 0.32)
	super._ready()
	add_to_group("machine_gun_drone")
	_cache_gun_barrel()
	_cache_tracer_reference()
	_stop_muzzle_flash()


func _cache_gun_barrel() -> void:
	var visual := get_node_or_null("Visual") as Node3D
	if visual == null:
		visual = _visual
	if visual == null:
		return
	_gun_barrel = visual.find_child("GunBarrel", true, false) as Node3D
	_gun_pivot = visual.find_child("Weapon_Pivot", true, false) as Node3D
	if _gun_barrel == null:
		return
	_muzzle_flash = _gun_barrel.get_node_or_null("MuzzleFlash") as MuzzleFlash
	_tracer_size_ref = visual.find_child("TracerSizeReference", true, false) as MeshInstance3D


func _cache_tracer_reference() -> void:
	if _tracer_size_ref == null:
		return
	_tracer_size_ref.visible = false


func configure(terrain: TerrainManager, target: Node3D, speed: float = BASE_MOVE_SPEED_MPS) -> void:
	super.configure(terrain, target, speed)
	_lane_forward = _target_facing_xz()
	_hold_x = global_position.x


func apply_difficulty(bonus: float) -> void:
	if bonus <= 0.0:
		return
	move_speed = float(_scaled_stat(move_speed, bonus))


func can_despawn_when_behind() -> bool:
	return _phase == FlyPhase.EXIT


func can_fire_weapons() -> bool:
	return _phase == FlyPhase.CHARGE and _stun_left <= 0.0 and _has_clear_aim()


func _weapon_origin(_at: Vector3) -> Vector3:
	return _gun_barrel.global_position if _gun_barrel else global_position


func _update_fly_state() -> void:
	pass


func _steer(delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		return
	match _phase:
		FlyPhase.ALIGN:
			velocity = Vector3.ZERO
			_steer_heading_toward(-_lane_forward, FLIGHT_TURN_RATE_DEG, delta)
		FlyPhase.CHARGE:
			_tick_charge_steering(delta)
			_flight_heading = _charge_heading
			_apply_flight_velocity(CHARGE_SPEED_MPS, delta)
			_try_pass_damage()
			_check_pass_transition()
		FlyPhase.EXIT:
			_flight_heading = _charge_heading
			_apply_flight_velocity(CHARGE_SPEED_MPS, delta)
			_exit_left = maxf(_exit_left - delta, 0.0)
			if _exit_left <= 0.0 or is_behind_facing(
				_target.global_position,
				_lane_forward,
				global_position,
				DESPAWN_BEHIND_M
			):
				queue_free()


func _move_flight(delta: float) -> void:
	if _phase != FlyPhase.ALIGN:
		super(delta)
		return
	# Mirroring can be a substantial sideways move after a blocked pass.
	# Give it the same lookahead and hull sweep as forward flight.
	var offset := mirror_align_position(global_position, _target.global_position, _hold_x) - global_position
	if _flight_field(global_position.x, _terrain):
		offset = offset.limit_length(ALIGN_CATCH_UP_MPS * delta)
	_advance_flight(offset + velocity * delta, delta)
	if _waiting_for_cliffs:
		return
	if not _lock_announced and xz_distance_to_target() <= LOCK_RANGE_M and _has_clear_aim():
		_lock_announced = true
		EnemyAudio.follow(self, &"drone_lock")
	if _should_begin_charge():
		_begin_charge()


func _should_begin_charge() -> bool:
	var player_pos := _target.global_position
	var aligned := mirror_align_position(global_position, player_pos, _hold_x)
	var ahead := westbound_ahead_m(aligned.x, player_pos.x)
	return should_begin_charge(ahead)


func _begin_charge() -> void:
	_phase = FlyPhase.CHARGE
	_charge_heading = charge_heading_xz(global_position, _target.global_position)
	_charge_clearance_m = terrain_clearance_m(global_position, _terrain)
	if can_fire_weapons():
		_start_spin()


func _start_spin() -> void:
	_spin_left = SPIN_UP_SEC
	if _skin_vfx:
		_skin_vfx.set_barrel_drive(SPIN_UP_SEC)
	_mg_cooldown = 0.0
	EnemyAudio.follow(self, &"gun_spin")


func _cruise_target_y(ground: float) -> float:
	if _phase == FlyPhase.CHARGE or _phase == FlyPhase.EXIT:
		return follow_terrain_y(ground, _charge_clearance_m)
	return super(ground)


func _snap_to_cruise_height(instant: bool, delta: float = 0.016) -> void:
	if (_phase == FlyPhase.CHARGE or _phase == FlyPhase.EXIT) and not _flight_field(global_position.x, _terrain):
		global_position.y = _cruise_target_y(flight_ground_y(global_position, _terrain))
		velocity.y = 0.0
		return
	super._snap_to_cruise_height(instant, delta)


func _tick_charge_steering(delta: float) -> void:
	var desired := heading_toward_player_xz(global_position, _target.global_position)
	_charge_heading = CombatDrone.rotate_heading_toward(
		_charge_heading,
		desired,
		CHARGE_TURN_RATE_DEG,
		delta
	)


func _try_pass_damage() -> void:
	if _pass_damage_dealt or _phase != FlyPhase.CHARGE:
		return
	if not player_in_pass_hitbox(global_position, _target.global_position) or not _has_clear_aim():
		return
	_deal_pass_damage()


func _check_pass_transition() -> void:
	if _phase != FlyPhase.CHARGE:
		return
	if not has_passed_player_on_x(
		global_position.x,
		_target.global_position.x,
		_charge_heading.x
	):
		return
	_begin_exit()


func _deal_pass_damage() -> void:
	if _pass_damage_dealt:
		return
	_pass_damage_dealt = true
	DroneLaserBlastScript.apply_damage(get_tree(), PASS_DAMAGE, _target, _charge_heading)


func _begin_exit() -> void:
	_phase = FlyPhase.EXIT
	_exit_left = EXIT_DESPAWN_SEC
	EnemyAudio.follow(self, &"gun_pass")


func _update_weapons(delta: float) -> void:
	if not can_fire_weapons():
		if _skin_vfx and (_spin_left > 0.0 or _burst_playing):
			_skin_vfx.set_barrel_drive(0.0)
		if _spin_left > 0.0:
			EnemyAudio.stop(self, &"gun_spin")
			_spin_left = 0.0
		if _burst_playing:
			EnemyAudio.stop(self, &"gun_burst")
			_burst_playing = false
		_stop_muzzle_flash()
		return
	if not _burst_playing and _spin_left <= 0.0:
		_start_spin()
	_spin_left = maxf(_spin_left - delta, 0.0)
	if _gun_pivot:
		# The imported barrel points along the pivot's local +Z.
		var pitch := MG_AIM_PITCH_DEG * smoothstep(0.0, SPIN_UP_SEC, SPIN_UP_SEC - _spin_left)
		var aim := straight_fire_direction(_charge_heading, pitch)
		_gun_pivot.look_at(_gun_pivot.global_position + aim, Vector3.UP, true)
	if _spin_left > 0.0:
		return
	if _burst_playing:
		_mg_cooldown -= delta
	if _mg_cooldown > 0.000001:
		return
	if not _burst_playing:
		EnemyAudio.follow(self, &"gun_burst")
		_burst_playing = true
	_fire_mg_round()
	# Carry fractional ticks forward so the tracer cadence stays on the 20 Hz belt.
	_mg_cooldown += MG_FIRE_INTERVAL_SEC


func _fire_mg_round() -> void:
	if _skin_vfx:
		_skin_vfx.barrel_fired()
	var aim_dir := straight_fire_direction(_charge_heading, MG_AIM_PITCH_DEG)
	DroneMgRoundScript.fire(
		get_tree(),
		aim_dir,
		_terrain,
		DroneMgRoundScript.SPEED_MPS,
		_gun_barrel,
		_tracer_size_ref,
		_target
	)
	if _muzzle_flash != null:
		_muzzle_flash.flash()


func _stop_muzzle_flash() -> void:
	if _muzzle_flash != null:
		_muzzle_flash.stop()


static func straight_fire_direction(flat_heading: Vector3, pitch_deg: float) -> Vector3:
	var fwd := Vector3(flat_heading.x, 0.0, flat_heading.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(-1.0, 0.0, 0.0)
	else:
		fwd = fwd.normalized()
	var pitch := deg_to_rad(clampf(pitch_deg, 5.0, 85.0))
	return Vector3(
		fwd.x * cos(pitch),
		-sin(pitch),
		fwd.z * cos(pitch)
	).normalized()


static func right_from_facing(facing_xz: Vector3) -> Vector3:
	var fwd := Vector3(facing_xz.x, 0.0, facing_xz.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(-1.0, 0.0, 0.0)
	else:
		fwd = fwd.normalized()
	return Vector3(fwd.z, 0.0, -fwd.x)


static func lateral_offset_m(
	drone_pos: Vector3,
	player_pos: Vector3,
	facing_xz: Vector3
) -> float:
	var right := right_from_facing(facing_xz)
	var offset := Vector3(drone_pos.x - player_pos.x, 0.0, drone_pos.z - player_pos.z)
	return offset.dot(right)


static func ahead_offset_m(
	drone_pos: Vector3,
	player_pos: Vector3,
	facing_xz: Vector3
) -> float:
	var fwd := Vector3(facing_xz.x, 0.0, facing_xz.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(-1.0, 0.0, 0.0)
	else:
		fwd = fwd.normalized()
	var offset := Vector3(drone_pos.x - player_pos.x, 0.0, drone_pos.z - player_pos.z)
	return offset.dot(fwd)


## Keep a constant hover over local sand so a charge rides hills and valleys.
static func follow_terrain_y(ground_y: float, clearance_m: float) -> float:
	return ground_y + maxf(clearance_m, 0.0)


static func terrain_clearance_m(world: Vector3, terrain: TerrainManager) -> float:
	var ground_y := flight_ground_y(world, terrain)
	return maxf(CRUISE_HEIGHT_M, world.y - ground_y)


## Locked at spawn X; mirrors player Z while aligning. Height comes from cruise snap.
static func mirror_align_position(
	drone_pos: Vector3,
	player_pos: Vector3,
	hold_x: float
) -> Vector3:
	return Vector3(hold_x, drone_pos.y, player_pos.z)


## Westbound run: player east of the drone reads as positive ahead meters.
static func westbound_ahead_m(drone_x: float, player_x: float) -> float:
	return player_x - drone_x


## Straight east/west pass; heading steers toward the player with a capped turn rate.
static func charge_heading_xz(drone_pos: Vector3, player_pos: Vector3) -> Vector3:
	return heading_toward_player_xz(drone_pos, player_pos)


static func heading_toward_player_xz(from: Vector3, to: Vector3) -> Vector3:
	var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
	if flat.length_squared() < 0.0001:
		return Vector3(1.0, 0.0, 0.0)
	return flat.normalized()


static func align_velocity_z(
	drone_pos: Vector3,
	player_pos: Vector3,
	_player_velocity_xz: Vector3,
	_catch_up_speed_mps: float
) -> Vector3:
	var mirrored := mirror_align_position(drone_pos, player_pos, drone_pos.x)
	if is_equal_approx(mirrored.z, drone_pos.z):
		return Vector3.ZERO
	return Vector3(0.0, 0.0, signf(mirrored.z - drone_pos.z))


static func align_velocity_xz(
	drone_pos: Vector3,
	player_pos: Vector3,
	_lane_forward: Vector3,
	player_velocity_xz: Vector3,
	catch_up_speed_mps: float
) -> Vector3:
	return align_velocity_z(drone_pos, player_pos, player_velocity_xz, catch_up_speed_mps)


## When the drone is west of a westbound player, run east through their lane position.
static func lane_pass_heading(
	drone_pos: Vector3,
	player_pos: Vector3,
	lane_forward: Vector3
) -> Vector3:
	var to_player := Vector3(player_pos.x - drone_pos.x, 0.0, player_pos.z - drone_pos.z)
	if to_player.length_squared() < 0.0001:
		return Vector3(-lane_forward.x, 0.0, -lane_forward.z).normalized()
	return to_player.normalized()


static func player_in_pass_hitbox(drone_pos: Vector3, player_pos: Vector3) -> bool:
	var offset := player_pos - drone_pos
	return (
		absf(offset.x) <= PASS_HIT_HALF_XZ_M
		and absf(offset.z) <= PASS_HIT_HALF_XZ_M
		and offset.y <= PASS_HIT_ABOVE_M
		and offset.y >= -PASS_HIT_BELOW_M
	)


static func has_passed_player_on_x(
	drone_x: float,
	player_x: float,
	heading_x: float,
	margin_m: float = 1.0
) -> bool:
	if heading_x > 0.01:
		return drone_x >= player_x + margin_m
	if heading_x < -0.01:
		return drone_x <= player_x - margin_m
	return absf(drone_x - player_x) >= margin_m


static func should_begin_charge(ahead_m: float) -> bool:
	return ahead_m <= CHARGE_TRIGGER_M
