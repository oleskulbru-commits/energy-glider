class_name GliderCamera
extends Camera3D

@export var distance_presets: Array[float] = [3.8, 6.0, 9.5]
@export var pivot_height: float = 0.9
@export var look_height: float = 1.4
@export var look_ahead: float = 14.0
@export var height_distance_scale: float = 0.11
@export var air_height_bonus: float = 0.5
@export var follow_rate: float = 5.0
@export var look_rate: float = 4.0
@export var camera_fov: float = 78.0
@export var camera_fov_speed_boost: float = 6.0
@export var tunnel_fov_boost: float = 3.0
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
@export var air_focus_rate_scale: float = 2.8
@export var air_look_velocity_blend: float = 0.6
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
const SPEED_FOV_REF := 22.0
const MOUSE_YAW_SENSITIVITY := 0.0022
const MOUSE_PITCH_SENSITIVITY := 0.0018
const MAX_LOOK_PITCH_DEG := 35.0
const LOOK_OFFSET_SPRING := 8.0
const LOOK_OFFSET_DAMPING := 6.0
const LOOK_RECENTER_DELAY := 3.0
const LOOK_RECENTER_RAMP_TIME := 1.4
const LOOK_STEER_RECENTER_SCALE := 0.45
const LOOK_SPEED_RECENTER_REF := 18.0
const TERRAIN_PROBE_STEP := 1.5
const TERRAIN_LEAD_SEC := 0.16
const TERRAIN_MAX_LEAD := 6.0
const TERRAIN_RISE_RATE := 20.0
const TERRAIN_RETURN_RATE := 5.0
const TERRAIN_RISE_SPEED := deg_to_rad(108.0)
const TERRAIN_RETURN_SPEED := deg_to_rad(45.0)

var _distance_index := 1
var _distance := 6.0
var _distance_target := 6.0
var _terrain_lead := Vector3.ZERO
var _focus := Vector3.ZERO
var _look_focus := Vector3.ZERO
var _focus_initialized := false
var _orbit_yaw := 0.0
var _orbit_initialized := false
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
var _land_recover_vel_dir := Vector3.FORWARD
var _land_recover_look_blend := 0.0
var _hard_snap := false
var _orbit_hold := false
var _handheld_time := 0.0
var _handheld_rot := Vector3.ZERO
var _handheld_rot_noise: FastNoiseLite
var _impact_trauma := 0.0
var _rift_strength := 0.0
var _rift_clock := 0.0
var _impact_time := 0.0
var _impact_rot := Vector3.ZERO
var _impact_rot_noise: FastNoiseLite
var _storm_time := 0.0
var _storm_strength := 0.0
var _storm_sand: MultiMeshInstance3D
var _storm_material := ShaderMaterial.new()


func _ready() -> void:
	top_level = true
	current = true
	fov = camera_fov
	_distance = _active_preset_distance()
	_distance_target = _distance
	_look_pitch_offset = _rest_pitch()
	_setup_handheld_noise()
	_setup_impact_noise()
	add_to_group("glider_camera")


func get_camera_node() -> Camera3D:
	return self


