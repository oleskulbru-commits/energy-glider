class_name GliderPlayer
extends RigidBody3D

const GliderCameraScript = preload("res://scripts/player/glider_camera.gd")
const GliderHeadLookScript = preload("res://scripts/player/glider_head_look.gd")
const GliderPhysicsScript = preload("res://scripts/player/glider_physics.gd")
const QuicksandField := preload("res://scripts/world/quicksand_field.gd")
const Whirlwind := preload("res://scripts/vfx/whirlwind.gd")
const Sandstorm := preload("res://scripts/world/sandstorm_wall.gd")
const SPIN_DURATION := 1.15
var _captor: Whirlwind
var _spin_time := 0.0
var _whirl_grace := 0.0
var _spin_radial := Vector3.RIGHT
const VortexRoute := preload("res://scripts/player/vortex_route.gd")
const VortexTravel := preload("res://scripts/vfx/vortex_travel.gd")
const PLUNGE_TIME := 0.95
const Eruption := preload("res://scripts/vfx/vortex_eruption.gd")
const LAUNCH_HOLD := 4.0
const GliderInputScript = preload("res://scripts/input/glider_input.gd")
const TerrainProbesScript = preload("res://scripts/player/terrain_probes.gd")
const PlayerDeathSequenceScript = preload("res://scripts/player/player_death_sequence.gd")
const SandParticleVfxScript = preload("res://scripts/vfx/sand_particle_vfx.gd")
const GliderSandScript = preload("res://scripts/player/glider_sand.gd")
const LandingSandWave = preload("res://scripts/player/landing_sand_wave.gd")
const GliderAnimControllerScript = preload("res://scripts/player/glider_anim_controller.gd")

enum State { GROUNDED, GLIDING, VORTEX }

# Steering — A/D yaw the nose; boost turns a little slower. Q/E strafe.
# Air yaw, grip, and strafe are AIR_STEER_SCALE of the ground rates.
const SAIL_TURN_RATE := 1.05
const BOOST_TURN_RATE := 0.79
const TURN_RESPONSE := 5.0
const SAIL_STEER_GRIP_RATE := 1.85
const BOOST_STEER_GRIP_RATE := 1.35
const AIR_STEER_SCALE := 0.50
const MIN_STEER_SPEED := 0.5
const YAW_DAMPING := 3.2
const MAX_YAW_VELOCITY := 1.8
const STRAFE_ACCEL := 14.0


static func steering_mul(bonus: float) -> float:
	return 1.0 + clampf(bonus, 0.0, UpgradeCatalog.STEERING_CAP)

# Visual / terrain
const BANK_ANGLE := 42.0
const STRAFE_BANK_ANGLE := 8.0
## Seconds to reach full bank while steering (shorter = snappier turn-in).
const BANK_XFADE_IN_DURATION := 1.35
## Seconds to return toward level after releasing steer (longer = softer ease-out).
const BANK_XFADE_OUT_DURATION := 2.0
const BANK_RELEASE_BLEND := 0.35
const TURN_RELEASE_RESPONSE := 6.0
const YAW_RELEASE_DAMPING := 1.65
const SLIDE_BANK_ANGLE := 8.0
const SLIDE_BANK_MIN_MISALIGN_DEG := 10.0
const BOARD_BOTTOM_OFFSET := 0.005
const BOARD_HALF_LENGTH := 1.0
const BOARD_HALF_EXTENTS := Vector3(0.4, 0.075, 1.0)
const COLLISION_SHAPE_OFFSET := Vector3(0.0, 0.08, 0.0)
const CONTACT_MAX_DROP := 1.2
const TERRAIN_NORMAL_EPSILON := 1.2
const TERRAIN_ALIGN_RATE := 10.0
const AIR_TERRAIN_ALIGN_RATE := 16.0
const VISUAL_TILT_RATE := 12.0
const DIVE_MIN_PITCH_DEG := 24.0
const DIVE_MAX_PITCH_DEG := 45.0
const PREDICT_BLEND_RATE := 4.0
const PREDICT_BLEND_RELEASE_RATE := 2.5
const PREDICT_NORMAL_RATE := 8.0
const GROUND_NORMAL_MAX_STEP_DEG := 6.0
const BOOST_CLIMB_NORMAL_MAX_STEP_DEG := 12.0
const BOOST_CLIMB_CLIP_MAX := -0.02
const GROUND_CLIP_MAX := -0.06
const FLOOR_CORRECT_MAX_STEP := 0.06
const BOOST_CLIMB_FLOOR_CORRECT_MAX_STEP := 0.18
const AHEAD_RISE_NORMAL_MAX_STEP_DEG := 18.0
const PROBE_SPEED_DISTANCE_SCALE := 0.065
const PROBE_DISTANCE_SCALE_MAX := 2.0
const VISUAL_ALIGN_MAX_STEP_DEG := 4.5
const AHEAD_RISE_VISUAL_ALIGN_MAX_STEP_DEG := 7.0
const BOARD_PITCH_RATE := 6.0
const PITCH_NORMAL_RATE := 5.5
const PITCH_NORMAL_MAX_STEP_DEG := 3.5
const AHEAD_RISE_PITCH_RATE := 12.0
const AHEAD_RISE_PITCH_MAX_STEP_DEG := 10.0
const AIR_VELOCITY_PITCH_BLEND := 0.55
const AHEAD_NORMAL_MIN_SPEED := 3.5
const AHEAD_RISE_TRIGGER := 0.34
const AHEAD_RISE_FULL := 0.65
const AHEAD_RISE_WEIGHT_SCALE := 2.8
const PREDICT_PROBE_FORWARD_DISTANCE_NEAR := 1.5
const PREDICT_PROBE_FORWARD_DISTANCE_MID := 3.0
const PREDICT_PROBE_FORWARD_DISTANCE_FAR := 5.0
const PREDICT_PROBE_LATERAL := 0.35
const PREDICT_PROBE_VELOCITY_LOOKAHEAD := 3.0
const LAND_ALIGN_START_HEIGHT := 5.0
const LAND_ALIGN_DONE_HEIGHT := 1.0
const DESCENT_MOMENTUM_START := 0.92
const DESCENT_MOMENTUM_FULL := 1.08
const CREST_LIP_AHEAD_DROP := 0.48
const CREST_LIP_NOSE_DROP := 0.32
## Above both stock flat boost (34.58) and full unboosted descent (36.6).
const CREST_LIP_MIN_SPEED := 38.0
const LANDING_STABILIZE_DURATION := 0.3
const LANDING_FEEDBACK_DURATION := 1.6
const PERFECT_FEEDBACK_DURATION := 2.0
const GROUNDED_LOCK_DURATION := 0.4
const JUMP_INPUT_BUFFER := 0.18
const CREST_JUMP_GRACE := 0.12

# Hover clearance smoothing — physics reads eased clearance, state machine stays raw.
const CLEARANCE_SMOOTH_RATE_UP := 8.0
const CLEARANCE_SMOOTH_RATE_DOWN := 5.0
const CLEARANCE_MAX_RISE_RATE := 4.5
const CLEARANCE_MAX_DROP_RATE := 2.8
const CLEARANCE_PROBE_BLEND := 0.55
const CLEARANCE_PROBE_TRIGGER := 0.12
const CLEARANCE_SETTLE_BAND := 0.05
const CLEARANCE_SETTLE_RATE := 12.0
const HOVER_DECK_PLANE_BLEND := 0.5
const HOVER_DECK_PLANE_BLEND_MIN := 0.18
const DECK_PLANE_DISAGREE_REF_DEG := 14.0
const RISE_FACE_GRADE := 0.12
const CREST_LIP_MIN_GRADE := 0.08
const AHEAD_FAR_RISE_SCALE := 0.28
const GROUND_RAY_UP := 8.0
const GROUND_RAY_DOWN := 24.0

# Charge / boost
const CHARGE_MAX := 1.0
const CHARGE_MIN_BOOST := 0.05
const CHARGE_BOOST_DRAIN := 0.2
const CHARGE_SOLAR_RECHARGE := 0.04
const BATTERY_MAX := CHARGE_MAX * 10.0
const THRUSTER_OVERHEAT_DURATION := 4.0
const BOOST_MULTIPLIER := GliderPhysicsScript.BOOST_MULTIPLIER
const BRAKE_RAMP_SEC := 0.55
const COAST_DURATION := GliderPhysicsScript.COAST_DURATION
const HOVER_IDLE_SETTLE_SPEED := 0.35

@export var terrain_manager_path: NodePath
## When false (default), jump fires on Space press. When true, hold Space for jump_charge, release to launch.
@export var use_jump_hold_release := false

signal run_ended
signal boost_unlocked
signal jumped
signal landed(approach_speed: float)
signal ground_contact(inward_speed: float, sliding_speed: float)
signal tower_impact(point: Vector3, normal: Vector3, speed: float)
signal bastion_contact(body: StaticBody3D, speed: float)
signal rift_impact(point: Vector3, normal: Vector3, speed: float)

var _tower_impact_cooldown := 0.0

var _terrain_manager: TerrainManager
var _input: GliderInputScript
var _visual: Node3D
var _camera: GliderCameraScript
var _head_look: GliderHeadLookScript
var _impact_dust: GPUParticles3D
@onready var _landing_wave := get_node_or_null("LandingSandWave") as LandingSandWave
var _contact_sparks: CPUParticles3D

var _state: State = State.GROUNDED
var _yaw: float = 0.0
var _yaw_velocity: float = 0.0
var _storm_drift := Vector3.ZERO
var _turn_rate: float = 0.0
var _ground_normal := Vector3.UP
var _predictive_surface: TerrainProbesScript.SurfaceResult = null
var _predictive_normal := Vector3.UP
var _predictive_pitch_normal := Vector3.UP
var _smoothed_pitch_normal := Vector3.UP
var _smoothed_predict_blend := 0.0
var _smoothed_predictive_normal := Vector3.UP
var _smoothed_center_normal := Vector3.UP
var _manual_tilt := false
var _tilt_returning := false
var _tilt_pitch := 0.0
var _tilt_roll := 0.0
var _smoothed_visual_basis := Basis.IDENTITY
var _smoothed_clearance := GliderPhysicsScript.BASE_HEIGHT
var _board_pitch := 0.0
var _board_roll := 0.0
var _smoothed_bank := 0.0
var _bank_command := 0.0

var _charge := CHARGE_MAX
var _battery := 0.0
var _boost_unlocked := true
var _overheat_timer := 0.0
var _day_night: DayNightCycle
var _run_ended := false
var rift_field: Node
var _last_supported := Vector3.INF
var _fall_start := Transform3D.IDENTITY
var _fall_center := Vector3.INF
var _fall_time := 0.0
var _rift_contact := Vector3.INF
var _rift_hit_pose := Transform3D.IDENTITY
var _rift_hit_time := 0.0
var _rift_speed := 0.0
const RIFT_HIT_PAUSE := 0.13
var _end_reason := ""
var _piloted := true
var _pending_knockback := Vector3.ZERO
var _coast_timer := 0.0
var _brake_hold_time := 0.0
var _landing_feedback_timer := 0.0
var _landing_feedback_label := ""
var _landing_gain := 0.0
var _landing_stabilize_timer := 0.0
var _hull_integrity := 1.0
var _grounded_lock_timer := 0.0
var _airborne_time := 0.0
var _jump_cooldown := 0.0
var _jump_landing_grace_timer := 0.0
var _jump_anim_pending := false
var _jump_buffer_timer := 0.0
var _crest_jump_timer := 0.0
var _jump_charging := false
var _boost_anim_pending := false
var _was_boost_active := false
var _brake_anim_pending := false
var _was_brake_active := false
var _air_hold_horizontal_speed := 0.0
var _downhill_bonus := 0.0
var _launch_speed := 0.0
const ChannelSurface := preload("res://scripts/world/causeway_half_pipe.gd")
var _pipe_takeoff: ChannelSurface
var _channel_normal := Vector3.ZERO
var _launch_hold := 0.0
var _great_jump := false
var _jump_eon_x := -INF
var _launch_arc := false
var _wind := GliderPhysicsScript.WindMomentum.new()
var _sand_seconds := 0.0
var _sand_entry_speed := 0.0
var _jumped_into_air := false
var _vortex_site: QuicksandField.Site
var _vortex_elapsed := 0.0
var _vortex_start := Vector3.ZERO
var _vortex_surface := Vector3.ZERO
var _vortex_start_basis := Basis.IDENTITY
var _route: VortexRoute
var _travel_fx: VortexTravel
var _underground := false
var _chain_grace := 0.0
var _dive_recovery := 0.0
var _saved_collision_layer := 2
var _physics_ctx: GliderPhysicsScript.Context = null
var _last_physics_delta := 1.0 / 60.0
var _death_physics_active := false
var _death_sequence: Node


var velocity: Vector3:
	get:
		return linear_velocity
	set(value):
		linear_velocity = value


func _ready() -> void:
	_terrain_manager = get_node_or_null(terrain_manager_path) as TerrainManager if terrain_manager_path != NodePath() else null
	_input = _resolve_input()
	_visual = get_node_or_null("Visual") as Node3D
	_camera = get_node_or_null("GliderCamera") as GliderCameraScript
	if _camera == null:
		_camera = get_node_or_null("Camera3D") as GliderCameraScript
	# The menu uses the same skin with its own idle glance.
	var hero := get_node_or_null("Visual/GliderSkin/Model/GliderRoot/Hero_Rig/Skeleton3D") as Skeleton3D
	if hero != null and _camera != null:
		_head_look = GliderHeadLookScript.new(self, _camera)
		hero.add_child(_head_look)
	_impact_dust = get_node_or_null("ImpactDust") as GPUParticles3D
	if _impact_dust != null:
		SandParticleVfxScript.configure_gpu_impact_dust(_impact_dust)
	_sync_sand_emitter_materials()
	if _impact_dust != null and not _impact_dust.finished.is_connected(_on_impact_dust_finished):
		_impact_dust.finished.connect(_on_impact_dust_finished)
		_impact_dust.visible = false
	_setup_contact_sparks()
	_yaw = rotation.y

	if _terrain_manager != null:
		var spawn_x := global_position.x
		var spawn_z := global_position.z
		var spawn_y := _terrain_manager.sample_height(spawn_x, spawn_z) + GliderPhysicsScript.BASE_HEIGHT + 0.05
		global_position.y = spawn_y
		_ground_normal = _terrain_manager.sample_normal(spawn_x, spawn_z)
		_smoothed_predictive_normal = _ground_normal
		_smoothed_center_normal = _ground_normal
		_smoothed_pitch_normal = _ground_normal
		_smoothed_predict_blend = 1.0
		_sync_visual_basis_from_ground()
		_smoothed_clearance = _get_raw_clearance()

	if _input != null:
		_input.set_boost_input_enabled(_boost_unlocked)
	_day_night = get_tree().get_first_node_in_group("day_night_cycle") as DayNightCycle
	_death_sequence = get_node_or_null("PlayerDeathSequence")
	if _death_sequence == null:
		_death_sequence = PlayerDeathSequenceScript.new()
		_death_sequence.name = "PlayerDeathSequence"
		add_child(_death_sequence)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("kill_player") and not _run_ended:
		end_run("death")


