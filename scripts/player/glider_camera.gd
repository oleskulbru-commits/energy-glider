class_name GliderCamera
extends Camera3D

@export var distance_presets: Array[float] = [3.8, 6.0, 9.5]
@export var pivot_height: float = 0.9
@export var look_height: float = 1.4
@export var look_ahead: float = 14.0
@export var height_distance_scale: float = 0.11
@export var air_height_bonus: float = 0.5
@export var look_rate: float = 4.0
@export var camera_fov: float = 78.0
@export var camera_fov_speed_boost: float = 4.0
@export var boost_fov_degrees: float = 6.0
@export var min_camera_ground_clearance: float = 1.2
@export var camera_collision_backoff: float = 0.6
@export var preset_blend_rate: float = 6.0
@export var min_zoom_distance: float = 3.8
@export var max_zoom_distance: float = 9.5
@export var zoom_wheel_step: float = 0.55
@export var zoom_smooth_rate: float = 12.0
@export var max_look_yaw_deg: float = 180.0
@export var default_pitch_deg: float = 12.0
@export var fall_pitch_max_deg: float = 18.0
@export var fall_pitch_speed_ref: float = 12.0
@export var fall_pitch_rate: float = 5.0
@export var land_pitch_recover_rate: float = 2.0
@export var land_recover_min_sec: float = 0.35
@export var land_recover_max_sec: float = 0.85
@export var speed_shake_enabled: bool = true
@export var speed_shake_strength_at_max: float = 1.55
@export var handheld_rot_amplitude_deg: float = 1.25
@export var handheld_rot_frequency: float = 0.58
@export var handheld_smoothing: float = 18.0
@export var impact_shake_enabled: bool = true
@export var max_impact_trauma: float = 1.35
@export var impact_trauma_decay: float = 1.35
@export var impact_rot_amplitude_deg: float = 3.6
@export var impact_shake_frequency: float = 0.85
@export var impact_shake_smoothing: float = 16.0

const Motion := preload("res://scripts/player/glider_camera_motion.gd")
const Framing := preload("res://scripts/player/glider_camera_framing.gd")
const MIN_VELOCITY_YAW_SPEED := 1.5
const SPEED_BLEND_START := 5.0
const SPEED_BLEND_END := 18.0
const MAX_VELOCITY_YAW_BLEND := 0.65
const STEER_VELOCITY_YAW_BLEND := 0.3
const CRUISE_CHASE_STIFFNESS := 6.0
const STEER_CHASE_STIFFNESS := 3.5
const CHASE_DAMPING := 5.5
const STEER_LAG_SCALE := 0.6
const FOV_RATE := 4.0
const TERRAIN_BUFFER_SPEED := 22.0
const MOUSE_YAW_SENSITIVITY := 0.0022
const MOUSE_PITCH_SENSITIVITY := 0.0018
const MAX_LOOK_PITCH_DEG := 35.0
const LOOK_RECENTER_DELAY := 3.0
const LOOK_RECENTER_RAMP_TIME := 0.46
const LOOK_RECENTER_LAG := 0.12
const LOOK_RECENTER_YAW_SPEED := deg_to_rad(125.0)
const LOOK_RECENTER_PITCH_SPEED := deg_to_rad(48.0)
const TERRAIN_PROBE_STEP := 1.5
const TERRAIN_LEAD_SEC := 0.16
const TERRAIN_MAX_LEAD := 6.0
const CREST_GROUND_WEIGHT := 0.51
const CREST_MAX_DROP := 0.58
const TERRAIN_RISE_RATE := 9.0
const TERRAIN_STEEP_RISE_RATE := 20.0
const TERRAIN_RETURN_RATE := 5.0
const TERRAIN_RISE_SPEED := deg_to_rad(108.0)
const TERRAIN_RETURN_SPEED := deg_to_rad(45.0)

var reduced_motion := false