func follow_underground(pos: Vector3, yaw: float) -> void:
	_reset_storm()
	var forward := MathUtil.yaw_forward(yaw)
	global_position = pos - forward * 5.0 + Vector3.UP * 1.65
	look_at(pos + Vector3.UP * 1.4 + forward * 4.0, Vector3.UP)
	fov = camera_fov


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
	if target is GliderPlayer and target.is_falling_into_rift():
		# Stay above the lip while following the board down.
		var direction := global_position.direction_to(target.global_position)
		if direction.length_squared() > 0.0 and absf(direction.y) < 0.9999:
			var aim := Basis.looking_at(direction).get_rotation_quaternion()
			global_basis = Basis(global_basis.get_rotation_quaternion().slerp(aim, 1.0 - exp(-7.0 * delta)))
		_apply_impact_offset(delta, false)
		return
	if target is GliderPlayer and target.is_underground():
		follow_underground(target.global_position, body_yaw)
		return
	var snap := _hard_snap
	_hard_snap = false

	var horizontal_vel := Vector3(velocity.x, 0.0, velocity.z)
	var speed := horizontal_vel.length()
	var speed_3d := velocity.length()
	var descent_speed := maxf(0.0, -velocity.y)

	var player_pos := target.global_position
	var pivot := player_pos + Vector3(0.0, pivot_height, 0.0)

	if snap or not _focus_initialized:
		_focus = pivot
		_look_focus = pivot + Vector3(0.0, look_height, 0.0)
		_focus_initialized = true

	_update_landing_recovery(grounded, speed_3d, velocity, delta, snap)
	var air_blend := _air_effect_blend(grounded)

	# Keep horizontal tracking immediate. Smooth small surface bumps without
	# lagging behind the rider on steep rises or jumps.
	var vertical_rate := follow_rate * lerpf(2.0, air_focus_rate_scale, air_blend)
	_focus.y = lerpf(_focus.y, pivot.y, 1.0 - exp(-vertical_rate * delta))
	var chase := pivot
	if not _orbit_hold:
		chase.y += clampf((_focus.y - pivot.y) * 0.55, -0.35, 0.35)

	if snap:
		_fall_pitch = 0.0
	else:
		_update_fall_pitch(descent_speed, grounded, delta)

	if snap or not _orbit_initialized:
		_orbit_yaw = body_yaw
		_orbit_initialized = true

	if snap:
		_orbit_yaw = body_yaw

	if _mouse_look_enabled and not snap and not _orbit_hold:
		_update_orbit_recenter(body_yaw, delta)

	_update_zoom_distance(delta, snap)

	var aim_yaw := _orbit_yaw
	var boom_forward := MathUtil.yaw_forward(aim_yaw)
	var boom_right := Vector3.UP.cross(boom_forward).normalized()
	var boom_back := -boom_forward
	var boom_pitch := compute_boom_pitch(
		_look_pitch_offset,
		_fall_pitch,
		_rest_pitch(),
		deg_to_rad(MAX_LOOK_PITCH_DEG)
	)
	if terrain_manager != null:
		boom_pitch = _clear_terrain(
			terrain_manager, pivot, boom_back, boom_pitch, velocity, delta, snap
		)
	else:
		_terrain_pitch = -PI / 2.0
	var arm := boom_back.rotated(boom_right, boom_pitch) * _distance
	global_position = _enforce_camera_floor(pivot + arm, terrain_manager)
	var lead := Vector3.ZERO
	if grounded and not _orbit_hold and speed > 3.0 and _look_idle_time >= LOOK_RECENTER_DELAY:
		var travel := horizontal_vel / speed
		var weight := smoothstep(3.0, 28.0, speed) * smoothstep(0.5, 1.0, travel.dot(boom_forward))
		if terrain_manager != null:
			var ahead := player_pos + travel * look_ahead
			var rise := terrain_manager.sample_height(ahead.x, ahead.z) - terrain_manager.sample_height(player_pos.x, player_pos.z)
			lead.y = clampf(rise * 0.12, -0.55, 0.45) * weight
		if steering:
			lead += boom_right * clampf(MathUtil.yaw_forward(body_yaw).dot(boom_right), -0.45, 0.45) * weight
	_terrain_lead = Vector3.ZERO if snap or _orbit_hold else _terrain_lead.lerp(lead, 1.0 - exp(-look_rate * delta))
	var look_target := chase + Vector3.UP * look_height + _terrain_lead
	_look_focus = look_target
	look_at(_look_focus, Vector3.UP)
	_apply_handheld_offset(delta, speed, snap, speed_bonus)
	_apply_impact_offset(delta, snap)
	_apply_rift_offset(delta, snap)
	_apply_storm(target, delta, snap)

	var speed_t := clampf(speed / SPEED_FOV_REF, 0.0, 1.0)
	var fov_t := 1.0 if snap else clampf(FOV_RATE * delta, 0.0, 1.0)
	_fov_blend = lerpf(_fov_blend, speed_t, fov_t)
	fov = lerpf(camera_fov, camera_fov + camera_fov_speed_boost, _fov_blend)
	if target is GliderPlayer:
		fov += tunnel_fov_boost * target.get_wind_visual_strength()


func _build_storm_sand() -> void:
	_storm_material.shader = preload("res://shaders/whirlwind_camera_sand.gdshader")
	var quad := QuadMesh.new()
	quad.material = _storm_material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	batch.instance_count = 560
	batch.custom_aabb = AABB(Vector3(-10, -6, -9), Vector3(20, 12, 9))
	for i in batch.instance_count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	_storm_sand = MultiMeshInstance3D.new()
	_storm_sand.name = "WhirlwindSand"
	_storm_sand.multimesh = batch
	_storm_sand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_storm_sand.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_storm_sand)


