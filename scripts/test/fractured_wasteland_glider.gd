extends GliderPlayer

## The campaign hover controller expects a continuous slope. For this course,
## test actual support once at the board's center before running its probes.
const Wasteland := preload("res://scripts/test/fractured_wasteland_terrain.gd")
const FATAL_DROP := 28.0

var _over_gap := false
var _walked_off := false
var _bottom := 0.0
var _lip := 0.0
var _support_offset := 0.0
var fall_depth := 0.0


func _physics_process(delta: float) -> void:
	if freeze or is_run_ended():
		return
	var field := _terrain_manager as Wasteland
	var p := global_position
	var lip := field.lip_height(p.x, p.z)
	_bottom = field.sample_height(p.x, p.z)
	var was_open := _over_gap
	_over_gap = lip - _bottom > Wasteland.OPEN_DROP
	if _over_gap:
		if not was_open:
			_lip = lip
		if _state == State.GROUNDED:
			# Use the normal short jump grace at an edge. Simply riding off
			# gets gravity immediately, without the takeoff ramp of a jump.
			_detach_from_crest_lip()
			_airborne_time = GliderPhysicsScript.AIR_GRAVITY_RAMP_DURATION
			_walked_off = true
		fall_depth = maxf(0.0, _lip - p.y)
		if fall_depth >= FATAL_DROP or (fall_depth > 1.0 and p.y <= _bottom + 0.25):
			end_run("death")
			return
	else:
		_walked_off = false
		fall_depth = 0.0
		_support_offset = _bottom - lip
		if was_open:
			_smoothed_clearance = p.y - BOARD_BOTTOM_OFFSET - _bottom
	super._physics_process(delta)


func _get_ground_y(x: float, z: float) -> float:
	# Keep all attitude probes on the supporting slab. A probe extending
	# over a neighbouring edge must not tilt the board toward a 200 m drop.
	if _over_gap:
		return _bottom
	return (_terrain_manager as Wasteland).lip_height(x, z) + _support_offset


func _try_touchdown() -> void:
	if not _over_gap:
		super._try_touchdown()


func _enforce_floor_contact(state: PhysicsDirectBodyState3D) -> void:
	if not _over_gap:
		super._enforce_floor_contact(state)


func _execute_jump() -> void:
	_walked_off = false
	super._execute_jump()


func _preserve_air_horizontal_speed(state: PhysicsDirectBodyState3D, speed_before: float) -> void:
	# A wall impact must be able to stop the board, even with W held.
	if _over_gap and (_walked_off or fall_depth > 0.0):
		_air_hold_horizontal_speed = 0.0
		return
	super._preserve_air_horizontal_speed(state, speed_before)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _over_gap and not is_run_ended():
		if fall_depth > 1.0:
			# Below the rim the rock walls catch the body. Do not drive
			# into them with the normal forward-speed lock or hover forces.
			state.apply_central_force(Vector3.DOWN * mass * GliderPhysicsScript.AIR_GRAVITY)
			return
		if _walked_off:
			state.apply_central_force(Vector3.DOWN * mass * GliderPhysicsScript.AIR_GRAVITY * 0.5)
	super._integrate_forces(state)


func reset_for_respawn() -> void:
	_over_gap = false
	_walked_off = false
	fall_depth = 0.0
	_support_offset = 0.0
	super.reset_for_respawn()