var _distance_index := 1
var _distance := 6.0
var _distance_target := 6.0
var _motion := Motion.new()
var _framing := Framing.new()
var _board: GliderPlayer
var _last_pivot := Vector3.INF
var _orbit_yaw := 0.0
var _orbit_initialized := false
var _manual_look := Vector2.ZERO
var _look_pitch_offset := 0.0
var _terrain_pitch := -PI / 2.0
var _look_idle_time := 0.0
var _mouse_look_enabled := true
var _fov_blend := 0.0
var _fall_pitch := 0.0
var _was_airborne := false
var _land_recover_blend := 0.0
var _land_recover_strength := 0.0
var _land_recover_pitch_latch := 0.0
var _hard_snap := false
var _orbit_hold := false
var _handheld_time := 0.0
var _handheld_rot := Vector3.ZERO
var _handheld_rot_noise: FastNoiseLite
var _impact_trauma := 0.0
var _impact_time := 0.0
var _impact_rot := Vector3.ZERO
var _impact_rot_noise: FastNoiseLite


func _ready() -> void:
	top_level = true
	current = true
	_board = get_parent() as GliderPlayer
	if _board:
		_board.landed.connect(_landing)
	fov = camera_fov
	_distance = _active_preset_distance()
	_distance_target = _distance
	_look_pitch_offset = _rest_pitch()
	_setup_handheld_noise()
	_setup_impact_noise()
	add_to_group("glider_camera")


func get_camera_node() -> Camera3D:
	return self


func follow(
	target: Node3D,
	body_yaw: float,
	velocity: Vector3,
	delta: float,
	grounded: bool,
	terrain_manager: TerrainManager,
	steering: bool = false,
	speed_bonus: float = 0.0
) -> void:
	var snap := _hard_snap
	_hard_snap = false

	var speed := MathUtil.horizontal_speed(velocity)
	var descent_speed := maxf(0.0, -velocity.y)

	var player_pos := target.global_position
	var pivot := player_pos + Vector3(0.0, pivot_height, 0.0)

	var riding := not _board or (target == _board and not _board.is_run_ended())
	var boosting := riding and _board != null and _board.is_boost_active()
	var cut := snap or pivot.distance_squared_to(_last_pivot) > 64.0
	var reset_motion := cut or not riding or reduced_motion
	var previous_pivot := _last_pivot
	var previous_view := global_transform
	_last_pivot = pivot
	_update_landing_recovery(grounded, delta, snap)

	if snap:
		_fall_pitch = 0.0
	else:
		_update_fall_pitch(descent_speed, grounded, delta)

	if snap or not _orbit_initialized:
		_orbit_yaw = body_yaw
		_orbit_initialized = true

	if _mouse_look_enabled and not snap and not _orbit_hold:
		_update_orbit_recenter(body_yaw, delta)

	_update_zoom_distance(delta, snap)

	var boom_forward := MathUtil.yaw_forward(_orbit_yaw)
	var boom_pitch := compute_boom_pitch(
		_look_pitch_offset,
		_fall_pitch,
		_rest_pitch(),
		deg_to_rad(MAX_LOOK_PITCH_DEG)
	)
	var arm := (Vector3.UP * sin(boom_pitch) - boom_forward * cos(boom_pitch)) * _distance
	if reset_motion or not speed_shake_enabled:
		_motion.reset_follow(speed, body_yaw, grounded, boosting, _orbit_hold)
		_framing.reset()
	else:
		var view_weight := smoothstep(0.0, 0.85, cos(_orbit_yaw - body_yaw))
		view_weight *= compute_fall_pitch_weight(_look_pitch_offset, _rest_pitch(), deg_to_rad(MAX_LOOK_PITCH_DEG))
		arm += _motion.step_follow(delta, body_yaw, speed, velocity.y, grounded, steering,
				boosting, _orbit_hold, boom_forward, view_weight)
		if terrain_manager:
			arm += _framing.step(terrain_manager, player_pos, boom_forward, speed, grounded,
					_distance, view_weight * (1.0 - _motion.aim), delta)
		else:
			_framing.reset()
	var compression := 0.0
	if reset_motion or not impact_shake_enabled:
		_motion.clear_impacts()
	else:
		arm += _motion.step_impacts(delta, boom_forward)
		compression = _motion.step_landing(delta)
		arm.y -= compression
	if terrain_manager != null:
		arm = _clear_terrain(terrain_manager, pivot, arm, boom_pitch, velocity, delta, snap, grounded and riding)
	else:
		_terrain_pitch = -PI / 2.0
	global_position = _enforce_camera_floor(pivot + arm, terrain_manager)

	# Carry the focus down with most of the suspension travel. The rider
	# still feels the impact without throwing the horizon upwards.
	var look_target := pivot + Vector3.UP * (look_height - 0.65 * compression)
	if terrain_manager != null and terrain_manager.home_hangar:
		_clear_hangar(terrain_manager, look_target)
	look_at(look_target, Vector3.UP)
	if not is_zero_approx(_motion.bank):
		rotate_object_local(Vector3.FORWARD, _motion.bank)
	var cruise := GliderPhysics.cruise_speed_for(speed_bonus)
	_apply_handheld_offset(delta, speed, snap, cruise)
	_apply_impact_offset(delta, snap)
	if cut:
		reset_physics_interpolation()
	elif not _manual_look.is_zero_approx() and is_physics_interpolated_and_enabled():
		_apply_live_look(previous_view, previous_pivot, pivot, terrain_manager)
	_manual_look = Vector2.ZERO

	var speed_t := clampf(speed / cruise, 0.0, 1.0)
	var fov_t := 1.0 if snap else 1.0 - exp(-FOV_RATE * delta)
	_fov_blend = lerpf(_fov_blend, speed_t, fov_t)
	fov = camera_fov + camera_fov_speed_boost * _fov_blend + boost_fov_degrees * _motion.boost + _framing.extra_fov