func _physics_process(delta: float) -> void:
	if _input == null:
		_input = _resolve_input()
	if _input == null or not _piloted:
		return

	if _run_ended:
		if not _uses_external_camera():
			_update_camera(delta)
		return

	if _state == State.VORTEX or (_captor == null and _try_vortex_entry()):
		_last_supported = Vector3.INF
		_tick_vortex_entry(delta)
		if not _uses_external_camera():
			_update_camera(delta)
		return
	_sample_terrain(delta)
	_chain_grace = maxf(0.0, _chain_grace - delta)
	_dive_recovery = maxf(0.0, _dive_recovery - delta)
	if is_diving():
		_dive_recovery = 0.15
	# Steering and landing rewards act on the rider's own momentum.
	if _storm_drift != Vector3.ZERO:
		velocity -= _storm_drift
	if _captor == null:
		_apply_steering(delta)
	if _jump_cooldown > 0.0:
		_jump_cooldown = maxf(_jump_cooldown - delta, 0.0)
	if _jump_landing_grace_timer > 0.0:
		_jump_landing_grace_timer = maxf(_jump_landing_grace_timer - delta, 0.0)
	# Resolve contact before consuming a tap, and give takeoff priority over a passive lip launch.
	_try_touchdown()
	if _run_ended:
		return
	_try_jump(delta)
	if _state != State.GROUNDED or _captor != null:
		_last_supported = Vector3.INF
	elif _check_rift(_last_supported):
		return
	else:
		_last_supported = global_position
	if _state == State.GROUNDED:
		if _leaving_stone_edge(delta):
			_detach_from_crest_lip()
			_jump_landing_grace_timer = GliderPhysicsScript.JUMP_LANDING_GRACE
		elif _forward_support_lost():
			_detach_from_crest_lip()
	if _state == State.GLIDING:
		_airborne_time += delta
	else:
		_airborne_time = 0.0
	if _storm_drift != Vector3.ZERO:
		velocity += _storm_drift
	_update_charge(delta)
	_update_overheat(delta)
	_update_coast(delta)
	_update_landing_feedback(delta)
	_update_brake_ramp(delta)
	_update_orientation(delta)

	if not _uses_external_camera():
		_update_camera(delta)

	var boost_active := _is_boost_active()
	if boost_active and not _was_boost_active:
		_boost_anim_pending = true
		var anim := _get_anim_controller()
		if anim != null:
			anim.apply_boost_trigger_immediate()
	_was_boost_active = boost_active

	var brake_active := is_braking()
	if brake_active and not _was_brake_active:
		_brake_anim_pending = true
	_was_brake_active = brake_active

	_last_physics_delta = delta
	_physics_ctx = _build_physics_context()


func is_falling_into_rift() -> bool:
	return _fall_center != Vector3.INF


func _check_rift(previous := Vector3.INF) -> bool:
	if rift_field == null or _captor != null or freeze:
		return false
	var pos := global_position
	if previous == Vector3.INF or previous.distance_squared_to(pos) > 25.0:
		previous = pos
	# Sweep short steps so a fast board cannot skip the unsupported portion.
	var steps := maxi(1, ceili(previous.distance_to(pos) / 0.35))
	for i in range(1, steps + 1):
		var center: Vector3 = rift_field.fall_gap_at(previous.lerp(pos, float(i) / steps))
		if center == Vector3.INF:
			continue
		var health := get_node_or_null("../PlayerHealth") as PlayerHealth
		if health != null and health.invulnerable:
			return false
		_fall_start = global_transform
		_fall_center = center
		_fall_time = 0.0
		_plan_rift_impact(previous.lerp(pos, float(i) / steps))
		if health != null:
			health.fall_into_rift()
		if not _run_ended:
			end_run("death")
		return true
	return false


func _plan_rift_impact(entry: Vector3) -> void:
	_rift_contact = Vector3.INF
	var forward := _flat_yaw_forward()
	_rift_speed = maxf(velocity.dot(forward), 0.0)
	# Probe from the swept entry point so even a fast crossing hits the first bank.
	# A board travelling along an open chasm can simply fall clear of both walls.
	var reach := clampf(_rift_speed * 0.55, 3.0, 22.0)
	for i in range(1, ceili(reach / 0.15) + 1):
		var point := entry + forward * (i * 0.15)
		if rift_field.gap_at(point) != Vector3.INF:
			continue
		var travel := maxf((point - global_position).dot(forward) - 0.8, 0.0)
		_rift_hit_time = clampf(travel / maxf(_rift_speed, 8.0), 0.14, 0.55)
		var ground := _get_ground_y(point.x, point.z)
		if is_nan(ground):
			return
		point.y = minf(ground - 0.65, global_position.y - 1.1 - 6.0 * _rift_hit_time ** 2)
		_rift_contact = point
		var nose := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, deg_to_rad(37.0))
		# Local +Z points toward the nose, one metre from the board centre.
		_rift_hit_pose = Transform3D(nose * _visual.basis.inverse(), point - nose.z)
		return


func _rift_pose(t: float) -> Transform3D:
	var pose := _fall_start
	if _rift_contact == Vector3.INF:
		pose.origin = pose.origin.lerp(_fall_center, 1.0 - exp(-6.0 * t))
	else:
		if t < _rift_hit_time:
			var progress := t / _rift_hit_time
			pose = _fall_start.interpolate_with(_rift_hit_pose, progress)
			pose.origin.y = lerpf(_fall_start.origin.y, _rift_hit_pose.origin.y, progress * progress)
			return pose
		pose = _rift_hit_pose
		t = maxf(0.0, t - _rift_hit_time - RIFT_HIT_PAUSE)
		pose.origin -= _flat_yaw_forward() * (0.7 * (1.0 - exp(-5.0 * t)))
	pose.origin.y -= t * (3.0 + 12.0 * t)
	pose.basis = pose.basis.rotated(pose.basis.x.normalized(), 1.5 * t)
	return pose


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if is_falling_into_rift():
		var before := _fall_time
		_fall_time = minf(2.2, _fall_time + state.step)
		state.transform = _rift_pose(_fall_time)
		if _rift_contact != Vector3.INF and before < _rift_hit_time and _fall_time >= _rift_hit_time:
			rift_impact.emit(_rift_contact, -_flat_yaw_forward(), maxf(24.0, _rift_speed))
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		return
	if _piloted and not _run_ended:
		_check_tower_impact(state)
	if _run_ended and _death_physics_active:
		_apply_pending_knockback(state)
		return
	if _physics_ctx == null or _input == null or not _piloted or _run_ended:
		return

	var ctx := _physics_ctx
	# Remove last step's transport before acceleration, braking and speed caps.
	if _storm_drift != Vector3.ZERO:
		state.linear_velocity -= _unblocked_drift(state, _storm_drift)
		_storm_drift = Vector3.ZERO
	ctx.velocity = state.linear_velocity
	ctx.downhill_bonus = _downhill_bonus
	## Live input — ctx may be one physics frame stale vs IntegrateForces order.
	ctx.forward_held = _input.is_forward_held()
	ctx.boost_active = _is_boost_active()
	ctx.braking = is_braking()
	ctx.brake_strength = _brake_strength()
	var delta := maxf(_last_physics_delta, 0.0001)
	if _apply_whirlwind(state, delta):
		return
	var mass := maxf(self.mass, 0.001)
	var force := Vector3.ZERO
	if _launch_speed > 0.0:
		_launch_hold = maxf(0.0, _launch_hold - delta)
		if ctx.braking:
			_launch_hold = 0.0
		if _launch_hold <= 0.0:
			_launch_speed = move_toward(_launch_speed, 0.0, 12.0 * delta)
			if _launch_speed <= GliderPhysicsScript.cruise_speed_for(ctx.speed_bonus):
				_launch_speed = 0.0
		ctx.launch_speed = _launch_speed
	_apply_wind(state, ctx, delta)
	ctx.sand_limit = _quicksand_limit(state.transform.origin, state.linear_velocity, delta)
	var air_hold_speed := MathUtil.horizontal_speed(state.linear_velocity)
	ctx.on_bridge = false

	var channel: ChannelSurface
	if _state == State.GROUNDED:
		if _terrain_manager and _terrain_manager.causeway and not is_finite(ctx.sand_limit):
			var travel := MathUtil.horizontal(state.linear_velocity)
			var pos := state.transform.origin
			var course = _terrain_manager.causeway
			channel = course.channel_at(pos)
			if channel and course.dune_height(pos.x,pos.z)>channel.height(Vector2(pos.x,pos.z)):
				channel = null
			var next_y: float = -INF if channel else course.bridge_height(pos + travel * delta)
			if channel:
				_channel_normal = channel.normal(Vector2(pos.x,pos.z))
				ctx.ground_normal = _channel_normal
				ctx.downhill = MathUtil.horizontal(_channel_normal).normalized()
				ctx.slope_grade = _channel_normal.angle_to(Vector3.UP)
			elif is_finite(next_y):
				# Follow the crease vertically without steering along the diagonal cut.
				ctx.on_bridge = true
				var here: float = course.height_at(pos.x,pos.z,pos.y)
				if not is_finite(here) or absf(next_y-here)>2.0:
					here = next_y
				var error := here + GliderPhysicsScript.BASE_HEIGHT - pos.y
				state.linear_velocity.y = (next_y - here) / delta + clampf(error * 10.0,-3.0,3.0)
				ctx.velocity = state.linear_velocity
				ctx.thrust_forward = _flat_yaw_forward()
				ctx.downhill = MathUtil.horizontal(ctx.ground_normal).normalized()
		_air_hold_horizontal_speed = 0.0
		_downhill_bonus = GliderPhysicsScript.advance_downhill_bonus(ctx, delta)
		ctx.downhill_bonus = _downhill_bonus
		if channel:
			_ride_channel(state,ctx,channel,delta)
		else:
			force += GliderPhysicsScript.compute_ground_force(ctx, mass, delta)
		if not channel and not ctx.on_bridge:
			_apply_hover_forces(state, ctx, mass, delta)
			force += GliderPhysicsScript.compute_ground_scrape_force(ctx, mass)
	else:
		var gain := GliderPhysicsScript.dive_gain(ctx, delta)
		if gain > 0.0:
			_downhill_bonus += gain
			ctx.downhill_bonus = _downhill_bonus
			state.linear_velocity += MathUtil.horizontal(ctx.velocity).normalized() * gain
			ctx.velocity = state.linear_velocity
			air_hold_speed += gain
			_air_hold_horizontal_speed = air_hold_speed
		force += GliderPhysicsScript.compute_air_force(ctx, mass, delta)

	var constraint_mode := (
		GliderPhysicsScript.MODE_GROUNDED
		if _state == State.GROUNDED
		else GliderPhysicsScript.MODE_GLIDING
	)

	state.apply_central_force(force)
	if not channel:
		_channel_normal = Vector3.ZERO
		GliderPhysicsScript.apply_velocity_constraints(ctx,state.linear_velocity,constraint_mode,state)
		_enforce_floor_contact(state)
	if _pipe_takeoff:
		if _state!=State.GLIDING or state.linear_velocity.y<=0:
			_pipe_takeoff = null
		else:
			var pos := state.transform.origin
			var floor_y := _pipe_takeoff.height(Vector2(pos.x,pos.z))
			# As the board levels out, turn the climb into forward glide
			# without increasing the speed reached on the wall.
			if pos.y-floor_y>3.5:
				var lift := 9.0 if _jumped_into_air else 7.0
				var limit := lift*sqrt(GliderPhysicsScript.air_gravity_mul(ctx.glide_bonus))
				var v := state.linear_velocity
				if v.y>limit:
					var forward := MathUtil.horizontal(v).normalized()
					var glide := sqrt(v.length_squared()-limit*limit)
					state.linear_velocity = forward*glide+Vector3.UP*limit
					_air_hold_horizontal_speed = glide
				_pipe_takeoff = null
	_apply_pending_knockback(state)
	if is_finite(ctx.sand_limit):
		var v := state.linear_velocity
		var planar := MathUtil.horizontal(v).limit_length(ctx.sand_limit)
		state.linear_velocity = Vector3(planar.x, v.y, planar.z)
	if _state == State.GLIDING:
		_preserve_air_horizontal_speed(state, air_hold_speed)
	if _state == State.GLIDING:
		_apply_air_strafe(state, delta)
	if not is_finite(ctx.sand_limit) and _state != State.VORTEX:
		var storm = Sandstorm.at(self)
		if storm != null:
			_storm_drift = storm.push_velocity(
				state.transform.origin, _state == State.GLIDING, ctx.brake_strength, ctx.momentum_retention
			)
		# Share collision handling with storms so crosswinds never accumulate as thrust.
		for wind in get_tree().get_nodes_in_group("bastion_winds"):
			_storm_drift += wind.drift_at(state.transform.origin, _flat_yaw_forward())
		if _storm_drift != Vector3.ZERO:
			_storm_drift = _unblocked_drift(state, _storm_drift)
	if _state == State.GLIDING:
		if _great_jump and is_finite(_jump_eon_x):
			# Exceptional airtime (upgrades or a deep valley): ease off westward
			# momentum before the horde, leaving steering and descent intact.
			var remaining := state.transform.origin.x - _jump_eon_x - 60.0
			var west_limit := maxf(remaining, 0.0) * 0.6
			_storm_drift.x = maxf(_storm_drift.x, minf(0.0, -west_limit - state.linear_velocity.x))
			if state.linear_velocity.x < -west_limit:
				state.linear_velocity.x = -west_limit
				_air_hold_horizontal_speed = MathUtil.horizontal_speed(state.linear_velocity)
				_launch_hold = 0.0
				_launch_speed = 0.0
	if _storm_drift != Vector3.ZERO:
		state.linear_velocity += _storm_drift
	state.angular_velocity = Vector3(0.0, _yaw_velocity, 0.0)


func _unblocked_drift(state: PhysicsDirectBodyState3D, drift: Vector3) -> Vector3:
	# The solver already removed motion into solid walls. Subtracting it again
	# would give the rider a kick in the opposite direction.
	for i in state.get_contact_count():
		var normal := state.get_contact_local_normal(i)
		if absf(normal.y) < 0.7 and drift.dot(normal) < 0.0:
			drift = drift.slide(MathUtil.horizontal(normal).normalized())
	return drift


func is_caught_in_whirlwind() -> bool:
	return is_instance_valid(_captor)


