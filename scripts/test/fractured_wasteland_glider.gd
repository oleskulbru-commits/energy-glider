extends GliderPlayer

## The campaign hover controller expects a continuous slope. For this course,
## test actual support once at the board's center before running its probes.
const Wasteland := preload("res://scripts/test/fractured_wasteland_terrain.gd")
const FATAL_DROP := 28.0

@export var tilted_plates := false

var _over_gap := false
var _walked_off := false
var _bottom := 0.0
var _lip := 0.0
var _support_offset := 0.0
var _support_slope := Vector2.ZERO
var fall_depth := 0.0


func _fracture_field() -> Wasteland:
	return _terrain_manager as Wasteland


func _physics_process(delta: float) -> void:
	var field := _fracture_field()
	if not field:
		super._physics_process(delta)
		return
	if freeze or is_run_ended():
		return
	var p := global_position - field.global_position
	var lip := field.lip_height(p.x, p.z)
	var surface := field.sample_surface(p.x, p.z)
	_bottom = surface.w
	var was_open := _over_gap
	_over_gap = lip - _bottom > Wasteland.OPEN_DROP
	if _over_gap:
		if not was_open:
			_lip = lip
		if _state == State.GROUNDED:
			# Carry a genuine uphill takeoff into normal glide. Flat edges
			# and low-speed misses still drop immediately. No extra impulse.
			_detach_from_crest_lip()
			var climb := _support_slope.dot(Vector2(velocity.x, velocity.z))
			_walked_off = climb < 1.0 or velocity.y < 0.5
			if _walked_off:
				_airborne_time = GliderPhysicsScript.AIR_GRAVITY_RAMP_DURATION
		fall_depth = maxf(0.0, _lip - p.y)
		if fall_depth >= FATAL_DROP or (fall_depth > 1.0 and p.y <= _bottom + 0.25):
			end_run("death")
			return
	else:
		_walked_off = false
		fall_depth = 0.0
		_support_offset = _bottom - lip
		if tilted_plates:
			# The centre ray already hit the triangle we are riding. Extend
			# that plane to the other probes, ignoring the chipped bevels.
			if _support_offset < 0.65 or was_open:
				_support_slope = Vector2.ZERO
			if _support_offset >= 0.65 and surface.y > 0.91:
				var grade := -Vector2(surface.x, surface.z) / surface.y
				# Soften a brief bevel without locking its angle in for an
				# entire ramp when the first contact was on the chipped rim.
				_support_slope = grade if _support_slope == Vector2.ZERO else _support_slope.move_toward(grade, 0.5 * delta)
		if was_open:
			_smoothed_clearance = p.y - BOARD_BOTTOM_OFFSET - _bottom
	super._physics_process(delta)


func get_bounce_clearance(teleported: bool) -> float:
	if _over_gap and not teleported:
		# Hover smoothing lags a missing floor by several seconds. The centre
		# probe already found the drop. Only nearby banks can still light us.
		return global_position.y - BOARD_BOTTOM_OFFSET - _bottom
	return super(teleported)


func _get_ground_y(x: float, z: float) -> float:
	var field := _fracture_field()
	if not field:
		return super._get_ground_y(x, z)
	# Keep all attitude probes on the supporting slab. A probe extending
	# over a neighbouring edge must not tilt the board toward a 200 m drop.
	if _over_gap:
		return _bottom
	if _support_slope != Vector2.ZERO:
		return _bottom + _support_slope.dot(Vector2(x - global_position.x, z - global_position.z))
	return field.lip_height(x - field.global_position.x, z) + _support_offset


func _sample_terrain_normal(world_x: float, world_z: float) -> Vector3:
	if not _over_gap and _support_slope != Vector2.ZERO:
		return Vector3(-_support_slope.x, 1.0, -_support_slope.y).normalized()
	return super._sample_terrain_normal(world_x, world_z)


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


func _clear_plate_support() -> void:
	_over_gap = false
	_walked_off = false
	fall_depth = 0.0
	_support_offset = 0.0
	_support_slope = Vector2.ZERO


func reset_for_respawn() -> void:
	_clear_plate_support()
	super.reset_for_respawn()