## Apply deliberate look input to both interpolation endpoints. The weapon
## already uses this tick's orbit. Keep interpolating travel with the board.
func _apply_live_look(previous: Transform3D, anchor: Vector3, pivot: Vector3, terrain: TerrainManager) -> void:
	var current_view := global_transform
	if is_zero_approx(_manual_look.y):
		# A horizontal turn should still ease over a crest.
		var turn := Basis(Vector3.UP, _manual_look.x)
		previous = Transform3D(turn * previous.basis, anchor + turn * (previous.origin - anchor))
	else:
		# Use the pitch that actually cleared the terrain, including its limits.
		previous = current_view.translated(anchor - pivot)
	previous.origin = _enforce_camera_floor(previous.origin, terrain)
	global_transform = previous
	if terrain != null and terrain.home_hangar:
		_clear_hangar(terrain, anchor + Vector3.UP * look_height)
	reset_physics_interpolation()
	global_transform = current_view


## The player can orbit and zoom under a solid roof. Shorten the boom along
## the view ray while obstructed, without changing their selected zoom.
func _clear_hangar(terrain: TerrainManager, focus: Vector3) -> void:
	if Vector2(focus.x, focus.z).distance_squared_to(terrain.run_origin) > 30.0 * 30.0:
		return
	var query := PhysicsRayQueryParameters3D.create(focus, global_position, 16)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var point: Vector3 = hit.position
	var distance := maxf(0.05, focus.distance_to(point) - 0.24)
	global_position = focus + focus.direction_to(global_position) * distance


func add_impact_trauma(amount: float, direction := Vector3.ZERO) -> void:
	if not impact_shake_enabled or reduced_motion or amount <= 0.0:
		return
	_impact_trauma = minf(_impact_trauma + amount, max_impact_trauma)
	_motion.kick(direction, amount)