func _apply_whirlwind(state: PhysicsDirectBodyState3D, delta: float) -> bool:
	_whirl_grace = maxf(0.0, _whirl_grace - delta)
	if _whirl_grace > 0.0 or _state == State.VORTEX or _great_jump:
		return false
	if not is_instance_valid(_captor) or not _captor.is_in_group("active_whirlwinds"):
		_captor = null
		var strongest := 0.0
		var nearest: Whirlwind
		for storm: Whirlwind in get_tree().get_nodes_in_group("active_whirlwinds"):
			var strength := storm.pull_strength(state.transform.origin)
			if strength > strongest:
				strongest = strength
				nearest = storm
		if nearest == null:
			return false
		var offset := MathUtil.horizontal(state.transform.origin - nearest.global_position)
		if strongest < 1.0:
			state.apply_central_force(-offset.normalized() * strongest * 48.0 * mass)
			return false
		_captor = nearest
		_turn_rate = 0.0
		_yaw_velocity = 0.0
		_spin_radial = offset.normalized() if offset.length_squared() > 0.001 else Vector3.RIGHT
		_spin_time = 0.0
		_clear_jump_input()
		_state = State.GLIDING
		_jumped_into_air = false
		_air_hold_horizontal_speed = 0.0
		_launch_arc = false
		_launch_hold = 0.0
		_launch_speed = 0.0
		clear_wind_momentum()

	_spin_time += delta
	var progress := minf(1.0, _spin_time / SPIN_DURATION)
	var size := inverse_lerp(20.0, 100.0, _captor.core_diameter)
	var radial := MathUtil.horizontal(state.transform.origin - _captor.global_position)
	if radial.length_squared() > 0.25:
		_spin_radial = radial.normalized()
	# The shader rotates from +X toward +Z. Throw along that same tangent.
	var tangent := _spin_radial.cross(Vector3.UP)
	var speed := lerpf(36.0, 52.0, size)
	var orbit := _captor.core_diameter * 0.22
	var inward := clampf((radial.length() - orbit) * 4.0, -15.0, 48.0)
	var target := tangent * speed - _spin_radial * inward + Vector3.UP * lerpf(16.0, 24.0, size)
	state.linear_velocity = state.linear_velocity.lerp(target, 1.0 - exp(-12.0 * delta))
	_jump_landing_grace_timer = 0.2
	# Follow the orbit, then lead the outward throw so release needs no snap.
	var release := (tangent + _spin_radial * 0.45).normalized()
	var heading := _yaw_from_horizontal(state.linear_velocity)
	heading = lerp_angle(heading, _yaw_from_horizontal(release), smoothstep(0.68, 1.0, progress))
	_yaw = lerp_angle(_yaw, heading, smoothstep(0.0, 0.24, _spin_time))
	state.transform = Transform3D(Basis(Vector3.UP, _yaw), state.transform.origin)
	state.angular_velocity = Vector3.ZERO
	if progress >= 1.0:
		_launch_speed = speed + 10.0
		_launch_hold = 0.6
		state.linear_velocity = release * _launch_speed + Vector3.UP * 8.0
		_captor = null
		_whirl_grace = 3.0
	return true


func _try_vortex_entry() -> bool:
	var point := Vector2(global_position.x, global_position.z)
	# Leave the opening before the same site can capture the rider again.
	if _vortex_site != null:
		if point.distance_to(_vortex_site.center) <= _vortex_site.opening_radius() + 1.0:
			return false
		_vortex_site = null
	if freeze or (is_gliding() and velocity.y > 0.0):
		return false
	var diving := is_diving() and velocity.y < 0.0
	var aerial_entry := diving or (is_gliding() and _jumped_into_air)
	# Boost bypasses the speed gate without widening the opening like a dive.
	if not aerial_entry and get_horizontal_speed() >= 5.0 and not _is_boost_active():
		return false
	for field in get_tree().get_nodes_in_group("quicksand"):
		var site: QuicksandField.Site = field.site_at(point)
		if site == null or not site.catches(point, aerial_entry):
			continue
		# Catch deliberate dives earlier while letting high flyovers pass.
		var catch_height := 3.5 if aerial_entry else GliderPhysicsScript.GLIDE_EXIT_HEIGHT
		if is_gliding() and _get_raw_clearance() > (6.0 if diving else catch_height):
			continue
		var ground := _get_ground_y(site.center.x, site.center.y)
		if is_nan(ground):
			continue
		_vortex_site = site
		_vortex_start = global_position
		_vortex_surface = Vector3(site.center.x, ground + GliderPhysicsScript.BASE_HEIGHT, site.center.y)
		_vortex_elapsed = 0.0
		_vortex_start_basis = _smoothed_visual_basis
		_route = VortexRoute.new()
		_route.plan(get_tree(), _terrain_manager, site.center, site.travel_m)
		if _terrain_manager != null and _terrain_manager.stream_chunks:
			_terrain_manager.ensure_loaded_at(Vector3(_route.destination.x, 0, _route.destination.y))
		if _camera != null:
			_travel_fx = VortexTravel.new()
			_camera.add_child(_travel_fx)
		_state = State.VORTEX
		_clear_jump_input()
		_jump_anim_pending = false
		_boost_anim_pending = false
		_brake_anim_pending = false
		_was_boost_active = false
		_was_brake_active = false
		_brake_hold_time = 0.0
		_landing_feedback_timer = 0.0
		_jumped_into_air = false
		_manual_tilt = false
		_tilt_returning = false
		_physics_ctx = null
		_storm_drift = Vector3.ZERO
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		_turn_rate = 0.0
		_yaw_velocity = 0.0
		freeze = true
		return true
	return false


func _tick_vortex_entry(delta: float) -> void:
	_vortex_elapsed += delta
	var seconds := _vortex_elapsed - PLUNGE_TIME
	var duration := _route.duration
	if seconds >= duration and _terrain_manager != null and not _terrain_manager.surface_ready_at(_route.destination):
		# Stay under cover if streaming has not finished building the exit.
		seconds = duration - 0.001
		_vortex_elapsed = PLUNGE_TIME + seconds
	if _travel_fx != null:
		_travel_fx.update_ride(seconds, duration)
	var pull := smoothstep(0.0, 0.55, _vortex_elapsed)
	var dive := Basis(Vector3.RIGHT, deg_to_rad(72.0))
	if seconds < 0.0:
		var plunge := smoothstep(0.28, PLUNGE_TIME, _vortex_elapsed)
		var depth := _vortex_site.plunge_depth()
		global_position = _vortex_start.lerp(_vortex_surface, pull) + Vector3.DOWN * depth * plunge
		_smoothed_visual_basis = _vortex_start_basis.slerp(dive, pull)
	else:
		var along := smoothstep(0.0, duration, seconds)
		var point := _vortex_site.center.lerp(_route.destination, along)
		var surface := _get_ground_y(point.x, point.y) + GliderPhysicsScript.BASE_HEIGHT
		_vortex_surface = Vector3(point.x, surface, point.y)
		_yaw = _route.yaw
		rotation.y = _yaw
		var rise := smoothstep(duration - 0.24, duration, seconds)
		var depth := lerpf(_vortex_site.plunge_depth(), 28.0, smoothstep(0.0, 0.23, seconds))
		global_position = _vortex_surface + Vector3.DOWN * depth * (1.0 - rise)
		_smoothed_visual_basis = dive.slerp(Basis.IDENTITY, smoothstep(0.0, 0.35, seconds))
		_underground = seconds < duration
		if _camera != null and _underground:
			_camera.follow_underground(global_position, _yaw)
	if _visual != null:
		_visual.basis = _smoothed_visual_basis
	if seconds >= duration:
		# Fade the cover over live flight, never over a frozen board.
		if _travel_fx != null:
			_travel_fx.fade_out()
			_travel_fx = null
		var moved := _route.destination != _vortex_site.center
		_finish_vortex_entry()
		if moved:
			_launch_from_vortex()


func _launch_from_vortex() -> void:
	var size := inverse_lerp(QuicksandField.BASE_RADIUS, QuicksandField.MAX_RADIUS, _vortex_site.radius)
	var angle := deg_to_rad(lerpf(25.0, 40.0, size))
	_begin_launch(lerpf(50.0, 65.0, size), angle, size)


func launch_bastion() -> void:
	var speed := clampf(get_horizontal_speed() + 12.0, 34.0, 52.0)
	_begin_launch(speed, deg_to_rad(28.0), 0.55)


func assist_jump_climb() -> void:
	_launch_speed = maxf(_launch_speed, 52.0)
	_launch_hold = maxf(_launch_hold, 0.25)


func is_great_jump_active() -> bool:
	return _great_jump


func launch_great_jump(eon_x := -INF) -> void:
	_jump_eon_x = eon_x
	var speed := clampf(52.0 + get_horizontal_speed() * 0.55, 60.0, 84.0)
	# Flatten the arc at higher entry speeds to limit the flight distance.
	var lift := lerpf(25.0, 19.0, inverse_lerp(60.0, 84.0, speed))
	_begin_launch(speed, atan2(lift, speed), 1.0, true)


func _begin_launch(speed: float, angle: float, size: float, great := false) -> void:
	_clear_jump_input()
	_jumped_into_air = false
	_airborne_time = 0.0
	_air_hold_horizontal_speed = 0.0
	_crest_jump_timer = 0.0
	_great_jump = great
	_launch_speed = speed
	_launch_hold = 11.0 if great else LAUNCH_HOLD
	_launch_arc = not great
	velocity = (_flat_yaw_forward() + Vector3.UP * tan(angle)) * _launch_speed
	_state = State.GLIDING
	_grounded_lock_timer = 0.0
	_landing_stabilize_timer = 0.0
	_jump_landing_grace_timer = GliderPhysicsScript.JUMP_LANDING_GRACE
	_jump_cooldown = GliderPhysicsScript.JUMP_COOLDOWN
	_smoothed_visual_basis = Basis(Vector3.RIGHT, -angle)
	if _visual != null:
		_visual.basis = _smoothed_visual_basis
	_physics_ctx = _build_physics_context()
	var burst := Eruption.new()
	add_child(burst)
	burst.top_level = true
	burst.global_transform = Transform3D(Basis(Vector3.UP, _yaw), global_position)
	burst.erupt(size, velocity)
	jumped.emit()


func is_underground() -> bool:
	return _underground


func get_travel_speed() -> float:
	if not _underground:
		return get_horizontal_speed()
	# Derivative of the smoothstep used for the horizontal trajectory.
	var t := clampf((_vortex_elapsed - PLUNGE_TIME) / _route.duration, 0.0, 1.0)
	return _vortex_site.center.distance_to(_route.destination) * 6.0 * t * (1.0 - t) / _route.duration


func _finish_vortex_entry() -> void:
	if _state != State.VORTEX:
		return
	if _travel_fx != null:
		_travel_fx.queue_free()
		_travel_fx = null
	_underground = false
	_route = null
	if _camera != null:
		_camera.snap_follow_yaw(_yaw)
		_camera.request_hard_snap()
	global_position = _vortex_surface
	_ground_normal = _sample_terrain_normal(global_position.x, global_position.z)
	_smoothed_center_normal = _ground_normal
	_predictive_pitch_normal = _ground_normal
	_great_jump = false
	_launch_speed = 0.0
	_launch_hold = 0.0
	_launch_arc = false
	_wind = GliderPhysicsScript.WindMomentum.new()
	_downhill_bonus = 0.0
	_sand_seconds = 0.0
	_state = State.GROUNDED
	_pending_knockback = Vector3.ZERO
	_air_hold_horizontal_speed = 0.0
	_airborne_time = 0.0
	_jump_landing_grace_timer = 0.0
	_crest_jump_timer = 0.0
	_grounded_lock_timer = GROUNDED_LOCK_DURATION
	_smoothed_clearance = GliderPhysicsScript.BASE_HEIGHT
	_sync_visual_basis_from_ground()
	freeze = false


func _check_tower_impact(state: PhysicsDirectBodyState3D) -> void:
	_tower_impact_cooldown = maxf(0.0, _tower_impact_cooldown - state.step)
	if _tower_impact_cooldown > 0.0:
		return
	# Jolt reports the pre-solve velocity at each contact. Use only motion into
	# the steel, and combine the contacts along the board into one hit.
	var best := -1
	var speed := 3.0
	for i in state.get_contact_count():
		var body := state.get_contact_collider_object(i) as StaticBody3D
		if body == null or not body.is_in_group(&"tower_structure"):
			continue
		var inward := -state.get_contact_local_velocity_at_position(i).dot(state.get_contact_local_normal(i))
		if body.is_in_group(&"bastion_wall"):
			bastion_contact.emit(body, inward)
		if inward > speed:
			speed = inward
			best = i
	if best >= 0:
		_tower_impact_cooldown = 0.22
		tower_impact.emit(state.get_contact_collider_position(best), state.get_contact_local_normal(best), speed)


func _quicksand_limit(pos: Vector3, motion: Vector3, delta: float) -> float:
	if is_grounded():
		for zone in get_tree().get_nodes_in_group("quicksand"):
			if not zone.contains_point(pos):
				continue
			if _sand_seconds == 0.0:
				_sand_entry_speed = maxf(4.0, MathUtil.horizontal_speed(motion))
			_sand_seconds += delta
			var multiplier := 2.0 if _is_boost_active() else 1.0
			if _sand_seconds >= 7.0:
				return 2.0 * multiplier
			var remaining := maxf(0.0, 1.0 - _sand_seconds / 1.0)
			# Boost raises the sustained speed without doubling incoming momentum.
			return lerpf(4.0 * multiplier, _sand_entry_speed, remaining * remaining)
	_sand_seconds = 0.0
	return INF


func _apply_wind(state: PhysicsDirectBodyState3D, ctx: GliderPhysicsScript.Context, delta: float) -> void:
	var planar := MathUtil.horizontal(state.linear_velocity)
	var speed := planar.length()
	var flow := 0.0
	if speed > 0.1:
		var best_alignment := -INF
		for tunnel in get_tree().get_nodes_in_group("wind_tunnels"):
			var causeway := tunnel.is_in_group("causeway_wind")
			if causeway:
				tunnel.prepare_approach(state.transform.origin,planar,delta)
			var candidate: float = tunnel.flow_at(state.transform.origin, planar)
			if candidate == 0.0:
				continue
			if not causeway:
				flow = candidate
				break
			var alignment := absf(planar.dot(tunnel.global_basis.x))
			if alignment > best_alignment:
				best_alignment = alignment
				flow = candidate
	var change := _wind.advance(flow, delta, ctx.braking)
	ctx.wind_bonus = _wind.bonus
	if change == 0.0 or speed <= 0.1:
		return
	# Recovering from a headwind must never propel an idle or braking board.
	if change > 0.0 and (ctx.braking or (flow == 0.0 and not (ctx.forward_held or ctx.boost_active))):
		return
	var new_speed := maxf(0.0, speed + change)
	state.linear_velocity += planar / speed * (new_speed - speed)
	ctx.velocity = state.linear_velocity
	if _air_hold_horizontal_speed > 0.0:
		# Adjust the lock itself so per-frame body damping does not accumulate.
		_air_hold_horizontal_speed = maxf(0.0, _air_hold_horizontal_speed + change)


func _apply_air_strafe(state: PhysicsDirectBodyState3D, delta: float) -> void:
	var strafe := _input.get_strafe()
	if absf(strafe) <= 0.01:
		return
	var lateral := Vector3.UP.cross(_flat_yaw_forward()).normalized()
	var current := state.linear_velocity.dot(lateral)
	var target := strafe * GliderPhysicsScript.STRAFE_SPEED
	if current * strafe >= target * strafe:
		return
	var next := move_toward(current, target, STRAFE_ACCEL * AIR_STEER_SCALE * delta)
	state.linear_velocity += lateral * (next - current)


func _preserve_air_horizontal_speed(state: PhysicsDirectBodyState3D, speed_before: float) -> void:
	## Holding W in air: lock XZ to the speed when hold started (capped). No ratchet.
	## Boost accelerates via compute_air_force — do not freeze XZ while boosting.
	if is_braking():
		_air_hold_horizontal_speed = 0.0
		return
	if _is_boost_active():
		## Clear lock so releasing boost while W is held re-locks at the new speed.
		_air_hold_horizontal_speed = 0.0
		return
	if not _input.is_forward_held() and _launch_speed <= 0.0:
		_air_hold_horizontal_speed = 0.0
		return
	var cap := GliderPhysicsScript.hard_speed_cap(_glider_speed_bonus(), _downhill_bonus, _wind.bonus, _launch_speed)
	if _air_hold_horizontal_speed < 0.1:
		_air_hold_horizontal_speed = minf(maxf(speed_before, 0.0), cap)
	if _air_hold_horizontal_speed < 0.1:
		return
	var keep := minf(_air_hold_horizontal_speed, cap)
	var h := MathUtil.horizontal(state.linear_velocity)
	var dir := h
	if dir.length_squared() < 0.0001:
		dir = MathUtil.horizontal(_board_forward_on_ground())
	if dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	state.linear_velocity.x = dir.x * keep
	state.linear_velocity.z = dir.z * keep


