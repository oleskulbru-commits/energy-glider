extends RefCounted

## Visual response of the chase camera. The orbit, zoom and weapon heading
## never integrate these offsets. All distances are in metres.
const CRUISE_BANK := deg_to_rad(1.5)
const BOOST_BANK := deg_to_rad(2.5)
const BOOST_REACH := 0.64 # At 12 degrees, dropping 15 cm puts the 6 m boom at 6.6 m.
const BOOST_DROP := 0.15
const IMPACT_RATE := 18.0
const LAND_DIP_M := 0.12
const LAND_COMPRESS_SEC := 0.07
const LAND_SETTLE_SEC := 0.24
const DAMPING := 10.0
const FREQUENCY := 9.0
const STIFFNESS := DAMPING * DAMPING + FREQUENCY * FREQUENCY

var boost := 0.0
var bank := 0.0
var handheld_scale := 1.0
var aim := 0.0

var _speed := 0.0
var _yaw := 0.0
var _grounded := true
var _boosting := false
var _air := 0.0
var _apex := 0.0
# X is signed turn intensity, Y is vertical lag, Z is fore/aft travel.
var _sway := Vector3.ZERO
var _rate := Vector3.ZERO
var _hit := Vector3.ZERO
var _hit_rate := Vector3.ZERO
var _land_depth := 0.0
var _land_time := 0.0
var _scrape := Vector3.ZERO
var _scrape_phase := 0.0


func reset_follow(speed: float, yaw: float, grounded: bool, boosting: bool, aiming: bool) -> void:
	_speed = speed
	_yaw = yaw
	_grounded = grounded
	_boosting = boosting
	aim = float(aiming)
	boost = 0.0
	bank = 0.0
	handheld_scale = 1.0
	_air = 0.0
	_apex = 0.0
	_sway = Vector3.ZERO
	_rate = Vector3.ZERO


func clear_impacts() -> void:
	_hit = Vector3.ZERO
	_hit_rate = Vector3.ZERO
	_land_depth = 0.0
	_land_time = 0.0
	_scrape = Vector3.ZERO
	_scrape_phase = 0.0


func kick(direction: Vector3, strength: float) -> void:
	# All blasts in a chain share one bounded spring.
	if strength > 0.0 and not direction.is_zero_approx():
		_hit_rate = (_hit_rate + direction.normalized() * strength * 5.6).limit_length(6.0)


func land(strength: float) -> void:
	if strength > 0.0:
		_land_depth = LAND_DIP_M * strength
		_land_time = 0.0


func step_landing(dt: float) -> float:
	if _land_depth == 0.0:
		return 0.0
	_land_time += dt
	var end := LAND_COMPRESS_SEC + LAND_SETTLE_SEC
	if _land_time >= end:
		_land_depth = 0.0
		return 0.0
	var dip := smoothstep(0.0, LAND_COMPRESS_SEC, _land_time)
	var release := smoothstep(LAND_COMPRESS_SEC, end, _land_time)
	return _land_depth * (dip - release) * (1.0 - aim)


func scrape(normal: Vector3, slide_speed: float) -> void:
	var amplitude := 0.014 * smoothstep(3.0, 26.0, slide_speed)
	if amplitude > 0.0:
		_scrape = normal * amplitude


func step_impacts(dt: float, forward: Vector3) -> Vector3:
	if _hit == Vector3.ZERO and _hit_rate == Vector3.ZERO and _scrape == Vector3.ZERO:
		return Vector3.ZERO
	if _hit != Vector3.ZERO or _hit_rate != Vector3.ZERO:
		# Exact critically damped return. A full hit peaks after 56 ms.
		var decay := exp(-IMPACT_RATE * dt)
		var v := _hit_rate + IMPACT_RATE * _hit
		_hit = ((_hit + v * dt) * decay).limit_length(0.14)
		_hit_rate = (_hit_rate - v * IMPACT_RATE * dt) * decay
		if _hit.length_squared() + _hit_rate.length_squared() < 0.000001:
			_hit = Vector3.ZERO
			_hit_rate = Vector3.ZERO
	var push := _hit
	if _scrape != Vector3.ZERO:
		_scrape_phase = fmod(_scrape_phase + TAU * 10.0 * dt, TAU)
		push += _scrape * sin(_scrape_phase)
		_scrape = _scrape.move_toward(Vector3.ZERO, 0.12 * dt)
	# While aiming keep just a little recoil along the view axis.
	return push.lerp(forward * push.dot(forward) * 0.35, aim)


func step_follow(
	dt: float, yaw: float, speed: float, vertical_speed: float, grounded: bool,
	steering: bool, boosting: bool, aiming: bool, forward: Vector3, view_weight: float
) -> Vector3:
	aim = lerpf(aim, float(aiming), 1.0 - exp(-18.0 * dt))
	var inv_dt := 1.0 / maxf(dt, 0.0001)
	var acceleration := (speed - _speed) * inv_dt
	var turn := 0.0
	if steering:
		# Positive steering turns right, which decreases body yaw.
		var yaw_rate := -angle_difference(_yaw, yaw) * inv_dt
		var full_turn := GliderPlayer.BOOST_TURN_RATE if boosting else GliderPlayer.SAIL_TURN_RATE
		turn = clampf(yaw_rate / full_turn, -1.0, 1.0)
		turn *= smoothstep(3.0, 22.0, speed)
	var drive := smoothstep(1.0, 14.0, speed)
	if boosting and not _boosting:
		_rate.z = minf(_rate.z + 3.1 * drive, 3.1)
	if not grounded and _grounded:
		var launch := smoothstep(0.6, 4.0, vertical_speed)
		_rate.y -= 3.6 * launch
		_rate.z += 1.9 * launch
	_speed = speed
	_yaw = yaw
	_boosting = boosting
	_grounded = grounded

	boost = lerpf(boost, drive if boosting else 0.0, 1.0 - exp(-6.0 * dt))
	_air = lerpf(_air, float(not grounded), 1.0 - exp(-4.5 * dt))
	# Ease out the landing view even if the vertical speed stops in one tick.
	var lift := 0.10 * _air * smoothstep(0.0, 5.0, -vertical_speed) if not grounded else 0.0
	_follow_spring(Vector3(turn, lift, clampf(acceleration * 0.008, -0.16, 0.13)), dt)
	var quiet := (1.0 - smoothstep(0.5, 3.8, absf(vertical_speed))) if not grounded else 0.0
	_apex = lerpf(_apex, quiet, 1.0 - exp(-10.0 * dt))
	handheld_scale = (1.0 - 0.78 * _apex) * (1.0 - 0.82 * aim)

	var weight := view_weight * (1.0 - aim)
	var lean := clampf(_sway.x, -1.0, 1.0) * weight * (1.0 - 0.42 * _air)
	bank = lean * lerpf(CRUISE_BANK, BOOST_BANK, boost)
	var back := BOOST_REACH * boost + _sway.z + 0.26 * _air
	var height := _sway.y - BOOST_DROP * boost
	return forward.cross(Vector3.UP) * (-0.22 * lean) + (Vector3.UP * height - forward * back) * weight


func _follow_spring(target: Vector3, dt: float) -> void:
	# A small overshoot on reversals. Solve the damped spring directly so
	# frame pacing never changes the damping or requires substeps.
	var error := _sway - target
	var decay := exp(-DAMPING * dt)
	var c := decay * cos(FREQUENCY * dt)
	var s := decay * sin(FREQUENCY * dt) / FREQUENCY
	_sway = target + error * c + (_rate + DAMPING * error) * s
	_rate = _rate * c - (DAMPING * _rate + STIFFNESS * error) * s