func _reset_storm() -> void:
	_storm_strength = 0.0
	_storm_time = 0.0
	if _storm_sand != null:
		_storm_sand.hide()


func _apply_storm(target: Node3D, delta: float, snap: bool) -> void:
	if snap or not target is GliderPlayer or target.is_run_ended() or not target.is_piloted():
		_reset_storm()
		return
	var caught: bool = target.is_caught_in_whirlwind()
	if not caught and _storm_strength <= 0.0:
		return
	if _storm_sand == null:
		_build_storm_sand()
	_storm_strength = move_toward(_storm_strength, 1.0 if caught else 0.0, delta * (9.0 if caught else 3.5))
	if _storm_strength <= 0.0:
		_reset_storm()
		return
	_storm_time += delta
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	_storm_sand.show()
	_storm_material.set_shader_parameter("elapsed", _storm_time)
	_storm_material.set_shader_parameter("intensity", _storm_strength * (0.28 if reduced else 1.0))
	if not impact_shake_enabled or reduced:
		return
	# Slow rolling buffets beneath rapid grit impacts. Never change the orbit or steering.
	var shake := sample_handheld_rotation(_storm_time * 13.0, _impact_rot_noise, deg_to_rad(3.2), _storm_strength)
	var buffet := sin(_storm_time * 11.0) * deg_to_rad(3.6) * _storm_strength
	rotate_object_local(Vector3.UP, shake.y)
	rotate_object_local(Vector3.RIGHT, shake.x)
	rotate_object_local(Vector3.FORWARD, buffet + shake.z)


func rumble_ground(strength: float) -> void:
	_rift_strength = maxf(_rift_strength, clampf(strength, 0.0, 1.0))


func _apply_rift_offset(delta: float, snap: bool) -> void:
	if _rift_strength <= 0.0:
		return
	if snap or not impact_shake_enabled or GameSettings.preferences.get("reduced", false):
		_rift_strength = 0.0
		return
	_rift_clock += delta
	var tremor := sample_handheld_rotation(_rift_clock * 18.0, _impact_rot_noise, deg_to_rad(1.9), _rift_strength)
	var heave := sin(_rift_clock * 17.0) * 0.075 + sin(_rift_clock * 49.0) * 0.027
	translate_object_local(Vector3.UP * heave * _rift_strength)
	rotate_object_local(Vector3.RIGHT, tremor.x)
	rotate_object_local(Vector3.UP, tremor.y * 0.6)
	rotate_object_local(Vector3.FORWARD, tremor.z + sin(_rift_clock * 8.0) * deg_to_rad(1.1) * _rift_strength)
	_rift_strength = move_toward(_rift_strength, 0.0, delta * 1.8)


func add_impact_trauma(amount: float) -> void:
	if not impact_shake_enabled or amount <= 0.0:
		return
	_impact_trauma = minf(_impact_trauma + amount, max_impact_trauma)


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
	if not _mouse_look_enabled:
		return
	_look_idle_time = 0.0
	_orbit_yaw -= rel_x * MOUSE_YAW_SENSITIVITY
	_look_pitch_offset += rel_y * MOUSE_PITCH_SENSITIVITY
	var rest_pitch := _rest_pitch()
	var max_pitch := deg_to_rad(MAX_LOOK_PITCH_DEG)
	_look_pitch_offset = clampf(
		_look_pitch_offset,
		rest_pitch - max_pitch,
		rest_pitch + max_pitch
	)


func set_orbit_hold(held: bool) -> void:
	_orbit_hold = held
	if held:
		_look_idle_time = 0.0


func set_mouse_look_enabled(enabled: bool) -> void:
	_mouse_look_enabled = enabled


func is_mouse_look_enabled() -> bool:
	return _mouse_look_enabled


func snap_follow_yaw(yaw: float) -> void:
	_orbit_yaw = yaw
	_look_pitch_offset = _rest_pitch()
	_look_idle_time = 0.0
	_orbit_initialized = true


func request_hard_snap() -> void:
	_hard_snap = true