func wall_contact(normal: Vector3, impact: float, slide: Vector3) -> void:
	if not impact_shake_enabled or reduced_motion:
		return
	_motion.kick(normal, clampf(impact / 40.0, 0.0, 1.0))
	_motion.scrape(normal, slide.length())


func _landing(approach: float) -> void:
	if impact_shake_enabled and not reduced_motion:
		_motion.land(smoothstep(3.0, 14.0, approach))


func get_impact_trauma() -> float:
	return _impact_trauma


func cycle_distance_preset() -> void:
	if distance_presets.is_empty():
		return
	_distance_index = (_distance_index + 1) % distance_presets.size()
	_distance_target = _active_preset_distance()
	_distance = _distance_target


func apply_zoom(wheel_delta: float) -> void:
	if not _mouse_look_enabled or is_zero_approx(wheel_delta):
		return
	var step := zoom_wheel_step if zoom_wheel_step > 0.0 else 0.55
	_distance_target = clampf(
		_distance_target - wheel_delta * step,
		min_zoom_distance,
		max_zoom_distance
	)
	_sync_distance_index_to_nearest()


func get_follow_yaw() -> float:
	return _orbit_yaw


## Orbit relative to the board, before terrain clearance, falls and camera shake.
## Positive pitch means looking down.
func get_look_offset(body_yaw: float) -> Vector2:
	if not _orbit_initialized:
		return Vector2.ZERO
	return Vector2(angle_difference(body_yaw, _orbit_yaw), _look_pitch_offset - _rest_pitch())


func get_forward_flat() -> Vector3:
	return MathUtil.yaw_forward(get_follow_yaw())


func apply_look_input(rel_x: float, rel_y: float) -> void:
	_rotate_view(rel_x * MOUSE_YAW_SENSITIVITY, rel_y * MOUSE_PITCH_SENSITIVITY)


func apply_stick_input(stick: Vector2, delta: float) -> void:
	_rotate_view(stick.x * deg_to_rad(195.0) * delta, stick.y * deg_to_rad(120.0) * delta)


func _rotate_view(yaw_delta: float, pitch_delta: float) -> void:
	if not _mouse_look_enabled:
		return
	_look_idle_time = 0.0
	var previous_pitch := _look_pitch_offset
	_orbit_yaw -= yaw_delta
	_look_pitch_offset += pitch_delta
	var rest_pitch := _rest_pitch()
	var max_pitch := deg_to_rad(MAX_LOOK_PITCH_DEG)
	_look_pitch_offset = clampf(
		_look_pitch_offset,
		rest_pitch - max_pitch,
		rest_pitch + max_pitch
	)
	_manual_look += Vector2(-yaw_delta, _look_pitch_offset - previous_pitch)


func set_orbit_hold(held: bool) -> void:
	_orbit_hold = held
	if held:
		_look_idle_time = 0.0


func set_mouse_look_enabled(enabled: bool) -> void:
	_mouse_look_enabled = enabled


func is_mouse_look_enabled() -> bool:
	return _mouse_look_enabled


func snap_follow_yaw(yaw: float) -> void:
	_manual_look = Vector2.ZERO
	_orbit_yaw = yaw
	_look_pitch_offset = _rest_pitch()
	_look_idle_time = 0.0
	_orbit_initialized = true


func request_hard_snap() -> void:
	_hard_snap = true


func reset_follow_state() -> void:
	_manual_look = Vector2.ZERO
	_last_pivot = Vector3.INF
	_motion.reset_follow(0.0, 0.0, true, false, false)
	_motion.clear_impacts()
	_framing.reset()
	_orbit_initialized = false
	_terrain_pitch = -PI / 2.0
	_look_pitch_offset = _rest_pitch()
	_look_idle_time = 0.0
	_fov_blend = 0.0
	_fall_pitch = 0.0
	_reset_landing_recovery()
	_reset_handheld()
	_impact_trauma = 0.0
	_impact_time = 0.0
	_impact_rot = Vector3.ZERO
	fov = camera_fov