func _corner_hover_samples() -> Array:
	var points: Array = []
	if _predictive_surface == null:
		return points
	var climbing := _is_climbing(_downhill_dir(), _board_forward_on_ground())
	var include_nose := _is_boost_climb_active() or climbing
	var use_deck := climbing or _is_boost_climb_active()
	for sample in _predictive_surface.samples:
		if not sample.valid:
			continue
		if sample.tag == "corner" or (include_nose and TerrainProbesScript.is_nose_tag(sample.tag)):
			pass
		else:
			continue
		var point := GliderPhysicsScript.HoverPointSample.new()
		point.local_offset = sample.local_offset
		point.clearance = (
			_deck_probe_clearance_at(sample.local_offset)
			if use_deck
			else sample.clearance
		)
		point.normal = sample.normal
		point.valid = true
		points.append(point)
	return points


func _corner_clearance_spread() -> float:
	if _predictive_surface == null:
		return 0.0
	return TerrainProbesScript.clearance_spread(_predictive_surface.samples)


func _ride_channel(state: PhysicsDirectBodyState3D,ctx: GliderPhysicsScript.Context,
		channel: ChannelSurface,delta: float) -> void:
	# Drive in the local tangent plane. Rotating into the bank preserves
	# speed along the trough and trades cross-pipe speed for climb.
	var pos := state.transform.origin
	var point := Vector2(pos.x,pos.z)
	var up := _channel_normal
	var tilt := Quaternion(Vector3.UP,up)
	var planar := MathUtil.horizontal(tilt.inverse()*state.linear_velocity)
	ctx.velocity = planar
	ctx.thrust_forward = _flat_yaw_forward()
	ctx.on_bridge = true
	var drive := GliderPhysicsScript.compute_ground_force(ctx,1.0,delta)
	# Gravity resists the ascent and helps the rider carve back down.
	var gravity := MathUtil.horizontal(tilt.inverse()*Vector3.DOWN)*6.0
	planar += (drive+gravity)*delta
	var cap := GliderPhysicsScript.hard_speed_cap(ctx.speed_bonus,ctx.downhill_bonus,ctx.wind_bonus,ctx.launch_speed)
	var motion := tilt*planar.limit_length(cap)
	# Correct hover height independently of travel so a low board doesn't
	# get extra launch velocity. The physical walls still stop side impacts.
	var clearance := pos.y-channel.height(point)
	var correction := GliderPhysicsScript.BASE_HEIGHT-clearance
	var xf := state.transform
	xf.origin.y += clampf(correction*minf(1.0,delta*16.0),-delta*4,delta*4)
	state.transform = xf
	state.linear_velocity = motion
	ctx.velocity = motion


func _apply_hover_forces(
	state: PhysicsDirectBodyState3D,
	ctx: GliderPhysicsScript.Context,
	mass: float,
	delta: float,
	strength_scale: float = 1.0
) -> void:
	if (
		not ctx.climbing
		and not ctx.boost_active
		and _corner_clearance_spread() > CLEARANCE_PROBE_TRIGGER
	):
		state.apply_central_force(
			GliderPhysicsScript.compute_hover_force(ctx, mass, delta) * strength_scale
		)
		return

	var corner_forces := GliderPhysicsScript.compute_corner_hover_forces(
		ctx, mass, delta, _corner_hover_samples()
	)
	if corner_forces.is_empty():
		state.apply_central_force(
			GliderPhysicsScript.compute_hover_force(ctx, mass, delta) * strength_scale
		)
		return

	for hover_force in corner_forces:
		state.apply_force(
			hover_force.force * strength_scale,
			state.transform * hover_force.local_offset
		)


func _sample_terrain(delta: float) -> void:
	_update_predictive_probes()
	_update_smoothed_pitch_normal(delta)

	var normal_step := clampf(PREDICT_NORMAL_RATE * delta, 0.0, 1.0)
	_smoothed_predictive_normal = _slerp_normal(
		_smoothed_predictive_normal, _predictive_normal, normal_step
	)

	var raw_blend := _predictive_align_blend()
	var blend_rate := PREDICT_BLEND_RATE
	if raw_blend < _smoothed_predict_blend:
		blend_rate = PREDICT_BLEND_RELEASE_RATE
	var blend_step := clampf(blend_rate * delta, 0.0, 1.0)
	_smoothed_predict_blend = lerpf(_smoothed_predict_blend, raw_blend, blend_step)

	var center_normal := _sample_terrain_normal(global_position.x, global_position.z)
	_smoothed_center_normal = _slerp_normal(_smoothed_center_normal, center_normal, normal_step)

	var target_normal := _target_terrain_normal(_smoothed_predict_blend)

	var align_rate := TERRAIN_ALIGN_RATE
	if _state == State.GLIDING:
		align_rate = lerpf(TERRAIN_ALIGN_RATE * 0.5, AIR_TERRAIN_ALIGN_RATE, _smoothed_predict_blend)

	var align_step := clampf(align_rate * delta, 0.0, 1.0)
	var normal_turn := _ground_normal.angle_to(target_normal)
	var rise_lead := _ahead_rise_lead()
	var max_normal_step_deg := GROUND_NORMAL_MAX_STEP_DEG
	if _slope_grade() > GliderPhysicsScript.STEEP_CLIMB_GRADE:
		max_normal_step_deg = maxf(max_normal_step_deg, BOOST_CLIMB_NORMAL_MAX_STEP_DEG)
	if (
		_is_boost_active()
		and _slope_grade() > GliderPhysicsScript.CLIMB_DRAG_MIN_GRADE
	):
		max_normal_step_deg = BOOST_CLIMB_NORMAL_MAX_STEP_DEG
	# Only accelerate normal tracking on clear rising faces — avoid flat-noise false crest launches.
	if rise_lead > 0.0 and (
		_is_climbing(_downhill_dir(), _board_forward_on_ground())
		or _slope_grade() > RISE_FACE_GRADE
	):
		max_normal_step_deg = lerpf(
			max_normal_step_deg,
			AHEAD_RISE_NORMAL_MAX_STEP_DEG,
			rise_lead
		)
	if normal_turn > 0.0001:
		align_step = minf(align_step, deg_to_rad(max_normal_step_deg) / normal_turn)
	_ground_normal = _slerp_normal(_ground_normal, target_normal, align_step)
	_update_clearance_smooth(delta)


func _update_predictive_probes() -> void:
	var horizontal := _horizontal_velocity()
	var vel_local_x := 0.0
	var vel_local_z := 0.0
	if horizontal.length_squared() > 0.01:
		var vel_local: Vector3 = Basis.from_euler(Vector3(0.0, -_yaw, 0.0)) * horizontal
		vel_local_x = vel_local.x
		vel_local_z = vel_local.z

	var speed := horizontal.length()
	var dist_scale := 1.0 + clampf(
		speed * PROBE_SPEED_DISTANCE_SCALE,
		0.0,
		PROBE_DISTANCE_SCALE_MAX - 1.0
	)
	var specs := TerrainProbesScript.build_default_specs(
		BOARD_HALF_EXTENTS,
		BOARD_HALF_LENGTH,
		PackedFloat32Array([
			PREDICT_PROBE_FORWARD_DISTANCE_NEAR * dist_scale,
			PREDICT_PROBE_FORWARD_DISTANCE_MID * dist_scale,
			PREDICT_PROBE_FORWARD_DISTANCE_FAR * dist_scale,
		]),
		PREDICT_PROBE_LATERAL,
		PREDICT_PROBE_VELOCITY_LOOKAHEAD,
		true,
		vel_local_x,
		vel_local_z
	)

	var clamp_cb := Callable()
	if _state == State.GROUNDED and not _is_boost_climb_active():
		clamp_cb = Callable(self, "_clamp_contact_height")

	_predictive_surface = TerrainProbesScript.build_surface(
		global_position,
		_yaw,
		_probe_bottom_y_offset(),
		specs,
		Callable(self, "_sample_height_at"),
		Callable(self, "_sample_normal_at"),
		clamp_cb,
		_ground_normal
	)
	_predictive_normal = _derive_probe_normal()


func _ahead_rise_amount() -> float:
	## How much the board nose digs vs center (positive = face coming up under the deck).
	## Board-local by default — far ahead probes read whole dune faces as multi-meter walls.
	if _predictive_surface == null:
		return 0.0
	var center_c := NAN
	var nose_c := INF
	var far_c := INF
	for sample in _predictive_surface.samples:
		if not sample.valid:
			continue
		match sample.tag:
			"center":
				center_c = sample.clearance
			_:
				if TerrainProbesScript.is_nose_tag(sample.tag):
					nose_c = minf(nose_c, sample.clearance)
				elif TerrainProbesScript.is_ahead_tag(sample.tag):
					far_c = minf(far_c, sample.clearance)
	if is_nan(center_c) or nose_c == INF:
		return 0.0

	var board_rise := 0.0
	if _state == State.GROUNDED:
		var deck_center := _deck_probe_clearance_at(Vector3.ZERO)
		var deck_nose := INF
		for sample in _predictive_surface.samples:
			if not sample.valid:
				continue
			if TerrainProbesScript.is_nose_tag(sample.tag):
				deck_nose = minf(deck_nose, _deck_probe_clearance_at(sample.local_offset))
		if deck_nose != INF:
			board_rise = maxf(deck_center - deck_nose, 0.0)
		else:
			board_rise = maxf(center_c - nose_c, 0.0)
	else:
		board_rise = maxf(center_c - nose_c, 0.0)

	# True thruster climbs need foresight up the face; damp far probes so they don't saturate lead.
	if _is_boost_active() and far_c != INF:
		var far_rise := maxf(center_c - far_c, 0.0) * AHEAD_FAR_RISE_SCALE
		return maxf(board_rise, far_rise)
	return board_rise


func _ahead_rise_lead() -> float:
	return smoothstep(AHEAD_RISE_TRIGGER, AHEAD_RISE_FULL, _ahead_rise_amount())


func _derive_probe_normal() -> Vector3:
	if _predictive_surface == null:
		return _ground_normal

	var tangent_speed := velocity.slide(_ground_normal).length()
	var ahead_weight := smoothstep(
		AHEAD_NORMAL_MIN_SPEED - 1.2,
		AHEAD_NORMAL_MIN_SPEED + 0.8,
		tangent_speed
	)
	var rise_lead := _ahead_rise_lead()
	if rise_lead > 0.0 and (
		_is_climbing(_downhill_dir(), _board_forward_on_ground())
		or _slope_grade() > RISE_FACE_GRADE
	):
		ahead_weight *= lerpf(1.0, AHEAD_RISE_WEIGHT_SCALE, rise_lead)
		ahead_weight = maxf(ahead_weight, rise_lead)
	var velocity_weight := smoothstep(0.8, 2.8, tangent_speed)

	var weighted_sum := Vector3.ZERO
	var weight_total := 0.0
	for sample in _predictive_surface.samples:
		if not sample.valid:
			continue
		var weight := 0.0
		if TerrainProbesScript.is_board_tag(sample.tag):
			weight = 1.0
		elif TerrainProbesScript.is_ahead_tag(sample.tag):
			weight = ahead_weight
		elif sample.tag == "velocity":
			weight = velocity_weight
		if weight <= 0.0001:
			continue
		var aligned := sample.normal
		if weighted_sum.length_squared() > 0.0001 and weighted_sum.dot(aligned) < 0.0:
			aligned = -aligned
		weighted_sum += aligned * weight
		weight_total += weight

	if weight_total <= 0.0001:
		return _predictive_surface.avg_normal
	return (weighted_sum / weight_total).normalized()


func _update_smoothed_pitch_normal(delta: float) -> void:
	if _predictive_surface == null:
		return
	var target := _predictive_surface.board_plane_normal
	if target.length_squared() < 0.0001:
		target = _ground_normal
	if target.dot(_ground_normal) < 0.0:
		target = -target
	var rise_lead := _ahead_rise_lead()
	var pitch_rate := lerpf(PITCH_NORMAL_RATE, AHEAD_RISE_PITCH_RATE, rise_lead)
	var max_step_deg := lerpf(PITCH_NORMAL_MAX_STEP_DEG, AHEAD_RISE_PITCH_MAX_STEP_DEG, rise_lead)
	var step := clampf(pitch_rate * delta, 0.0, 1.0)
	var turn := _smoothed_pitch_normal.angle_to(target)
	if turn > 0.0001:
		step = minf(step, deg_to_rad(max_step_deg) / turn)
	_smoothed_pitch_normal = _slerp_normal(_smoothed_pitch_normal, target, step)
	_predictive_pitch_normal = _smoothed_pitch_normal


func _deck_plane_blend() -> float:
	if _predictive_pitch_normal.length_squared() < 0.0001:
		return HOVER_DECK_PLANE_BLEND_MIN
	var disagree_deg := rad_to_deg(_ground_normal.angle_to(_predictive_pitch_normal))
	var sharpness := clampf(disagree_deg / DECK_PLANE_DISAGREE_REF_DEG, 0.0, 1.0)
	return lerpf(HOVER_DECK_PLANE_BLEND, HOVER_DECK_PLANE_BLEND_MIN, sharpness)


func _slerp_normal(from: Vector3, to: Vector3, t: float) -> Vector3:
	var target := to
	if from.dot(target) < 0.0:
		target = -target
	# A nearly flat deck can give slerp an unstable, near-zero rotation axis.
	if from.cross(target).length_squared() < 0.00001:
		return from.lerp(target, clampf(t, 0.0, 1.0)).normalized()
	return from.slerp(target, clampf(t, 0.0, 1.0)).normalized()


func _slerp_basis_capped(from: Basis, to: Basis, t: float, max_rad: float) -> Basis:
	var q_from := from.get_rotation_quaternion()
	var q_to := to.get_rotation_quaternion()
	if q_from.dot(q_to) < 0.0:
		q_to = Quaternion(-q_to.x, -q_to.y, -q_to.z, -q_to.w)
	var angle := q_from.angle_to(q_to)
	var blend := clampf(t, 0.0, 1.0)
	if angle > 0.0001 and angle * blend > max_rad:
		blend = max_rad / angle
	return Basis(q_from.slerp(q_to, blend))


func _probe_bottom_y_offset() -> float:
	return COLLISION_SHAPE_OFFSET.y - BOARD_HALF_EXTENTS.y


func _sample_height_at(world_x: float, world_z: float) -> float:
	return _get_ground_y(world_x, world_z)


func _sample_normal_at(world_x: float, world_z: float) -> Vector3:
	return _sample_terrain_normal(world_x, world_z)


func _clamp_contact_height(raw_y: float) -> float:
	var center_y := _get_ground_y(global_position.x, global_position.z)
	if is_nan(center_y):
		return raw_y
	return maxf(raw_y, center_y - CONTACT_MAX_DROP)


