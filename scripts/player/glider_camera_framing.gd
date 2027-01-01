extends RefCounted

## Small corrections to the chase boom, before its normal collision checks.
## Only the terrain manager and boss are polled. Blend the view every tick.
const SAMPLE_INTERVAL := 0.125
const LOW_ANGLE := 0.14
const CANYON_CLOSER := 0.32
const DROP_RISE := 0.30
const BOSS_PULLBACK := 0.25
const BOSS_FOV := 2.0

var extra_fov := 0.0
var watch_drops := false
var _until_sample := 0.0
var _landscape := Vector3.ZERO
var _boss_target := 0.0
var _boss := 0.0
var _lower := 0.0
var _closer := 0.0
var _drop_hold := 0.0
var _drop := 0.0


func reset() -> void:
	_until_sample = 0.0
	_landscape = Vector3.ZERO
	_boss_target = 0.0
	_boss = 0.0
	_lower = 0.0
	_closer = 0.0
	_drop_hold = 0.0
	_drop = 0.0
	extra_fov = 0.0
	watch_drops = false


func step(
	terrain: TerrainManager, point: Vector3, forward: Vector3, speed: float,
	grounded: bool, distance: float, weight: float, dt: float
) -> Vector3:
	_until_sample -= dt
	if _until_sample <= 0.0:
		_until_sample = SAMPLE_INTERVAL
		_landscape = terrain.camera_landscape(point - terrain.global_position)
		if terrain.home_hangar:
			_landscape.x *= smoothstep(30.0, 65.0, Vector2(point.x, point.z).distance_to(terrain.run_origin))
		watch_drops = _landscape.z > 0.0
		_boss_target = _boss_in_view(terrain.get_tree(), point, forward)

	var blend := 1.0 - exp(-3.2 * dt)
	var low := _landscape.x * smoothstep(5.0, 22.0, speed) if grounded else 0.0
	_lower = lerpf(_lower, low, blend)
	_closer = lerpf(_closer, _landscape.y, blend)
	_boss = lerpf(_boss, _boss_target, blend)
	# Keep a short lip visible through takeoff, then let the normal descent
	# camera take over. Flat plates and ordinary jumps need no extra pitch.
	if _drop_hold > 0.0:
		_drop_hold -= dt
		_drop = lerpf(_drop, 1.0, 1.0 - exp(-13.0 * dt))
	else:
		_drop = lerpf(_drop, 0.0, blend)

	# Preserve headroom as the Sun Eater rises, without stacking two low
	# angles on dunes. A drop takes priority over the boss silhouette.
	var height := lerpf(-LOW_ANGLE * maxf(_lower, _boss), DROP_RISE, _drop)
	var push := lerpf(CANYON_CLOSER * _closer, -BOSS_PULLBACK, _boss)
	extra_fov = BOSS_FOV * _boss * weight
	return (Vector3.UP * height + forward * push) * (weight * minf(distance / 6.0, 1.0))


## Use the difference between two existing clearance samples so jumping
## high above a continuous surface cannot be mistaken for a chasm.
func observe_drop(rim_y: float, ahead_y: float) -> void:
	if rim_y - ahead_y > 8.0:
		_drop_hold = 0.18


func _boss_in_view(tree: SceneTree, point: Vector3, forward: Vector3) -> float:
	var boss := tree.get_first_node_in_group(&"sun_eater") as SunEater
	if not boss or not boss.is_visible_in_tree() or not boss.is_alive() or boss.is_buried_waiting() or boss.is_sinking():
		return 0.0
	var offset := MathUtil.horizontal(boss.global_position - point)
	var distance := offset.length()
	if distance < 0.01 or distance >= 175.0:
		return 0.0
	var facing := forward.dot(offset) / distance
	return smoothstep(0.35, 0.85, facing) * (1.0 - smoothstep(80.0, 175.0, distance))