func _update_orbit_recenter(body_yaw: float, delta: float) -> void:
	_look_idle_time += delta
	if _look_idle_time < LOOK_RECENTER_DELAY:
		return

	var yaw_error := angle_diff(_orbit_yaw, body_yaw)
	var pitch_error := _rest_pitch() - _look_pitch_offset
	if is_zero_approx(yaw_error) and is_zero_approx(pitch_error):
		_orbit_yaw = body_yaw
		_look_pitch_offset = _rest_pitch()
		return

	# Use one return time so a diagonal glance settles on both axes together.
	# Large turns approach the speed limits. Small corrections ease to rest.
	var ramp := smoothstep(0.0, LOOK_RECENTER_RAMP_TIME, _look_idle_time - LOOK_RECENTER_DELAY)
	var yaw_time := yaw_error / LOOK_RECENTER_YAW_SPEED
	var pitch_time := pitch_error / LOOK_RECENTER_PITCH_SPEED
	var response := sqrt(LOOK_RECENTER_LAG * LOOK_RECENTER_LAG + yaw_time * yaw_time + pitch_time * pitch_time)
	var t := 1.0 - exp(-ramp * delta / response)
	_orbit_yaw += yaw_error * t
	_look_pitch_offset += pitch_error * t


func _rest_pitch() -> float:
	return deg_to_rad(default_pitch_deg)


func _update_zoom_distance(delta: float, snap: bool) -> void:
	if snap or is_equal_approx(_distance, _distance_target):
		_distance = _distance_target
		return
	var rate := zoom_smooth_rate if zoom_smooth_rate > 0.0 else 12.0
	var t := 1.0 - exp(-rate * delta)
	_distance = lerpf(_distance, _distance_target, t)


func _setup_handheld_noise() -> void:
	_handheld_rot_noise = FastNoiseLite.new()
	_handheld_rot_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_handheld_rot_noise.seed = 9031
	_handheld_rot_noise.frequency = handheld_rot_frequency


func _setup_impact_noise() -> void:
	_impact_rot_noise = FastNoiseLite.new()
	_impact_rot_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_impact_rot_noise.seed = 12007
	_impact_rot_noise.frequency = impact_shake_frequency


func _reset_handheld() -> void:
	_handheld_time = 0.0
	_handheld_rot = Vector3.ZERO


func _apply_handheld_offset(delta: float, speed: float, snap: bool, cruise_max: float) -> void:
	if snap or not speed_shake_enabled or reduced_motion:
		_reset_handheld()
		return

	_handheld_time += delta
	var intensity := compute_speed_shake_intensity(
		speed,
		cruise_max,
		speed_shake_strength_at_max * _motion.handheld_scale
	)
	var sample_rot := sample_handheld_rotation(
		_handheld_time,
		_handheld_rot_noise,
		deg_to_rad(handheld_rot_amplitude_deg),
		intensity
	)
	var smooth_t := clampf(handheld_smoothing * delta, 0.0, 1.0)
	_handheld_rot = _handheld_rot.lerp(sample_rot, smooth_t)

	rotate_object_local(Vector3.UP, _handheld_rot.y)
	rotate_object_local(Vector3.RIGHT, _handheld_rot.x)
	rotate_object_local(Vector3.FORWARD, _handheld_rot.z)