func _live_min_board_probe_clearance_at(origin: Vector3) -> float:
	## Live underside clearance at a physics-state origin (not stale probe cache).
	var center_ground := _get_ground_y(origin.x, origin.z)
	var min_clearance := origin.y - BOARD_BOTTOM_OFFSET - center_ground
	if is_nan(center_ground):
		return min_clearance
	if _predictive_surface == null:
		return min_clearance
	var probe_bottom_y := _probe_bottom_y_offset()
	var yaw_basis := Basis.from_euler(Vector3(0.0, _yaw, 0.0))
	return TerrainProbesScript.min_tagged_clearance(
		_predictive_surface.samples,
		min_clearance,
		Callable(TerrainProbesScript, "is_board_tag"),
		func(sample) -> float:
			var world_offset: Vector3 = yaw_basis * sample.local_offset
			var probe_y := origin.y + probe_bottom_y
			var ground_y := _get_ground_y(
				origin.x + world_offset.x,
				origin.z + world_offset.z
			)
			if is_nan(ground_y):
				return min_clearance
			return probe_y - ground_y
	)


func _live_min_board_probe_clearance() -> float:
	return _live_min_board_probe_clearance_at(global_position)


func _live_min_deck_probe_clearance() -> float:
	## Underside clearance with deck tilt (body upright, visual pitched to terrain).
	var min_clearance := _get_raw_clearance()
	if _predictive_surface == null:
		return min_clearance
	return TerrainProbesScript.min_tagged_clearance(
		_predictive_surface.samples,
		min_clearance,
		Callable(TerrainProbesScript, "is_board_tag"),
		func(sample) -> float:
			return _deck_probe_clearance_at(sample.local_offset)
	)


func _deck_probe_clearance_at(local_offset: Vector3) -> float:
	return _deck_probe_clearance_at_origin(global_position, local_offset)


func _deck_probe_clearance_at_origin(origin: Vector3, local_offset: Vector3) -> float:
	var deck := _build_deck_world_basis(_ground_normal, 0.0)
	var local := Vector3(local_offset.x, _probe_bottom_y_offset(), local_offset.z)
	var world: Vector3 = origin + deck * local
	var ground_y := _get_ground_y(world.x, world.z)
	if is_nan(ground_y):
		return _raw_clearance_at(origin)
	return world.y - ground_y


func _raw_clearance_at(origin: Vector3) -> float:
	var ground_y := _get_ground_y(origin.x, origin.z)
	if is_nan(ground_y):
		return 0.0
	return origin.y - BOARD_BOTTOM_OFFSET - ground_y


func _board_floor_probe_locals() -> Array[Vector3]:
	var hx := BOARD_HALF_EXTENTS.x
	var hz := BOARD_HALF_EXTENTS.z
	var nose_z := BOARD_HALF_LENGTH
	return [
		Vector3.ZERO,
		Vector3(-hx, 0.0, -hz),
		Vector3(hx, 0.0, -hz),
		Vector3(-hx, 0.0, hz),
		Vector3(hx, 0.0, hz),
		Vector3(0.0, 0.0, nose_z),
		Vector3(0.0, 0.0, -BOARD_HALF_LENGTH),
		Vector3(-hx, 0.0, nose_z),
		Vector3(hx, 0.0, nose_z),
	]


func _live_board_min_clearance_at(origin: Vector3, use_deck_tilt: bool) -> float:
	var min_clearance := _raw_clearance_at(origin)
	var yaw_basis := Basis.from_euler(Vector3(0.0, _yaw, 0.0))
	var probe_bottom_y := _probe_bottom_y_offset()
	for local in _board_floor_probe_locals():
		var clearance: float
		if use_deck_tilt:
			clearance = _deck_probe_clearance_at_origin(origin, local)
		else:
			var world_offset: Vector3 = yaw_basis * local
			var ground_y := _get_ground_y(origin.x + world_offset.x, origin.z + world_offset.z)
			if is_nan(ground_y):
				continue
			clearance = origin.y + probe_bottom_y - ground_y
		min_clearance = minf(min_clearance, clearance)
	return min_clearance


func _enforce_floor_contact(state: PhysicsDirectBodyState3D) -> void:
	var origin := state.transform.origin
	var min_clearance := _live_board_min_clearance_at(origin, false)
	if _state != State.GROUNDED:
		if not is_nan(min_clearance) and min_clearance < 0.0:
			var xf_air := state.transform
			xf_air.origin.y += minf(-min_clearance, 0.5)
			state.transform = xf_air
			var vel_air := state.linear_velocity
			if vel_air.y < 0.0:
				vel_air.y = 0.0
				state.linear_velocity = vel_air
		return
	var boost_climb := _is_boost_climb_active()
	var climbing := _is_climbing(_downhill_dir(), _board_forward_on_ground())
	origin = state.transform.origin
	min_clearance = _live_board_min_clearance_at(origin, false)
	if climbing:
		min_clearance = minf(min_clearance, _live_board_min_clearance_at(origin, true))
	# Sample the actual deck before the floor correction removes inward velocity.
	if min_clearance < GliderPhysicsScript.TOUCH_CLEARANCE:
		var velocity_at_contact := state.linear_velocity
		ground_contact.emit(
			maxf(0.0, -velocity_at_contact.dot(_ground_normal)),
			velocity_at_contact.slide(_ground_normal).length()
		)
	var clip_max := (
		BOOST_CLIMB_CLIP_MAX
		if boost_climb or climbing
		else GROUND_CLIP_MAX
	)
	var ny := maxf(_ground_normal.y, 0.2)
	var max_step := (
		BOOST_CLIMB_FLOOR_CORRECT_MAX_STEP if boost_climb or climbing else FLOOR_CORRECT_MAX_STEP
	)
	if min_clearance < clip_max:
		var needed := (clip_max - min_clearance) / ny
		var correction := needed
		if min_clearance >= 0.0:
			correction = minf(needed, max_step)
		else:
			## Sudden faces rise faster than 6 cm/frame; unbury the real penetration.
			correction = minf(needed, 0.5)
		var xf := state.transform
		xf.origin += _ground_normal * correction
		state.transform = xf
		# Always kill inward speed when buried so the next step does not re-enter the sand.
		if min_clearance < 0.0 or not climbing:
			var vel := state.linear_velocity
			var inward := vel.dot(_ground_normal)
			if inward < 0.0:
				state.linear_velocity = vel - _ground_normal * inward
		return
	var min_allowed := GliderPhysicsScript.TOUCH_CLEARANCE
	if min_clearance >= min_allowed:
		return
	var correction := minf((min_allowed - min_clearance) / ny, max_step)
	var xf := state.transform
	xf.origin += _ground_normal * correction
	state.transform = xf
	# Soft settle: nudge origin only — killing normal speed here tugs crest momentum.

func _sync_sand_emitter_materials() -> void:
	if _impact_dust != null:
		SandParticleVfxScript.configure_gpu_emitter(_impact_dust)
	var hover_dust := get_node_or_null("HoverDust/Stream") as GPUParticles3D
	if hover_dust != null:
		SandParticleVfxScript.configure_gpu_emitter(hover_dust)


func _setup_contact_sparks() -> void:
	_contact_sparks = CPUParticles3D.new()
	_contact_sparks.name = "ContactSparks"
	_contact_sparks.emitting = false
	_contact_sparks.amount = 18
	_contact_sparks.lifetime = 0.28
	_contact_sparks.one_shot = true
	_contact_sparks.explosiveness = 0.95
	_contact_sparks.randomness = 0.65
	_contact_sparks.direction = Vector3(0.0, 0.35, 0.2)
	_contact_sparks.spread = 48.0
	_contact_sparks.gravity = Vector3(0.0, -8.0, 0.0)
	_contact_sparks.initial_velocity_min = 3.0
	_contact_sparks.initial_velocity_max = 7.5
	_contact_sparks.scale_amount_min = 0.04
	_contact_sparks.scale_amount_max = 0.09
	_contact_sparks.color = Color(1.0, 0.72, 0.22, 0.9)
	_contact_sparks.transform = Transform3D.IDENTITY.translated(Vector3(0.0, 0.03, 0.0))
	add_child(_contact_sparks)


func _has_predictive_surface() -> bool:
	return _predictive_surface != null and not _predictive_surface.samples.is_empty()


func _predictive_align_blend() -> float:
	if _state == State.GROUNDED:
		return 1.0 if _has_predictive_surface() else 0.0

	var forward_speed := _horizontal_velocity().length()
	var descent_speed := maxf(0.0, -velocity.dot(_ground_normal))
	descent_speed = maxf(descent_speed, maxf(0.0, -velocity.y))

	var momentum_blend := 0.0
	if forward_speed > 0.15 or descent_speed > 0.15:
		var ratio := descent_speed / maxf(forward_speed, 0.25)
		momentum_blend = smoothstep(DESCENT_MOMENTUM_START, DESCENT_MOMENTUM_FULL, ratio)

	var clearance := _get_clearance()
	var height_blend := 0.0
	if clearance > GliderPhysicsScript.HOVER_ZONE and clearance <= LAND_ALIGN_START_HEIGHT:
		var span := maxf(LAND_ALIGN_START_HEIGHT - LAND_ALIGN_DONE_HEIGHT, 0.01)
		height_blend = smoothstep(
			0.0, 1.0, 1.0 - (clearance - LAND_ALIGN_DONE_HEIGHT) / span
		)

	return clampf(maxf(momentum_blend, height_blend), 0.0, 1.0)


func _target_terrain_normal(predict_blend: float) -> Vector3:
	if _state == State.GLIDING and predict_blend <= 0.001:
		return Vector3.UP
	if predict_blend <= 0.001:
		return _smoothed_center_normal
	return _slerp_normal(_smoothed_center_normal, _smoothed_predictive_normal, predict_blend)


func _sample_terrain_normal(world_x: float, world_z: float) -> Vector3:
	if _terrain_manager and _terrain_manager.causeway:
		var normal: Vector3 = _terrain_manager.causeway.deck_normal(world_x, world_z)
		if normal != Vector3.ZERO:
			return normal
	return TerrainQuery.sample_normal(
		_terrain_manager,
		get_world_3d().direct_space_state if get_world_3d() != null else null,
		world_x,
		world_z,
		global_position.y,
		TERRAIN_NORMAL_EPSILON,
		[get_rid()],
		GROUND_RAY_UP,
		GROUND_RAY_DOWN
	)


func _get_ground_y(world_x: float, world_z: float) -> float:
	if _terrain_manager and _terrain_manager.causeway:
		var deck: float = _terrain_manager.causeway.height_at(world_x, world_z, global_position.y)
		if deck > -INF and deck <= global_position.y + 2.0:
			return maxf(deck, _terrain_manager.sample_height(world_x, world_z))
	return TerrainQuery.sample_height(
		_terrain_manager,
		get_world_3d().direct_space_state if get_world_3d() != null else null,
		world_x,
		world_z,
		global_position.y,
		[get_rid()],
		GROUND_RAY_UP,
		GROUND_RAY_DOWN
	)


func _raycast_ground(world_x: float, world_z: float) -> Dictionary:
	var space := get_world_3d().direct_space_state if get_world_3d() != null else null
	return TerrainQuery.raycast_ground(
		space,
		world_x,
		world_z,
		global_position.y,
		GROUND_RAY_UP,
		GROUND_RAY_DOWN,
		[get_rid()]
	)


func _get_raw_clearance() -> float:
	var ground_y := _get_ground_y(global_position.x, global_position.z)
	if is_nan(ground_y):
		return 0.0
	return global_position.y - BOARD_BOTTOM_OFFSET - ground_y


func _sample_hover_clearance_target() -> float:
	var center := _get_raw_clearance()
	if _state != State.GROUNDED or _predictive_surface == null:
		return center

	var min_clearance := _predictive_surface.board_min_clearance
	var avg_clearance := _predictive_surface.board_avg_clearance
	if min_clearance == INF or is_nan(min_clearance):
		return center
	if _is_boost_climb_active():
		return minf(center, min_clearance)
	if center - min_clearance >= CLEARANCE_PROBE_TRIGGER:
		return lerpf(center, avg_clearance, CLEARANCE_PROBE_BLEND)
	return center


func _update_clearance_smooth(delta: float) -> void:
	var target := _sample_hover_clearance_target()
	var smooth_rate := (
		CLEARANCE_SMOOTH_RATE_DOWN
		if target < _smoothed_clearance
		else CLEARANCE_SMOOTH_RATE_UP
	)
	var max_step := (
		CLEARANCE_MAX_DROP_RATE * delta
		if target < _smoothed_clearance
		else CLEARANCE_MAX_RISE_RATE * delta
	)
	var step_target := _smoothed_clearance + clampf(target - _smoothed_clearance, -max_step, max_step)
	var blend_rate := smooth_rate
	if absf(target - _smoothed_clearance) <= CLEARANCE_SETTLE_BAND:
		blend_rate = CLEARANCE_SETTLE_RATE
	_smoothed_clearance = lerpf(
		_smoothed_clearance,
		step_target,
		clampf(blend_rate * delta, 0.0, 1.0)
	)


func _get_clearance() -> float:
	return _get_raw_clearance()


func _try_touchdown() -> void:
	if _state != State.GLIDING or _get_clearance() > GliderPhysicsScript.GLIDE_EXIT_HEIGHT:
		return

	if _jump_landing_grace_timer > 0.0:
		return

	# Rising out of a hop — stay ballistic until apex passes.
	if velocity.y > 0.2:
		return

	var world_fall := -velocity.y
	var into_ground := -velocity.dot(_ground_normal)
	if world_fall < 0.2 and into_ground < 0.2:
		return

	if not _check_rift():
		_land()


func _clear_jump_input() -> void:
	_jump_buffer_timer = 0.0
	_jump_charging = false


func _try_jump(delta: float) -> void:
	_crest_jump_timer = maxf(0.0, _crest_jump_timer - delta)
	if not _input.is_locomotion_enabled() or is_braking():
		_clear_jump_input()
		return

	_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)
	if _input.is_jump_just_pressed():
		_jump_buffer_timer = JUMP_INPUT_BUFFER
	if _jump_buffer_timer <= 0.0 and not _jump_charging:
		return

	# The landing lock only suppresses automatic crest detachment. Manual
	# takeoff is governed by physics, even during a landing or boost animation.
	if _jump_cooldown > 0.0 or (_state != State.GROUNDED and _crest_jump_timer <= 0.0):
		_jump_charging = false
		return
	if use_jump_hold_release and _input.is_jump_held():
		_jump_charging = true
		_jump_buffer_timer = 0.0
		return
	_execute_jump()


func _execute_jump() -> void:
	_track_pipe_takeoff()
	_jumped_into_air = true
	_clear_jump_input()
	_crest_jump_timer = 0.0
	var tangent_speed := velocity.slide(_ground_normal).length()
	velocity = GliderPhysicsScript.apply_inertia_jump(
		velocity, _ground_normal, tangent_speed, _get_clearance()
	)
	for maze in get_tree().get_nodes_in_group("labyrinth_jumps"):
		velocity.y = maxf(velocity.y, maze.hurdle_jump_speed(global_position, velocity))
	_airborne_time = 0.0
	_state = State.GLIDING
	_landing_stabilize_timer = 0.0
	_jump_cooldown = GliderPhysicsScript.JUMP_COOLDOWN
	_jump_landing_grace_timer = GliderPhysicsScript.JUMP_LANDING_GRACE
	_jump_anim_pending = true
	var anim := _get_anim_controller()
	if anim != null:
		anim.apply_jump_trigger_immediate()
	if not _should_preserve_yaw_on_jump():
		_align_yaw_to_travel_direction(1.0)
	jumped.emit()


