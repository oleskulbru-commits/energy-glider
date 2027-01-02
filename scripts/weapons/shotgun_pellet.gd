class_name ShotgunPellet
extends MultiMeshInstance3D

## One visual batch for the entire hitscan volley. No pellet collision or homing.
const Flash := preload("res://scripts/vfx/ballistic_flash.gd")
const SandWake := preload("res://scripts/vfx/rifle_sand_wake.gd")
const WAKE_LANES := [1, 4, 7, 10, 13]
const STEPS := 5
const MIN_SPEED_SCALE := 0.78
const MAX_IMPACTS := 5
const RECOIL := 0.31

@export var pellet_mesh: QuadMesh
@export var wake_mesh: QuadMesh

var _speed: float
var _travel: float
var _distance := 0.0
var _impacts := 0
var _ground_hit := Vector3.INF


func impact(point: Vector3, direction: Vector3, critical: bool) -> void:
	# Bound overdraw even when the cone catches an entire swarm.
	if _impacts >= MAX_IMPACTS:
		return
	_impacts += 1
	Flash.spawn(get_parent(), point, direction, false, critical, false, true)
	if _ground_hit != Vector3.INF:
		return
	var terrain := get_tree().get_first_node_in_group("terrain_manager") as TerrainManager
	if terrain and absf(point.y - terrain.sample_height(point.x, point.z)) < 1.45:
		_ground_hit = point


func launch(
	origin: Vector3, aim: Vector3, lock: Vector3, spread: PackedVector3Array,
	speed: float, travel: float
) -> void:
	top_level = true
	var camera := get_viewport().get_camera_3d()
	var muzzle := Flash.muzzle_position(origin, aim, camera)
	global_position = muzzle
	# Converge from the visible gun to the lock, keeping very close shots forward.
	if (lock - muzzle).dot(aim) > 1.0:
		aim = muzzle.direction_to(lock)
	var up := Vector3.FORWARD if absf(aim.y) > 0.98 else Vector3.UP
	var basis_aim := Basis.looking_at(aim, up)
	Flash.spawn(get_parent(), muzzle, aim, true, false, false, true)
	# Use one ground puff for the entire volley.
	if _ground_hit != Vector3.INF:
		var terrain := get_tree().get_first_node_in_group("terrain_manager") as TerrainManager
		SandImpactDust.spawn(get_tree(), _ground_hit, terrain, SandParticleVfx.BurstPreset.LIGHT, 0.78)
	if camera is GliderCamera:
		var chase := camera as GliderCamera
		chase.add_impact_trauma(maxf(0.0, RECOIL - chase.get_impact_trauma()), -aim)

	_travel = travel
	_speed = maxf(speed, travel / 0.2)
	_distance = _speed * 0.008
	set_instance_shader_parameter(&"volley", Vector2(_distance, _travel))
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = pellet_mesh
	multimesh.instance_count = spread.size()
	# Vertex shader moves the tips from the muzzle along the local -Z axes.
	extra_cull_margin = travel + 1.0
	var wake := _make_wake(muzzle)
	for i in spread.size():
		var axis := basis_aim * Basis.looking_at(spread[i])
		var weight := fposmod(i * 0.618 + 0.27, 1.0)
		var pace := lerpf(MIN_SPEED_SCALE, 1.0, weight)
		multimesh.set_instance_transform(i, Transform3D(axis, Vector3.ZERO))
		multimesh.set_instance_custom_data(i, Color(pace, 0.52 + 0.62 * weight, 0.38 + 0.46 * weight))
		if wake and i in WAKE_LANES:
			# Schedule only a handful of wakes, leaving clear air between the lanes.
			var dir := -axis.z
			wake.begin_leg(muzzle + dir * 0.85)
			for step in range(1, STEPS + 1):
				var reach := 0.85 + step * (1.8 + weight * 0.85)
				wake.extend_to(muzzle + dir * reach, reach / (_speed * pace))


func _make_wake(muzzle: Vector3) -> SandWake:
	var field := get_tree().get_first_node_in_group("wind_field") as WindField
	if not field:
		return null
	var wind := field.get_wind_at(muzzle)
	if wind.length_squared() <= 0.01:
		return null
	var wake := SandWake.new()
	add_sibling(wake)
	wake.start(muzzle, wind, wake_mesh, STEPS * WAKE_LANES.size())
	return wake


func _physics_process(delta: float) -> void:
	_distance += _speed * delta
	if _distance * MIN_SPEED_SCALE >= _travel:
		queue_free()
		return
	set_instance_shader_parameter(&"volley", Vector2(_distance, _travel))