func _apply_impact_offset(delta: float, snap: bool) -> void:
	if snap or not impact_shake_enabled or reduced_motion:
		_impact_trauma = 0.0
		_impact_time = 0.0
		_impact_rot = Vector3.ZERO
		return
	_impact_trauma = maxf(_impact_trauma - impact_trauma_decay * delta, 0.0)
	if _impact_trauma <= 0.001:
		_impact_rot = _impact_rot.lerp(Vector3.ZERO, clampf(impact_shake_smoothing * delta, 0.0, 1.0))
		if _impact_rot.length_squared() <= 0.000001:
			_impact_rot = Vector3.ZERO
		if _impact_rot == Vector3.ZERO:
			return
	else:
		_impact_time += delta
		var amp := deg_to_rad(impact_rot_amplitude_deg) * _impact_trauma * _impact_trauma
		amp *= lerpf(0.72, 0.15, _motion.aim)
		var sample_rot := sample_handheld_rotation(
			_impact_time,
			_impact_rot_noise,
			amp,
			1.0
		)
		var smooth_t := clampf(impact_shake_smoothing * delta, 0.0, 1.0)
		_impact_rot = _impact_rot.lerp(sample_rot, smooth_t)

	rotate_object_local(Vector3.UP, _impact_rot.y)
	rotate_object_local(Vector3.RIGHT, _impact_rot.x)
	rotate_object_local(Vector3.FORWARD, _impact_rot.z)


func _reset_landing_recovery() -> void:
	_was_airborne = false
	_land_recover_blend = 0.0
	_land_recover_strength = 0.0
	_land_recover_pitch_latch = 0.0


func _update_landing_recovery(grounded: bool, delta: float, snap: bool) -> void:
	if snap:
		_reset_landing_recovery()
		return

	if grounded and _was_airborne:
		var max_pitch_rad := deg_to_rad(fall_pitch_max_deg)
		_land_recover_strength = clampf(
			absf(_fall_pitch) / maxf(max_pitch_rad, 0.001),
			0.0,
			1.0
		)
		_land_recover_blend = 1.0
		_land_recover_pitch_latch = _fall_pitch

	if grounded and _land_recover_blend > 0.0:
		var duration := compute_land_recover_duration(
			_land_recover_strength,
			land_recover_min_sec,
			land_recover_max_sec
		)
		_land_recover_blend = step_land_recover_blend(_land_recover_blend, delta, duration)
	elif not grounded:
		_land_recover_blend = 0.0
		_land_recover_strength = 0.0

	_was_airborne = not grounded


func _update_fall_pitch(descent_speed: float, grounded: bool, delta: float) -> void:
	var target_fall_pitch := 0.0
	var pitch_rate := fall_pitch_rate
	if not grounded:
		target_fall_pitch = compute_fall_pitch(
			descent_speed,
			fall_pitch_max_deg,
			fall_pitch_speed_ref
		)
	elif _land_recover_blend > 0.0:
		# Ease both the target and its response back to cruise. Switching rates
		# in one tick caused a second hitch well after touchdown.
		var remaining := smoothstep(0.0, 1.0, _land_recover_blend)
		target_fall_pitch = _land_recover_pitch_latch * remaining
		pitch_rate = lerpf(fall_pitch_rate, land_pitch_recover_rate, remaining)
	var pitch_t := 1.0 - exp(-maxf(pitch_rate, 0.0) * delta)
	_fall_pitch = lerpf(_fall_pitch, target_fall_pitch, pitch_t)


static func angle_diff(from_yaw: float, to_yaw: float) -> float:
	return MathUtil.angle_diff(from_yaw, to_yaw)


static func compute_orbit_look_blend(look_yaw_offset: float, max_look_yaw_deg: float) -> float:
	if max_look_yaw_deg <= 0.0:
		return 0.0
	var wrapped_offset := wrapf(look_yaw_offset, -PI, PI)
	return clampf(absf(wrapped_offset) / deg_to_rad(max_look_yaw_deg), 0.0, 1.0)


static func compute_effective_look_ahead(
	look_ahead: float,
	look_yaw_offset: float,
	max_look_yaw_deg: float
) -> float:
	var orbit_blend := compute_orbit_look_blend(look_yaw_offset, max_look_yaw_deg)
	return lerpf(look_ahead, 0.0, orbit_blend)


static func compute_fall_pitch(
	descent_speed: float,
	max_deg: float,
	speed_ref: float
) -> float:
	if descent_speed <= 0.5:
		return 0.0
	var t := clampf(descent_speed / maxf(speed_ref, 0.001), 0.0, 1.0)
	# Positive raises the boom so look_at aims down at the sand, not the sky.
	return deg_to_rad(max_deg) * t