func is_jump_charging() -> bool:
	return _jump_charging


func is_jump_anim_pending() -> bool:
	return _jump_anim_pending


func _should_preserve_yaw_on_jump() -> bool:
	if absf(get_steer_axis()) > 0.01:
		return true
	if is_forward_held() or _is_boost_active():
		return true
	return false


func _crest_board_clearances() -> Vector3:
	if _predictive_surface == null:
		return Vector3(NAN, NAN, NAN)
	var center_clearance := NAN
	var nose_clearance := NAN
	var tail_clearance := NAN
	for sample in _predictive_surface.samples:
		if not sample.valid:
			continue
		match sample.tag:
			"center":
				center_clearance = sample.clearance
			"nose":
				nose_clearance = sample.clearance
			"tail":
				tail_clearance = sample.clearance
	return Vector3(center_clearance, nose_clearance, tail_clearance)


## Compare the upcoming dune against the tangent at the tail. A straight
## descent has no curvature, regardless of its steepness.
static func crest_releases(speed: float, fall_away: float) -> bool:
	var fast := smoothstep(CREST_LIP_MIN_SPEED, 45.0, speed)
	return speed >= CREST_LIP_MIN_SPEED and fall_away > lerpf(0.85, 0.22, fast)



func _leaving_stone_edge(delta: float) -> bool:
	if not _terrain_manager or not _terrain_manager.causeway:
		return false
	var travel := _horizontal_velocity()
	var speed := travel.length()
	if speed<0.1:
		return false
	var course = _terrain_manager.causeway
	var p := global_position
	var deck: float = course.height_at(p.x,p.z,p.y)
	if not is_finite(deck) or p.y<deck-1 or p.y-deck>4.0:
		return false
	# Release before the nose probes pull towards the sand. At low speed
	# keep the lookahead short enough to clear the lip during landing grace.
	var dt := minf(0.12,delta+1.35/speed)
	var next := p+travel*dt
	var expected := deck+minf(velocity.y,0.0)*dt
	var support: float = course.height_at(next.x,next.z,p.y+maxf(velocity.y,0.0)*dt)
	if support>=expected-1.5 or course.meets_raised_face(next):
		return false
	return _terrain_manager.sample_height(next.x,next.z)<expected-1.5


func _forward_support_lost() -> bool:
	if _grounded_lock_timer > 0.0:
		return false
	if _predictive_surface == null:
		return false
	var travel := _horizontal_velocity()
	var speed := travel.length()
	if speed < CREST_LIP_MIN_SPEED:
		return false
	var probes := _crest_board_clearances()
	if is_nan(probes.x) or is_nan(probes.y) or is_nan(probes.z):
		return false
	if _terrain_manager != null:
		if probes.x > GliderPhysicsScript.HOVER_ZONE:
			return false
		var span := travel.normalized() * 3.0
		var p := global_position
		var course = _terrain_manager.causeway
		if course and is_finite(course.bridge_height(p)) and is_finite(course.bridge_height(p+span)):
			return false
		var behind := _sample_height_at(p.x - span.x, p.z - span.z)
		var here := _sample_height_at(p.x, p.z)
		var ahead := _sample_height_at(p.x + span.x, p.z + span.z)
		return ahead < here and crest_releases(speed, 2.0 * here - behind - ahead)
	# Raycast-only scenes use the existing board support probes.
	if _is_climbing(_downhill_dir(), _board_forward_on_ground()) or _slope_grade() < CREST_LIP_MIN_GRADE:
		return false
	# Nose/ahead see a void (higher clearance) while the board still has support under center/tail.
	var nose_air := probes.y - probes.x
	if nose_air < CREST_LIP_AHEAD_DROP:
		return false
	if probes.x > GliderPhysicsScript.HOVER_ZONE:
		return false
	# Tail still on the hill while the nose hangs over the lip.
	return probes.y - probes.z >= CREST_LIP_NOSE_DROP


func _track_pipe_takeoff() -> void:
	if _terrain_manager and _terrain_manager.causeway and _state==State.GROUNDED:
		_pipe_takeoff = _terrain_manager.causeway.channel_at(global_position)

func _detach_from_crest_lip() -> void:
	_track_pipe_takeoff()
	_crest_jump_timer = CREST_JUMP_GRACE
	_airborne_time = 0.0
	_state = State.GLIDING
	if not _should_preserve_yaw_on_jump():
		_align_yaw_to_travel_direction(1.0)


func _land() -> void:
	_jumped_into_air = false
	_crest_jump_timer = 0.0
	var ctx := _build_touchdown_context()
	ctx.diving = ctx.diving or _dive_recovery > 0.0
	_dive_recovery = 0.0
	var result := GliderPhysicsScript.apply_touchdown(ctx, _airborne_time)
	velocity = result.velocity
	_manual_tilt = false
	_tilt_returning = false
	_state = State.GROUNDED
	var raw := _get_raw_clearance()
	_smoothed_clearance = raw
	_landing_stabilize_timer = LANDING_STABILIZE_DURATION
	_grounded_lock_timer = GROUNDED_LOCK_DURATION
	var keep: float = result.get("keep", 1.0)
	_downhill_bonus *= keep
	var perfect: bool = result.perfect
	if _great_jump:
		_great_jump = false
		_launch_hold = LAUNCH_HOLD if perfect and _launch_hold > 0.0 else 0.0
	elif _launch_arc:
		_launch_arc = false
		if perfect and _launch_hold > 0.0:
			_launch_hold = LAUNCH_HOLD
	_launch_speed *= keep
	if keep < 0.995:
		_launch_hold = 0.0
	_landing_gain = 0.0
	if perfect:
		var gain := minf(GliderPhysicsScript.PERFECT_GAIN, GliderPhysicsScript.DOWNHILL_MAX - _downhill_bonus)
		_downhill_bonus += gain
		var cap := GliderPhysicsScript.hard_speed_cap(ctx.speed_bonus, _downhill_bonus, _wind.bonus, _launch_speed)
		var speed_before := velocity.length()
		velocity = velocity.normalized() * minf(speed_before + gain, cap)
		_landing_gain = maxf(0.0, velocity.length() - speed_before)
		_chain_grace = GliderPhysicsScript.CHAIN_GRACE
		_landing_feedback_timer = PERFECT_FEEDBACK_DURATION
		_landing_feedback_label = "PERFECT"
	elif keep < 0.995:
		_chain_grace = 0.0
		_landing_feedback_timer = LANDING_FEEDBACK_DURATION
		_landing_feedback_label = "HEAVY" if keep <= 0.8 else "ROUGH"
	else:
		_clear_landing_feedback()
	_play_touchdown_juice(result.approach, keep < 0.995)
	landed.emit(result.approach)


func _play_touchdown_juice(approach: float, heavy: bool) -> void:
	if approach < 3.0 and not heavy:
		return
	if _impact_dust != null:
		_impact_dust.visible = true
		_impact_dust.restart()
		_impact_dust.emitting = true
	if not heavy:
		return
	if _landing_wave and _terrain_manager:
		_landing_wave.play_landing(global_position, _terrain_manager, approach, _yaw)
	if _contact_sparks != null:
		_contact_sparks.restart()
		_contact_sparks.emitting = true


func _on_impact_dust_finished() -> void:
	if _impact_dust != null:
		_impact_dust.emitting = false
		_impact_dust.visible = false


func _apply_steering(delta: float) -> void:
	var air := _state == State.GLIDING
	var carving := not air and _channel_normal!=Vector3.ZERO
	var axis := Vector3.UP if air or (_physics_ctx != null and _physics_ctx.on_bridge) else _ground_normal
	if carving:
		axis = _channel_normal
	var steer := _input.get_steer()
	var boost := _is_boost_active()
	var air_scale := AIR_STEER_SCALE if air else 1.0
	var mul := steering_mul(_steering_bonus())
	var turn_rate_max := (BOOST_TURN_RATE if boost else SAIL_TURN_RATE) * mul * air_scale
	var grip_rate := (BOOST_STEER_GRIP_RATE if boost else SAIL_STEER_GRIP_RATE) * mul * air_scale

	if not air:
		var fast := smoothstep(12.0, 46.0, _horizontal_velocity().length())
		turn_rate_max *= lerpf(1.12, 0.87, fast)
		grip_rate *= lerpf(1.65, 1.05, fast)
		if is_braking():
			# A tap pivots the nose first. Holding the brake brings the tail around.
			var bite := smoothstep(0.0, 0.20, _brake_hold_time)
			turn_rate_max *= 1.0 + 0.65 * bite
			grip_rate *= lerpf(0.78, 1.45, _brake_strength())
			_chain_grace = 0.0

	var steering := absf(steer) > 0.01
	var target_turn_rate := -steer * turn_rate_max if steering else 0.0
	var storm = Sandstorm.at(self)
	if storm != null:
		var drift: float = storm.crosswind(global_position, _flat_yaw_forward())
		# Keep enough steering authority to counter a gust even in midair.
		var limit := turn_rate_max * 0.65
		target_turn_rate += clampf(drift, -limit, limit) * smoothstep(2.0, 12.0, _horizontal_velocity().length())
	var turn_response := TURN_RESPONSE if steering else TURN_RELEASE_RESPONSE
	_turn_rate = lerpf(_turn_rate, target_turn_rate, 1.0 - exp(-turn_response * delta))
	var turn := _turn_rate * delta

	if absf(turn) > 0.0001:
		_yaw += turn
		_yaw_velocity = lerpf(_yaw_velocity, _turn_rate, 4.5 * delta)
	else:
		var yaw_damp := YAW_DAMPING if steering else YAW_RELEASE_DAMPING
		_yaw_velocity = lerpf(_yaw_velocity, 0.0, yaw_damp * delta)
	_yaw_velocity = clampf(_yaw_velocity, -MAX_YAW_VELOCITY, MAX_YAW_VELOCITY)

	var planar_vel := _horizontal_velocity() if air else velocity.slide(axis)
	var nose := _flat_yaw_forward()
	if carving:
		nose = Quaternion(Vector3.UP,axis)*nose
	elif not air:
		var slid := nose.slide(_ground_normal)
		if slid.length_squared() > 0.0001:
			nose = slid.normalized()

	var speed := planar_vel.length()
	var planar_changed := false
	if absf(turn) > 0.0001 and speed > MIN_STEER_SPEED:
		if air:
			planar_vel = planar_vel.lerp(nose * speed, 1.0 - exp(-grip_rate * delta))
		else:
			planar_vel = GliderPhysicsScript.carve_velocity(
				planar_vel, nose, axis, _turn_rate, grip_rate, delta
			)
			_downhill_bonus = maxf(0.0, _downhill_bonus - maxf(0.0, speed - planar_vel.length()))
		planar_changed = true

	if planar_changed:
		if air:
			velocity.x = planar_vel.x
			velocity.z = planar_vel.z
		else:
			velocity = planar_vel + axis * velocity.dot(axis)


func _travel_direction() -> Vector3:
	if _state == State.GLIDING:
		return _horizontal_velocity()
	return velocity.slide(_ground_normal)


func _align_yaw_to_travel_direction(blend: float) -> void:
	var travel := _travel_direction()
	if travel.length_squared() < 0.01:
		return
	var flat := Vector3(travel.x, 0.0, travel.z)
	if flat.length_squared() < 0.01:
		return
	_yaw = lerp_angle(_yaw, _yaw_from_horizontal(flat), blend)


func _update_orientation(delta: float) -> void:
	rotation = Vector3(0.0, _yaw, 0.0)
	_update_visual_tilt(delta)


func _align_air_attitude() -> Vector3:
	var up := Vector3.UP
	if velocity.length_squared() > 4.0:
		var vel_dir := velocity.normalized()
		var pitch_amount := clampf(-vel_dir.y, -0.2, 0.85) * AIR_VELOCITY_PITCH_BLEND
		up = _slerp_normal(Vector3.UP, vel_dir, pitch_amount)
	return up


func get_unbanked_deck_up() -> Vector3:
	if _state == State.GROUNDED:
		if _channel_normal!=Vector3.ZERO:
			return _channel_normal
		if _predictive_pitch_normal.length_squared() > 0.0001:
			return _slerp_normal(
				_ground_normal,
				_predictive_pitch_normal,
				_deck_plane_blend()
			)
		return _ground_normal
	return _slerp_normal(_align_air_attitude(), _ground_normal, _smoothed_predict_blend)


func _build_deck_world_basis(world_up: Vector3, bank: float) -> Basis:
	var up := world_up
	if up.dot(Vector3.UP) < 0.0:
		up = -up

	var forward := _flat_yaw_forward().slide(up)
	if _state==State.GROUNDED and _channel_normal!=Vector3.ZERO:
		forward = Quaternion(Vector3.UP,up)*_flat_yaw_forward()
	if forward.length_squared() < 0.0001:
		forward = MathUtil.yaw_forward(_yaw).slide(up)
	forward = forward.normalized()
	var right := up.cross(forward).normalized()
	forward = right.cross(up).normalized()

	var basis := Basis(right, up, forward).orthonormalized()
	if absf(bank) > 0.0001:
		basis = Basis(Quaternion(forward, bank)) * basis
	return basis


func _sync_visual_basis_from_ground() -> void:
	if _visual == null:
		_smoothed_visual_basis = Basis.IDENTITY
		return
	var target_world := _build_deck_world_basis(_ground_normal, 0.0)
	_smoothed_visual_basis = Basis.from_euler(Vector3(0.0, -_yaw, 0.0)) * target_world
	_visual.basis = _smoothed_visual_basis


func _deck_forward_from_basis(deck_world: Basis) -> Vector3:
	return deck_world.z.normalized()


func is_manually_tilting() -> bool:
	return _manual_tilt and not is_diving()


func set_manual_tilt(active: bool) -> void:
	if is_diving():
		_manual_tilt = false
		_tilt_returning = false
		return
	active = active and is_gliding()
	if active == _manual_tilt:
		return
	_manual_tilt = active
	_tilt_returning = not active
	if active:
		# Start at the displayed angle so grabbing the board never snaps it level.
		_tilt_pitch = asin(clampf(-_smoothed_visual_basis.z.y, -1.0, 1.0))
		_tilt_roll = atan2(-_smoothed_visual_basis.y.x, _smoothed_visual_basis.x.x)


func adjust_air_board(motion: Vector2) -> void:
	set_manual_tilt(true)
	if not _manual_tilt:
		return
	_tilt_pitch = clampf(_tilt_pitch - motion.y * 0.0019, -PI / 4, PI / 4)
	_tilt_roll = clampf(_tilt_roll + motion.x * 0.0019, -deg_to_rad(40), deg_to_rad(40))


