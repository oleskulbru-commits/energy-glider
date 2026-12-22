class_name TeslaStrike
extends Node3D

## Vertical sky bolt, or a hop arc between two aim points. World-parented.

const VfxIntensity := preload("res://scripts/vfx/vfx_intensity.gd")
const AIM_UP_M := 0.7
const HEIGHT_M := 12.0
const LIFETIME_SEC := 0.12
const SPARK_SEC := 0.28
const CORE_RADIUS := 0.13
const GLOW_RADIUS := 0.30

static var _spark_mesh := SparkParticleVfx.round_spark(
	0.1, Color(0.95, 0.88, 1.0, 1.0), Color(0.7, 0.4, 1.0, 1.0), 5.0
)
static var _core_mesh := _rod_mesh(
	CORE_RADIUS, Color(1.0, 0.96, 1.0, 1.0), Color(0.92, 0.82, 1.0, 1.0), 8.0
)
static var _glow_mesh := _rod_mesh(
	GLOW_RADIUS, Color(0.72, 0.42, 1.0, 0.42 * VfxIntensity.TRAIL), Color(0.62, 0.28, 1.0, 1.0), 3.8
)

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _is_link := false


static func spawn(tree: SceneTree, aim: Vector3) -> void:
	_spawn_at(tree, aim, aim + Vector3.UP * HEIGHT_M, false)


static func spawn_link(tree: SceneTree, from: Vector3, to: Vector3) -> void:
	_spawn_at(tree, from, to, true)


static func aim_point_for(target: Node3D, from: Vector3 = Vector3.INF) -> Vector3:
	if target == null or not is_instance_valid(target):
		return Vector3.ZERO
	if from.is_finite():
		return WeaponTargeting.lock_point(target, from)
	return target.global_position + Vector3(0.0, AIM_UP_M, 0.0)


static func _spawn_at(tree: SceneTree, from: Vector3, to: Vector3, is_link: bool) -> void:
	if tree == null:
		return
	var parent := SceneUtil.world_parent(tree)
	if parent == null:
		return
	var bolt := TeslaStrike.new()
	bolt._from = from
	bolt._to = to
	bolt._is_link = is_link
	_burst_sparks(parent, to if is_link else from)
	parent.add_child(bolt)


func _ready() -> void:
	if _is_link:
		_build_link()
	else:
		global_position = _from
		_build_rod(HEIGHT_M)
	var timer := get_tree().create_timer(LIFETIME_SEC, false)
	timer.timeout.connect(queue_free)


func _build_link() -> void:
	global_position = _from
	var dir := _to - _from
	var length := dir.length()
	if length < 0.08:
		return
	if absf(dir.normalized().dot(Vector3.UP)) > 0.98:
		look_at(_to, Vector3.FORWARD)
	else:
		look_at(_to, Vector3.UP)
	_build_rod(length)


func _build_rod(height: float) -> void:
	# Every hop has the same taper. Stretch the unit cylinders along local Y.
	var mid := (Vector3.FORWARD if _is_link else Vector3.UP) * (height * 0.5)
	for mesh in [_glow_mesh, _core_mesh]:
		var rod := MeshInstance3D.new()
		rod.mesh = mesh
		rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rod.scale.y = height
		if _is_link:
			rod.rotation.x = -PI * 0.5
		rod.position = mid
		add_child(rod)


static func _rod_mesh(radius: float, albedo: Color, emission: Color, energy: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * 0.45
	mesh.bottom_radius = radius
	mesh.height = 1.0
	mesh.radial_segments = 10
	mesh.rings = 1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = albedo
	mat.emission_enabled = true
	mat.emission = emission
	mat.emission_energy_multiplier = energy
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if albedo.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	return mesh


static func _burst_sparks(parent: Node, at: Vector3) -> void:
	var sparks := CPUParticles3D.new()
	sparks.name = "TeslaSparks"
	sparks.emitting = false
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = 28
	sparks.lifetime = SPARK_SEC
	sparks.randomness = 0.7
	sparks.direction = Vector3(0.0, 1.0, 0.0)
	sparks.spread = 180.0
	sparks.gravity = Vector3(0.0, -10.0, 0.0)
	sparks.initial_velocity_min = 5.0
	sparks.initial_velocity_max = 13.0
	sparks.scale_amount_min = 0.7
	sparks.scale_amount_max = 1.5
	sparks.color = Color(0.86, 0.7, 1.0, 1.0)
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.local_coords = false
	sparks.top_level = true
	sparks.mesh = _spark_mesh
	# A top-level transform alone still tears down the sparks with the bolt.
	parent.add_child(sparks)
	sparks.global_position = at
	sparks.restart()
	sparks.emitting = true
	parent.get_tree().create_timer(SPARK_SEC + 0.05, false).timeout.connect(sparks.queue_free)