static func compute_fall_pitch_weight(
	look_pitch: float,
	rest_pitch: float,
	max_look_pitch_rad: float
) -> float:
	if max_look_pitch_rad <= 0.0:
		return 1.0
	return 1.0 - clampf(absf(look_pitch - rest_pitch) / max_look_pitch_rad, 0.0, 1.0)


static func compute_boom_pitch(
	look_pitch: float,
	fall_pitch: float,
	rest_pitch: float,
	max_look_pitch_rad: float
) -> float:
	return look_pitch + fall_pitch * compute_fall_pitch_weight(
		look_pitch,
		rest_pitch,
		max_look_pitch_rad
	)


static func compute_land_recover_duration(
	strength: float,
	min_sec: float,
	max_sec: float
) -> float:
	return lerpf(min_sec, max_sec, clampf(strength, 0.0, 1.0))


static func step_land_recover_blend(blend: float, delta: float, duration: float) -> float:
	return maxf(0.0, blend - delta / maxf(duration, 0.001))


static func compute_speed_shake_ratio(speed: float, cruise_max_speed: float) -> float:
	return speed / maxf(cruise_max_speed, 0.001)


static func compute_speed_shake_intensity(
	speed: float,
	cruise_max_speed: float,
	strength_at_max: float
) -> float:
	return strength_at_max * compute_speed_shake_ratio(speed, cruise_max_speed)


static func sample_handheld_rotation(
	time: float,
	rot_noise: FastNoiseLite,
	rot_amp: float,
	intensity: float
) -> Vector3:
	var rot_scale := rot_amp * intensity
	return Vector3(
		rot_noise.get_noise_1d(time + 300.0),
		rot_noise.get_noise_1d(time + 400.0),
		rot_noise.get_noise_1d(time + 500.0)
	) * rot_scale


static func step_chase_yaw(
	chase_yaw: float,
	chase_yaw_velocity: float,
	target_yaw: float,
	delta: float,
	stiffness: float,
	damping: float
) -> Dictionary:
	var yaw_error := angle_diff(chase_yaw, target_yaw)
	var next_velocity := chase_yaw_velocity + yaw_error * stiffness * delta
	next_velocity *= exp(-damping * delta)
	var next_yaw := chase_yaw + next_velocity * delta
	return {
		"chase_yaw": next_yaw,
		"chase_yaw_velocity": next_velocity,
	}


func _active_preset_distance() -> float:
	if distance_presets.is_empty():
		return 6.0
	return distance_presets[_distance_index % distance_presets.size()]


func _sync_distance_index_to_nearest() -> void:
	if distance_presets.is_empty():
		return
	var best_index := 0
	var best_delta := absf(_distance_target - distance_presets[0])
	for i in distance_presets.size():
		var delta_dist := absf(_distance_target - distance_presets[i])
		if delta_dist < best_delta:
			best_delta = delta_dist
			best_index = i
	_distance_index = best_index


func _enforce_camera_floor(pos: Vector3, terrain_manager: TerrainManager) -> Vector3:
	if terrain_manager == null:
		return pos

	var floor_y := terrain_manager.sample_height(pos.x, pos.z) + min_camera_ground_clearance
	pos.y = maxf(pos.y, floor_y)
	return pos