func _update_visual_tilt(delta: float) -> void:
	if _visual == null:
		return

	var steer_axis := get_steer_axis()
	var strafe_axis := get_strafe_axis()
	var steering := absf(steer_axis) > 0.01
	var strafing := absf(strafe_axis) > 0.01
	var bank_angle := BANK_ANGLE
	var raw_bank := 0.0
	if steering:
		raw_bank = get_anim_steer()
	elif strafing:
		raw_bank = -clampf(strafe_axis, -1.0, 1.0)
		bank_angle = STRAFE_BANK_ANGLE
	else:
		raw_bank = (
			clampf(-_yaw_velocity / MAX_YAW_VELOCITY, -1.0, 1.0) * BANK_RELEASE_BLEND
		)
	var bank_xfade := BANK_XFADE_IN_DURATION if (steering or strafing) else BANK_XFADE_OUT_DURATION
	var command_rate := 2.0 / maxf(bank_xfade, 0.0001)
	_bank_command = move_toward(_bank_command, raw_bank, command_rate * delta)
	var follow_rate := command_rate * (1.15 if (steering or strafing) else 0.85)
	_smoothed_bank = move_toward(_smoothed_bank, _bank_command, follow_rate * delta)
	var bank := _smoothed_bank * deg_to_rad(bank_angle)
	if _state == State.GROUNDED and (_input == null or not _input.is_steering()):
		var travel := _travel_direction()
		var travel_flat := Vector3(travel.x, 0.0, travel.z)
		var forward_flat := Vector3(_flat_yaw_forward().x, 0.0, _flat_yaw_forward().z)
		if travel_flat.length_squared() > 1.0 and forward_flat.length_squared() > 0.01:
			forward_flat = forward_flat.normalized()
			travel_flat = travel_flat.normalized()
			var signed_misalign := forward_flat.cross(travel_flat).y
			var misalign_angle := atan2(signed_misalign, forward_flat.dot(travel_flat))
			if absf(misalign_angle) >= deg_to_rad(SLIDE_BANK_MIN_MISALIGN_DEG):
				bank += clampf(misalign_angle / PI, -1.0, 1.0) * deg_to_rad(SLIDE_BANK_ANGLE)

	var target_world := _build_deck_world_basis(get_unbanked_deck_up(), bank)
	var target_basis := Basis.from_euler(Vector3(0.0, -_yaw, 0.0)) * target_world
	var rise_lead := _ahead_rise_lead() if _state == State.GROUNDED else 0.0
	var tilt_rate := lerpf(VISUAL_TILT_RATE, VISUAL_TILT_RATE * 1.75, rise_lead)
	var visual_step_deg := lerpf(
		VISUAL_ALIGN_MAX_STEP_DEG,
		AHEAD_RISE_VISUAL_ALIGN_MAX_STEP_DEG,
		rise_lead
	)

	if is_diving():
		set_manual_tilt(false)
		# Start pitching immediately, then follow steeper descents without changing flight.
		var descent := atan2(-velocity.y, get_horizontal_speed())
		var pitch := clampf(descent, deg_to_rad(DIVE_MIN_PITCH_DEG), deg_to_rad(DIVE_MAX_PITCH_DEG))
		target_basis = Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, bank)
		visual_step_deg = 150.0 * delta
	elif _manual_tilt:
		target_basis = Basis(Vector3.RIGHT, _tilt_pitch) * Basis(Vector3.BACK, _tilt_roll)
	if _manual_tilt or _tilt_returning:
		tilt_rate = 9.0 if _manual_tilt else 18.0
		visual_step_deg = (150.0 if _manual_tilt else 360.0) * delta
		if _tilt_returning and _smoothed_visual_basis.y.angle_to(target_basis.y) < deg_to_rad(1):
			_tilt_returning = false

	_smoothed_visual_basis = _slerp_basis_capped(
		_smoothed_visual_basis,
		target_basis,
		clampf(tilt_rate * delta, 0.0, 1.0),
		deg_to_rad(visual_step_deg)
	)
	_visual.basis = _smoothed_visual_basis

	var deck_world := Basis.from_euler(Vector3(0.0, _yaw, 0.0)) * _smoothed_visual_basis
	var deck_forward := _deck_forward_from_basis(deck_world)
	var raw_pitch := asin(clampf(-deck_forward.y, -1.0, 1.0))
	var raw_roll := atan2(deck_forward.x, deck_forward.z)
	var pitch_step := clampf(BOARD_PITCH_RATE * delta, 0.0, 1.0)
	_board_pitch = lerpf(_board_pitch, raw_pitch, pitch_step)
	_board_roll = lerpf(_board_roll, raw_roll, pitch_step)


func _build_physics_context() -> GliderPhysicsScript.Context:
	var ctx := GliderPhysicsScript.Context.new()
	ctx.launch_speed = _launch_speed
	ctx.launch_arc = _launch_arc
	ctx.great_jump = _great_jump
	var raw_clearance := _get_raw_clearance()

	ctx.velocity = velocity
	ctx.ground_normal = _ground_normal
	ctx.board_forward = _board_forward_on_ground()
	var board_min := raw_clearance
	ctx.clearance = _smoothed_clearance
	if _state == State.GROUNDED and _predictive_surface != null:
		board_min = minf(raw_clearance, _predictive_surface.board_min_clearance)
		# A low sample from the climb can linger as the board clears the crest.
		ctx.clearance = maxf(ctx.clearance, board_min)
	## Trust raw when already above rest — lagged smoothed clearance invents
	## phantom compression after crests (ground drops, smoothed still low) and
	## pushes the board further up. Only blend smoothed in while compressed.
	if raw_clearance >= GliderPhysicsScript.BASE_HEIGHT:
		ctx.hover_clearance = raw_clearance
	else:
		ctx.hover_clearance = minf(ctx.clearance, raw_clearance)
	if _state == State.GROUNDED:
		var climbing := _is_climbing(_downhill_dir(), ctx.board_forward)
		if climbing:
			var deck_min := _live_min_deck_probe_clearance()
			var underside := minf(board_min, deck_min)
			ctx.hover_clearance = underside
			ctx.clearance = minf(ctx.clearance, underside)
		elif (
			_is_boost_climb_active()
			or raw_clearance - board_min <= CLEARANCE_PROBE_TRIGGER
		):
			ctx.hover_clearance = minf(ctx.hover_clearance, board_min)
	ctx.downhill = _downhill_dir()
	ctx.slope_grade = _slope_grade()
	ctx.climbing = _is_climbing(ctx.downhill, ctx.board_forward)
	ctx.forward_held = _input.is_forward_held()
	ctx.sail_deployed = is_sail_deployed()
	ctx.chain_grace = _chain_grace > 0.0
	ctx.diving = is_diving()
	ctx.boost_active = _is_boost_active()
	ctx.thrust_forward = ctx.board_forward
	ctx.braking = is_braking()
	ctx.brake_strength = _brake_strength()
	ctx.coast_blend = _coast_blend()
	ctx.hover_at_rest = _is_hover_at_rest()
	ctx.steering = _input != null and _input.is_steering()
	ctx.strafe = _input.get_strafe() if _input != null else 0.0
	if _state == State.GLIDING:
		ctx.air_gravity_scale = smoothstep(
			0.0,
			GliderPhysicsScript.AIR_GRAVITY_RAMP_DURATION,
			_airborne_time
		)
	else:
		ctx.air_gravity_scale = 1.0
	ctx.thruster_accel = _thruster_accel(ctx.forward_held)
	ctx.air_thruster_accel = ctx.thruster_accel * GliderPhysicsScript.AIR_BOOST_EXTRA_SCALE
	ctx.speed_bonus = _glider_speed_bonus()
	ctx.wind_bonus = _wind.bonus
	ctx.downhill_bonus = _downhill_bonus
	ctx.momentum_retention = _momentum_retention()
	ctx.glide_bonus = _glide_bonus()
	return ctx


func _glider_speed_bonus() -> float:
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state == null:
		return 0.0
	return state.glider_speed_bonus


func _momentum_retention() -> float:
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state == null:
		return 0.0
	return clampf(state.momentum_retention, 0.0, UpgradeCatalog.MOMENTUM_RETENTION_CAP)


func _glide_bonus() -> float:
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state == null:
		return 0.0
	return clampf(state.glide_bonus, 0.0, UpgradeCatalog.GLIDE_CAP)


func _steering_bonus() -> float:
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state == null:
		return 0.0
	return clampf(state.steering_bonus, 0.0, UpgradeCatalog.STEERING_CAP)


# Forecast with current inputs. Only the temporary context moves, never the body.
func get_landing_guide() -> Dictionary:
	var ctx := _build_physics_context()
	var pos := global_position
	var elapsed := 0.0
	var contact := false
	const STEP := 0.1
	for i in 21:
		ctx.hover_clearance = _raw_clearance_at(pos)
		if ctx.velocity.y <= 0.0 and elapsed >= _jump_landing_grace_timer and ctx.hover_clearance <= GliderPhysicsScript.GLIDE_EXIT_HEIGHT:
			contact = true
			break
		if i == 20:
			break
		ctx.air_gravity_scale = smoothstep(0.0, GliderPhysicsScript.AIR_GRAVITY_RAMP_DURATION, _airborne_time + elapsed)
		var accel := GliderPhysicsScript.compute_air_force(ctx, 1.0, STEP)
		pos += (ctx.velocity + accel * (STEP * 0.5)) * STEP
		ctx.velocity += accel * STEP
		elapsed += STEP
	var surface := _sample_normal_at(pos.x, pos.z).normalized()
	ctx.ground_normal = surface
	ctx.downhill = Vector3.DOWN.slide(surface)
	ctx.slope_grade = surface.angle_to(Vector3.UP)
	ctx.diving = ctx.diving or _dive_recovery > elapsed
	ctx.deck_error_deg = rad_to_deg(get_deck_world_basis().y.angle_to(surface))
	var local := Basis(Vector3.UP, -_yaw) * surface
	var target_pitch := atan2(local.z, local.y)
	var target_roll := asin(clampf(-local.x, -1.0, 1.0))
	var deck := _smoothed_visual_basis
	var offset := Vector2(atan2(-deck.y.x, deck.x.x) - target_roll,
		target_pitch - asin(clampf(-deck.z.y, -1.0, 1.0)))
	var reason := "IN AIR"
	if contact:
		reason = GliderPhysicsScript.landing_blocker(ctx, _airborne_time + elapsed, maxf(0.0, -ctx.velocity.dot(surface)))
	return {"offset": offset, "error": ctx.deck_error_deg, "reason": reason}


func _build_touchdown_context() -> GliderPhysicsScript.Context:
	var ctx := _build_physics_context()
	ctx.ground_normal = _smoothed_center_normal
	ctx.automatic_tilt = not (_manual_tilt or _tilt_returning)
	var surface := _sample_normal_at(global_position.x, global_position.z)
	ctx.deck_error_deg = rad_to_deg(get_deck_world_basis().y.angle_to(surface))
	return ctx


func _board_forward_on_ground() -> Vector3:
	var forward := _flat_yaw_forward().slide(_ground_normal)
	if forward.length_squared() < 0.01:
		return _travel_direction().slide(_ground_normal).normalized()
	return forward.normalized()


func _downhill_dir() -> Vector3:
	return TerrainQuery.downhill_dir(_terrain_manager, global_position.x, global_position.z)


func _slope_grade() -> float:
	return _ground_normal.angle_to(Vector3.UP)


func _is_climbing(downhill: Vector3, forward: Vector3) -> bool:
	if downhill == Vector3.ZERO or _slope_grade() < GliderPhysicsScript.CLIMB_DRAG_MIN_GRADE:
		return false
	var facing := forward
	if _input != null and _input.is_steering():
		var tangent := velocity.slide(_ground_normal)
		if tangent.length_squared() > 0.25:
			facing = tangent.normalized()
	return facing.dot(downhill) < GliderPhysicsScript.CLIMB_FACING_THRESHOLD


func _is_hover_at_rest() -> bool:
	if _state != State.GROUNDED:
		return false
	if _input.is_forward_held() or _is_boost_active() or is_braking():
		return false
	return velocity.slide(_ground_normal).length() <= HOVER_IDLE_SETTLE_SPEED


func _update_charge(delta: float) -> void:
	if _run_ended:
		return
	if _is_boost_active():
		var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
		var duration := state.combat_bonus.boost_duration_multiplier() if state != null else 1.0
		_charge = maxf(_charge - CHARGE_BOOST_DRAIN * delta / duration, 0.0)
		if _charge <= 0.0:
			_overheat_timer = THRUSTER_OVERHEAT_DURATION
		return
	var solar := CHARGE_SOLAR_RECHARGE * delta
	if _is_daytime():
		solar *= _solar_multiplier()
		if _charge < CHARGE_MAX:
			_charge = minf(_charge + solar, CHARGE_MAX)
		else:
			_battery = minf(_battery + solar, BATTERY_MAX)
		return
	if _battery > 0.0 and _charge < CHARGE_MAX:
		var transfer := minf(solar, _battery)
		transfer = minf(transfer, CHARGE_MAX - _charge)
		_battery -= transfer
		_charge += transfer


func _update_overheat(delta: float) -> void:
	if _overheat_timer > 0.0:
		_overheat_timer = maxf(_overheat_timer - delta, 0.0)


func _update_coast(delta: float) -> void:
	if _coast_timer > 0.0 and not _input.is_forward_held() and not _is_boost_active():
		_coast_timer = maxf(_coast_timer - delta, 0.0)
	elif not _input.is_forward_held() and not _is_boost_active() and velocity.slide(_ground_normal).length() > 1.0:
		_coast_timer = COAST_DURATION


func _update_brake_ramp(delta: float) -> void:
	if is_braking():
		_brake_hold_time = minf(_brake_hold_time + delta, BRAKE_RAMP_SEC)
	else:
		_brake_hold_time = 0.0


func _clear_landing_feedback() -> void:
	_landing_feedback_timer = 0.0
	_landing_feedback_label = ""
	if _landing_wave:
		_landing_wave.hide()


func _update_landing_feedback(delta: float) -> void:
	if _landing_feedback_timer > 0.0:
		_landing_feedback_timer = maxf(_landing_feedback_timer - delta, 0.0)
		if _landing_wave and _landing_wave.visible:
			var progress := 1.0 - _landing_feedback_timer / LANDING_FEEDBACK_DURATION
			_landing_wave.set_age(progress * LandingSandWave.IMPACT_SEC)
	if _landing_stabilize_timer > 0.0:
		_landing_stabilize_timer = maxf(_landing_stabilize_timer - delta, 0.0)
	if _grounded_lock_timer > 0.0:
		_grounded_lock_timer = maxf(_grounded_lock_timer - delta, 0.0)


func _update_camera(delta: float) -> void:
	if _camera == null:
		return
	var steering := _input != null and _input.is_steering() and not _run_ended
	_camera.follow(
		get_camera_follow_target(),
		get_camera_follow_yaw(),
		get_camera_follow_velocity(),
		delta,
		get_camera_follow_grounded(),
		_terrain_manager,
		steering,
		_glider_speed_bonus()
	)


func _flat_yaw_forward() -> Vector3:
	return MathUtil.yaw_forward(_yaw)


func _horizontal_velocity() -> Vector3:
	return MathUtil.horizontal(velocity)


func _yaw_from_horizontal(horizontal: Vector3) -> float:
	return atan2(horizontal.x, horizontal.z)


func _coast_blend() -> float:
	if _coast_timer > 0.0:
		return clampf(_coast_timer / COAST_DURATION, 0.0, 1.0)
	return 0.0


func _brake_strength() -> float:
	if is_braking():
		var t := clampf(_brake_hold_time / BRAKE_RAMP_SEC, 0.0, 1.0)
		return t * t
	return 0.0


func _thruster_accel(forward_held: bool) -> float:
	var base := GliderPhysicsScript.CRUISE_GROUND_ACCEL * BOOST_MULTIPLIER
	return base if forward_held else base * 0.65


func _is_boost_active() -> bool:
	if _state == State.VORTEX:
		return false
	return _boost_unlocked and _input != null and _input.is_boost_held() and has_propulsion() and not is_overheated()