func reset_follow_state() -> void:
	_reset_storm()
	_focus_initialized = false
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

	var rest_pitch := _rest_pitch()
	var yaw_error := absf(angle_diff(_orbit_yaw, body_yaw))
	var pitch_error := absf(_look_pitch_offset - rest_pitch)
	if yaw_error < 0.001 and pitch_error < 0.001:
		_orbit_yaw = body_yaw
		_look_pitch_offset = rest_pitch
		return

	var ramp := clampf(
		(_look_idle_time - LOOK_RECENTER_DELAY) / LOOK_RECENTER_RAMP_TIME,
		0.0,
		1.0
	)
	var rate := lerpf(LOOK_OFFSET_SPRING * 0.35, LOOK_OFFSET_SPRING, ramp)
	var t := clampf(rate * delta, 0.0, 1.0)
	_orbit_yaw = lerp_angle(_orbit_yaw, body_yaw, t)
	_look_pitch_offset = lerpf(_look_pitch_offset, rest_pitch, t)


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


func _apply_handheld_offset(delta: float, speed: float, snap: bool, speed_bonus: float) -> void:
	if snap or not speed_shake_enabled:
		_reset_handheld()
		return

	_handheld_time += delta
	var cruise_max := GliderPhysics.cruise_speed_for(speed_bonus)
	var intensity := compute_speed_shake_intensity(
		speed,
		cruise_max,
		speed_shake_strength_at_max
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
	if snap or not impact_shake_enabled:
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
	_land_recover_vel_dir = Vector3.FORWARD
	_land_recover_look_blend = 0.0


func _update_landing_recovery(
	grounded: bool,
	speed_3d: float,
	velocity: Vector3,
	delta: float,
	snap: bool
) -> void:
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
		if speed_3d > 3.0:
			_land_recover_vel_dir = velocity / speed_3d
		_land_recover_look_blend = lerpf(
			air_look_velocity_blend * 0.35,
			air_look_velocity_blend,
			_land_recover_strength
		)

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


func _air_effect_blend(grounded: bool) -> float:
	if not grounded:
		return 1.0
	return _land_recover_blend * _land_recover_strength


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
		target_fall_pitch = _land_recover_pitch_latch * _land_recover_blend
		pitch_rate = land_pitch_recover_rate
	var pitch_t := clampf(pitch_rate * delta, 0.0, 1.0)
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
	back: Vector3,
	pitch: float,
	velocity: Vector3,
	delta: float,
	snap: bool
) -> float:
	# Swing up over the highest point along the sightline. Keep the player's
	# pitch and zoom intact even when a crest lies between two clear endpoints.
	var reach := maxf(0.01, _distance * cos(maxf(0.0, pitch)))
	var speed := velocity.length()
	var buffer := camera_collision_backoff * smoothstep(0.0, SPEED_FOV_REF, speed)
	var clearance := min_camera_ground_clearance + buffer
	# Keep inner samples fixed as zoom or fall pitch changes.
	var step := maxf(TERRAIN_PROBE_STEP, reach / 16.0)
	var steps := ceili(reach / step)
	var slope := -INF
	var sightline := -INF
	for i in range(1, steps + 1):
		var span := minf(i * step, reach)
		var p := pivot + back * span
		var margin := lerpf(camera_collision_backoff, clearance, span / reach)
		var rise := terrain.sample_height(p.x, p.z) - pivot.y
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
		ahead.y = maxf(ahead.y, ground + pivot_height + GliderPhysics.BASE_HEIGHT)
		var p := ahead + back * reach
		var rise := terrain.sample_height(p.x, p.z) + clearance - ahead.y
		goal = maxf(goal, atan2(rise, reach))
	if snap or maxf(_terrain_pitch, goal) <= pitch:
		_terrain_pitch = limit
	elif goal > _terrain_pitch:
		# Use the buffer to ease over a crest. Only actual obstructions should
		# override the turn speed. The lens floor is checked at its final XZ.
		var start := maxf(pitch, _terrain_pitch)
		var rise_t := 1.0 - exp(-TERRAIN_RISE_RATE * delta)
		var eased := lerpf(start, goal, rise_t)
		_terrain_pitch = maxf(atan(sightline), move_toward(start, eased, TERRAIN_RISE_SPEED * delta))
	else:
		# A sudden drop below a crest should ease back to the requested view,
		# even if the ground disappears far below the glider.
		var settle := maxf(goal, pitch - deg_to_rad(0.5))
		var eased := lerpf(_terrain_pitch, settle, 1.0 - exp(-TERRAIN_RETURN_RATE * delta))
		_terrain_pitch = move_toward(_terrain_pitch, eased, TERRAIN_RETURN_SPEED * delta)
	return maxf(pitch, _terrain_pitch)