func _clear_terrain(
	terrain: TerrainManager,
	pivot: Vector3,
	arm: Vector3,
	base_pitch: float,
	velocity: Vector3,
	delta: float,
	snap: bool,
	grounded: bool
) -> Vector3:
	# Swing up over the highest point along the sightline. Keep the player's
	# pitch and zoom intact even when a crest lies between two clear endpoints.
	var flat := Vector3(arm.x, 0.0, arm.z)
	var span_xz := flat.length()
	var back := flat / span_xz
	var pitch := atan2(arm.y, span_xz)
	var reach := arm.length() if arm.y < 0.0 else span_xz
	var speed := velocity.length()
	var buffer := camera_collision_backoff * smoothstep(0.0, TERRAIN_BUFFER_SPEED, speed)
	var clearance := min_camera_ground_clearance + buffer
	# Keep the original zoom's probe budget. Spread those probes a little
	# farther apart during a boost so the last one always reaches the lens.
	var base_reach := _distance * cos(maxf(0.0, base_pitch))
	var steps := clampi(ceili(base_reach / TERRAIN_PROBE_STEP), 1, 16)
	var step := maxf(TERRAIN_PROBE_STEP, reach / steps)
	var slope := -INF
	var sightline := -INF
	var rim_y := 0.0
	for i in range(1, steps + 1):
		var span := minf(i * step, reach)
		var p := pivot + back * span
		var margin := lerpf(camera_collision_backoff, clearance, span / reach)
		var rise := terrain.sample_height(p.x, p.z) - pivot.y
		if _framing.watch_drops and i == 1:
			rim_y = pivot.y + rise
		slope = maxf(slope, (rise + margin) / span)
		sightline = maxf(sightline, (rise + near) / span)

	# Look a fraction of a second ahead of the lens so a rising dune starts
	# lifting the camera before it needs the hard clearance limit.
	var limit := atan(slope)
	var goal := limit
	if not snap and speed > 1.0:
		var ahead := pivot + (velocity * TERRAIN_LEAD_SEC).limit_length(TERRAIN_MAX_LEAD)
		# A fast descent ends at the surface. Don't pitch up for a predicted
		# player position beneath the sand.
		var ground := terrain.sample_height(ahead.x, ahead.z)
		if _framing.watch_drops:
			_framing.observe_drop(rim_y, ground)
		var surface := ground + pivot_height + GliderPhysics.BASE_HEIGHT
		ahead.y = maxf(ahead.y, surface)
		if grounded:
			# At a rounded crest the velocity tangent runs above the downslope.
			# Start lifting earlier, without following the bottom of a fissure.
			ahead.y -= minf(CREST_MAX_DROP, (ahead.y - surface) * CREST_GROUND_WEIGHT)
		var p := ahead + back * reach
		var rise := terrain.sample_height(p.x, p.z) + clearance - ahead.y
		goal = maxf(goal, atan2(rise, reach))
	if snap or maxf(_terrain_pitch, goal) <= pitch:
		_terrain_pitch = limit
	elif goal > _terrain_pitch:
		# Use the buffer to ease over a crest. Only actual obstructions should
		# override the turn speed. The lens floor is checked at its final XZ.
		var start := maxf(pitch, _terrain_pitch)
		# A steep ridge can consume the buffer in just a few ticks at short
		# zoom. Speed up for the actual slope, never for the forecast alone.
		var urgency := smoothstep(deg_to_rad(4.0), deg_to_rad(9.0), limit - start)
		var rise_rate := lerpf(TERRAIN_RISE_RATE, TERRAIN_STEEP_RISE_RATE, urgency)
		var rise_t := 1.0 - exp(-rise_rate * delta)
		var eased := lerpf(start, goal, rise_t)
		_terrain_pitch = maxf(atan(sightline), move_toward(start, eased, TERRAIN_RISE_SPEED * delta))
	else:
		# A sudden drop below a crest should ease back to the requested view,
		# even if the ground disappears far below the glider.
		var settle := maxf(goal, pitch - deg_to_rad(0.5))
		var eased := lerpf(_terrain_pitch, settle, 1.0 - exp(-TERRAIN_RETURN_RATE * delta))
		_terrain_pitch = move_toward(_terrain_pitch, eased, TERRAIN_RETURN_SPEED * delta)
	if pitch >= _terrain_pitch:
		return arm
	return (back * cos(_terrain_pitch) + Vector3.UP * sin(_terrain_pitch)) * arm.length()
