extends Node3D

## One spatial source for the pack. The low rush carries over sand ridges,
## while the sharper legs and mandibles become clear as the pack crests.
const RUSH_RANGE := 205.0
const DETAIL_RANGE := 120.0
const GROUND_LOOPS := [&"crawler_scuttle", &"charger_run", &"leaper_run"]

var _weight := 0.0
var _distance_sum := 0.0
var _position_sum := Vector3.ZERO
var _target_position := Vector3.ZERO
var _target_gain := Vector2.ZERO
var _gain := Vector2.ZERO
var _duck := 1.0
var _warning_left := 0.0


func collect(member: Node3D, distance_squared: float) -> void:
	if distance_squared >= RUSH_RANGE * RUSH_RANGE:
		return
	var distance := sqrt(distance_squared)
	var weight := 1.0 - smoothstep(32.0, RUSH_RANGE, distance)
	_weight += weight
	_position_sum += member.global_position * weight
	_distance_sum += distance * weight


func finish_sample(rider: Vector3) -> void:
	_target_gain = Vector2.ZERO
	if _weight > 2.0:
		_target_position = _position_sum / _weight
		if _gain.x < 0.001:
			global_position = _target_position
		# A pack surrounding the rider can have a very close centroid even
		# when every individual is far away. Use the mean range for gain.
		var distance := _distance_sum / _weight
		var density := smoothstep(2.0, 13.0, _weight)
		var cover := _ridge_cover(rider + Vector3.UP * 1.6, _target_position + Vector3.UP)
		var near := 1.0 - smoothstep(12.0, 38.0, distance)
		# Ease off at contact distance to leave space for individual steps.
		_target_gain.x = density * (1.0 - smoothstep(42.0, RUSH_RANGE, distance)) \
			* lerpf(1.0, 0.76, cover) * (1.0 - 0.46 * near)
		_target_gain.y = density * (1.0 - smoothstep(20.0, DETAIL_RANGE, distance)) \
			* lerpf(1.0, 0.12, cover) * (1.0 - 0.55 * near)
	_weight = 0.0
	_position_sum = Vector3.ZERO
	_distance_sum = 0.0


func _ridge_cover(start: Vector3, end: Vector3) -> float:
	var terrain := get_tree().get_first_node_in_group(&"terrain_manager") as TerrainManager
	if terrain == null:
		return 0.0
	# One shared height profile per range refresh, independent of swarm size.
	var obstruction := 0.0
	for i in range(1, 10):
		var point := start.lerp(end, i * 0.1)
		obstruction = maxf(obstruction, terrain.sample_height(point.x, point.z) - point.y)
		if obstruction >= 2.0:
			return 1.0
	return smoothstep(0.0, 2.0, obstruction)


func reset() -> void:
	_gain = Vector2.ZERO
	_target_gain = Vector2.ZERO
	_warning_left = 0.0
	_duck = 1.0


func warn() -> void:
	_warning_left = 0.65


func advance(delta: float) -> void:
	_warning_left = maxf(0.0, _warning_left - delta)
	if _warning_left > 0.0:
		_duck = move_toward(_duck, 0.5, delta * 9.0)
	else:
		_duck = move_toward(_duck, 1.0, delta * 1.2)
	if _target_gain == Vector2.ZERO and _gain.is_zero_approx():
		return
	var blend := 1.0 - exp(-delta * 6.0)
	_gain = _gain.lerp(_target_gain, blend)
	global_position = global_position.lerp(_target_position, blend)


func gain_for(cue: StringName) -> float:
	return (_gain.x if cue == &"swarm_rush" else _gain.y) * _duck