func _is_boost_climb_active() -> bool:
	if _is_boost_active():
		return true
	if not _is_climbing(_downhill_dir(), _board_forward_on_ground()):
		return false
	return _horizontal_velocity().length() >= AHEAD_NORMAL_MIN_SPEED


func _resolve_input() -> GliderInputScript:
	var input := get_node_or_null("GliderInput") as GliderInputScript
	if input != null:
		return input
	var parent := get_parent()
	if parent != null:
		return parent.get_node_or_null("GliderInput") as GliderInputScript
	return null


func _uses_external_camera() -> bool:
	var parent := get_parent()
	return parent != null and parent.has_method("get_follow_camera")


# --- Public API ---

func is_grounded() -> bool:
	return _state == State.GROUNDED


func get_airtime() -> float:
	return _airborne_time if is_gliding() else 0.0


func is_gliding() -> bool:
	return _state == State.GLIDING


func is_diving() -> bool:
	return is_gliding() and _input != null and _input.is_dive_held() and not is_braking()


func is_landing() -> bool:
	return _landing_stabilize_timer > 0.0


func play_hit_reaction() -> void:
	_landing_stabilize_timer = LANDING_STABILIZE_DURATION
	if _state != State.GROUNDED:
		return
	var anim := _get_anim_controller()
	if anim != null:
		anim.force_landing_reaction()


func _get_anim_controller() -> GliderAnimControllerScript:
	var skin := get_node_or_null("Visual/GliderSkin")
	if skin == null:
		return null
	return skin.get_node_or_null("GliderAnimController") as GliderAnimControllerScript


func consume_jump_anim_trigger() -> bool:
	if not _jump_anim_pending:
		return false
	_jump_anim_pending = false
	return true


func is_boost_anim_pending() -> bool:
	return _boost_anim_pending


func consume_boost_anim_trigger() -> bool:
	if not _boost_anim_pending:
		return false
	_boost_anim_pending = false
	return true


func consume_brake_anim_trigger() -> bool:
	if not _brake_anim_pending:
		return false
	_brake_anim_pending = false
	return true


func is_boost_active() -> bool:
	return _is_boost_active()


func is_forward_held() -> bool:
	return _state != State.VORTEX and _input != null and _input.is_forward_held()


func get_horizontal_speed() -> float:
	return _horizontal_velocity().length()


func get_steer_axis() -> float:
	if _state == State.VORTEX or _input == null:
		return 0.0
	return clampf(_input.get_steer(), -1.0, 1.0)


func get_strafe_axis() -> float:
	if _state == State.VORTEX or _input == null:
		return 0.0
	return clampf(_input.get_strafe(), -1.0, 1.0)


func get_anim_steer() -> float:
	# Let the rider lean out of a carve as the board finishes turning.
	var actual := clampf(-_turn_rate / SAIL_TURN_RATE, -1.0, 1.0)
	return lerpf(get_steer_axis(), actual, 0.3)


func is_run_ended() -> bool:
	return _run_ended


## Swarm / hazard shove. Applied after surf constraints so ground surf doesn't wipe it
## the same tick. Air W/boost hold re-locks XZ afterward so knockback cannot ratchet air speed.
func queue_knockback(velocity_delta: Vector3) -> void:
	if _run_ended or not _piloted:
		return
	_pending_knockback += velocity_delta


func _apply_pending_knockback(state: PhysicsDirectBodyState3D) -> void:
	if _pending_knockback.length_squared() < 0.0001:
		return
	state.linear_velocity += _pending_knockback
	_pending_knockback = Vector3.ZERO


func end_run(reason: String = "") -> void:
	_storm_drift = Vector3.ZERO
	if _run_ended:
		return
	_finish_vortex_entry()
	_clear_jump_input()
	_clear_landing_feedback()
	_end_reason = reason
	_run_ended = true
	if reason == "death" and not is_falling_into_rift():
		if _death_sequence != null and _death_sequence.has_method("begin"):
			_death_sequence.begin(reason)
	else:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
	_yaw_velocity = 0.0
	_turn_rate = 0.0
	run_ended.emit()


func set_death_physics_active(active: bool) -> void:
	_death_physics_active = active


func is_death_physics_active() -> bool:
	return _death_physics_active


func reset_for_respawn() -> void:
	_fall_center = Vector3.INF
	_last_supported = Vector3.INF
	_storm_drift = Vector3.ZERO
	_captor = null
	_whirl_grace = 0.0
	_finish_vortex_entry()
	_vortex_site = null
	_jumped_into_air = false
	_sand_seconds = 0.0
	_downhill_bonus = 0.0
	_great_jump = false
	_launch_speed = 0.0
	_launch_hold = 0.0
	_launch_arc = false
	_wind = GliderPhysicsScript.WindMomentum.new()
	_chain_grace = 0.0
	_dive_recovery = 0.0
	_clear_landing_feedback()
	if _death_sequence != null and _death_sequence.has_method("cleanup"):
		_death_sequence.cleanup()
	_death_physics_active = false
	_run_ended = false
	_end_reason = ""
	_manual_tilt = false
	_tilt_returning = false
	_state = State.GROUNDED
	velocity = Vector3.ZERO
	_pending_knockback = Vector3.ZERO
	_yaw_velocity = 0.0
	_turn_rate = 0.0
	_charge = CHARGE_MAX
	_battery = 0.0
	_overheat_timer = 0.0
	_coast_timer = 0.0
	_brake_hold_time = 0.0
	_landing_stabilize_timer = 0.0
	_grounded_lock_timer = 0.0
	_airborne_time = 0.0
	_jump_cooldown = 0.0
	_jump_landing_grace_timer = 0.0
	_jump_anim_pending = false
	_crest_jump_timer = 0.0
	_clear_jump_input()
	_boost_anim_pending = false
	_was_boost_active = false
	_brake_anim_pending = false
	_was_brake_active = false
	_air_hold_horizontal_speed = 0.0
	_hull_integrity = 1.0
	if _terrain_manager != null:
		var spawn_x := global_position.x
		var spawn_z := global_position.z
		var spawn_y := (
			_terrain_manager.sample_height(spawn_x, spawn_z)
			+ GliderPhysicsScript.BASE_HEIGHT
			+ 0.05
		)
		teleport_to(Vector3(spawn_x, spawn_y, spawn_z), _yaw)
		_ground_normal = _terrain_manager.sample_normal(spawn_x, spawn_z)
		_smoothed_predictive_normal = _ground_normal
		_smoothed_center_normal = _ground_normal
		_smoothed_pitch_normal = _ground_normal
		_smoothed_clearance = _get_raw_clearance()
		_sync_visual_basis_from_ground()
	_reset_animation_controllers()


func clear_accumulated_sand() -> void:
	var sand := get_node_or_null("SandAccumulation") as GliderSandScript
	if sand != null:
		sand.clear()


func _reset_animation_controllers() -> void:
	var skin := get_node_or_null("Visual/GliderSkin")
	if skin == null:
		return
	var body_anim := skin.get_node_or_null("GliderAnimController")
	if body_anim != null and body_anim.has_method("reset_animation_state"):
		body_anim.reset_animation_state()
	var sail_anim := skin.get_node_or_null("SailAnimController")
	if sail_anim != null and sail_anim.has_method("reset_animation_state"):
		sail_anim.reset_animation_state()


## RigidBody3D teleports must sync PhysicsServer or the body snaps back next tick.
func teleport_to(world_pos: Vector3, yaw: float) -> void:
	_channel_normal = Vector3.ZERO
	_pipe_takeoff = null
	_fall_center = Vector3.INF
	_last_supported = Vector3.INF
	_storm_drift = Vector3.ZERO
	_captor = null
	_whirl_grace = 0.0
	_finish_vortex_entry()
	_vortex_site = null
	_jumped_into_air = false
	_sand_seconds = 0.0
	_clear_jump_input()
	_crest_jump_timer = 0.0
	_downhill_bonus = 0.0
	_great_jump = false
	_launch_speed = 0.0
	_launch_hold = 0.0
	_launch_arc = false
	_wind = GliderPhysicsScript.WindMomentum.new()
	_chain_grace = 0.0
	_dive_recovery = 0.0
	_air_hold_horizontal_speed = 0.0
	if _head_look != null:
		_head_look.reset()
	_tower_impact_cooldown = 0.0
	_yaw = yaw
	_yaw_velocity = 0.0
	_turn_rate = 0.0
	_smoothed_bank = 0.0
	_bank_command = 0.0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), world_pos)
	global_transform = xf
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(
		get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO
	)
	PhysicsServer3D.body_set_state(
		get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO
	)


## Tower visits can pause the rider in the air, then place them back on the sand.
## Resume grounded without grading that placement as a landing.
func settle_grounded() -> void:
	_jumped_into_air = false
	_crest_jump_timer = 0.0
	_state = State.GROUNDED
	_airborne_time = 0.0
	_manual_tilt = false
	_tilt_returning = false
	_smoothed_clearance = _get_raw_clearance()
	_landing_stabilize_timer = LANDING_STABILIZE_DURATION
	_grounded_lock_timer = GROUNDED_LOCK_DURATION
	_clear_landing_feedback()


func get_end_reason() -> String:
	return _end_reason


func is_piloted() -> bool:
	return _piloted


func set_piloted(active: bool) -> void:
	if not active:
		_storm_drift = Vector3.ZERO
		_finish_vortex_entry()
	_piloted = active
	if active:
		collision_layer = _saved_collision_layer
	else:
		_clear_jump_input()
		_clear_landing_feedback()
		_crest_jump_timer = 0.0
		_saved_collision_layer = collision_layer
		collision_layer = 0


func get_clearance() -> float:
	return _get_clearance()


func get_raw_clearance() -> float:
	return _get_raw_clearance()


func get_smoothed_clearance() -> float:
	return _smoothed_clearance


func get_yaw() -> float:
	return _yaw


func get_terrain_manager() -> TerrainManager:
	return _terrain_manager


func get_camera_follow_target() -> Node3D:
	if _is_death_camera_active() and _death_sequence != null and _death_sequence.has_method("get_camera_target"):
		var target: Node3D = _death_sequence.get_camera_target() as Node3D
		if target != null:
			return target
	return self


func get_camera_follow_velocity() -> Vector3:
	if _is_death_camera_active() and _death_sequence != null and _death_sequence.has_method("get_camera_velocity"):
		return _death_sequence.get_camera_velocity()
	return velocity


func get_camera_follow_yaw() -> float:
	if _is_death_camera_active() and _death_sequence != null and _death_sequence.has_method("get_camera_body_yaw"):
		return _death_sequence.get_camera_body_yaw()
	return get_yaw()


func get_camera_follow_grounded() -> bool:
	if _is_death_camera_active() and _death_sequence != null and _death_sequence.has_method("is_camera_grounded"):
		return _death_sequence.is_camera_grounded()
	return is_grounded()


func get_wind_rush() -> float:
	return smoothstep(0.0, 1.0, _wind.exposure) if _piloted and not _run_ended else 0.0


func get_wind_visual_strength() -> float:
	return 0.0 if GameSettings.preferences.get("reduced", false) else get_wind_rush()


func clear_wind_momentum() -> void:
	_wind = GliderPhysicsScript.WindMomentum.new()


func get_active_wind_bonus() -> float:
	return _wind.bonus if not _run_ended and _state != State.VORTEX else 0.0


func get_wind_speed_change() -> float:
	if _run_ended or _state == State.VORTEX or not _piloted:
		return 0.0
	if _storm_drift.is_zero_approx():
		return get_active_wind_bonus()
	# Compare ground speed with and without the applied drift, including crosswinds.
	var motion := _horizontal_velocity()
	var change := motion.length() - (motion - _storm_drift).length()
	return change if absf(change) >= 0.5 else 0.0


func get_speed_bonus() -> float:
	return _glider_speed_bonus()


func _is_death_camera_active() -> bool:
	return _run_ended and _end_reason == "death" and _death_sequence != null and _death_sequence.has_method("is_active") and _death_sequence.is_active()


func get_yaw_velocity() -> float:
	return _yaw_velocity


func get_board_pitch() -> float:
	return _board_pitch


func get_board_roll() -> float:
	return _board_roll


func get_deck_world_basis() -> Basis:
	return Basis.from_euler(Vector3(0.0, _yaw, 0.0)) * _smoothed_visual_basis


func get_predictive_normal() -> Vector3:
	return _smoothed_predictive_normal


func get_predictive_pitch_normal() -> Vector3:
	return _predictive_pitch_normal


func get_predictive_align_blend() -> float:
	return _smoothed_predict_blend


func get_base_height_offset() -> float:
	return 0.0


func get_camera_air_blend() -> float:
	return clampf(
		(_get_clearance() - GliderPhysicsScript.BASE_HEIGHT)
		/ maxf(GliderPhysicsScript.GLIDE_ENTER_HEIGHT - GliderPhysicsScript.BASE_HEIGHT, 0.01),
		0.0, 1.0
	)


func get_charge_ratio() -> float:
	return _charge / CHARGE_MAX


func get_battery_ratio() -> float:
	return _battery / BATTERY_MAX


func get_power_ratio() -> float:
	return get_charge_ratio()


func _solar_multiplier() -> float:
	var storm = Sandstorm.at(self)
	if storm == null:
		return 1.0
	var strength: float = storm.rider_exposure(global_position)
	if storm.wrath:
		return 1.0 - smoothstep(0.0, 0.5, strength)
	return lerpf(1.0, Sandstorm.SOLAR_RATE, strength)


func is_solar_charging() -> bool:
	if _run_ended or _is_boost_active() or not _is_daytime():
		return false
	return (_charge < CHARGE_MAX or _battery < BATTERY_MAX) and _solar_multiplier() > 0.0


func is_sail_deployed() -> bool:
	return is_forward_held() and not _is_boost_active() and not _run_ended


func is_boost_unlocked() -> bool:
	return _boost_unlocked


func set_boost_unlocked(enabled: bool) -> void:
	var unlocked := enabled and not _boost_unlocked
	_boost_unlocked = enabled
	if _input != null:
		_input.set_boost_input_enabled(enabled)
	if unlocked:
		boost_unlocked.emit()


func is_boost_available() -> bool:
	return has_propulsion() and _charge > CHARGE_MIN_BOOST


func has_propulsion() -> bool:
	return _charge > 0.0 and not is_overheated() and not _run_ended


func is_overheated() -> bool:
	return _overheat_timer > 0.0


func get_overheat_cooldown_ratio() -> float:
	if is_overheated():
		return clampf(_overheat_timer / THRUSTER_OVERHEAT_DURATION, 0.0, 1.0)
	return 0.0


func is_braking() -> bool:
	return _state != State.VORTEX and _input != null and _input.is_brake_held()


func _is_daytime() -> bool:
	if _day_night == null:
		_day_night = get_tree().get_first_node_in_group("day_night_cycle") as DayNightCycle
	if _day_night == null:
		return true
	return not _day_night.is_night()


func get_landing_feedback() -> Dictionary:
	var duration := PERFECT_FEEDBACK_DURATION if _landing_feedback_label == "PERFECT" else LANDING_FEEDBACK_DURATION
	return {"timer": _landing_feedback_timer, "label": _landing_feedback_label, "gain": _landing_gain,
		"progress": 1.0 - _landing_feedback_timer / duration}


func get_hull_integrity() -> float:
	return _hull_integrity
