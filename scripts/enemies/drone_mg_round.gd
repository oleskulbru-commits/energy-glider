class_name DroneMgRound
extends Node3D

## Fast enemy MG tracer. Hits terrain and spawns sand dust; no player damage per round.

const RunRandom := preload("res://scripts/game/run_random.gd")
const DroneMgRoundScript := preload("res://scripts/enemies/drone_mg_round.gd")
const SandImpactDustScript = preload("res://scripts/enemies/sand_impact_dust.gd")
const SandParticleVfxScript = preload("res://scripts/vfx/sand_particle_vfx.gd")
const SceneUtilScript := preload("res://scripts/util/scene_util.gd")

const SPEED_MPS := 140.0
const MAX_LIFE_SEC := 1.2
const GROUND_OFFSET_M := 0.06
const FLYBY_RADIUS_M := 4.5
const FALLBACK_RADIUS := 0.01
const FALLBACK_HEIGHT := 0.4

static var _tracer_material: ShaderMaterial

var _dir := Vector3.DOWN
var _speed := SPEED_MPS
var _life := MAX_LIFE_SEC
var _terrain: TerrainManager
var _tracer: MeshInstance3D
var _rider: Node3D


static func fire(
	tree: SceneTree,
	aim_dir: Vector3,
	terrain: TerrainManager = null,
	speed_mps: float = SPEED_MPS,
	gun_barrel: Node3D = null,
	size_ref: MeshInstance3D = null,
	rider: Node3D = null
) -> Node3D:
	if tree == null:
		return null
	var parent := SceneUtilScript.world_parent(tree)
	if parent == null:
		return null
	var tracer: Node3D = DroneMgRoundScript.new()
	tracer._rider = rider
	parent.add_child(tracer)
	tracer.configure(aim_dir, terrain, speed_mps, gun_barrel, size_ref)
	return tracer


static func reference_has_capsule(ref: MeshInstance3D) -> bool:
	return ref != null and ref.mesh is CapsuleMesh


static func capsule_world_size(ref: MeshInstance3D) -> Vector2:
	if not reference_has_capsule(ref):
		return Vector2.ZERO
	var mesh := ref.mesh as CapsuleMesh
	var scale := ref.global_transform.basis.get_scale().abs()
	var radius_scale := maxf(scale.x, scale.z)
	return Vector2(mesh.radius * radius_scale, mesh.height * scale.y)


func configure(
	aim_dir: Vector3,
	terrain: TerrainManager,
	speed_mps: float = SPEED_MPS,
	gun_barrel: Node3D = null,
	size_ref: MeshInstance3D = null
) -> void:
	_terrain = terrain
	_speed = maxf(speed_mps, 1.0)
	_life = MAX_LIFE_SEC
	if aim_dir.length_squared() > 0.0001:
		_dir = aim_dir.normalized()
	_apply_reference_transform(gun_barrel, size_ref)
	_ensure_tracer(size_ref)
	_orient()


func _apply_reference_transform(gun_barrel: Node3D, _size_ref: MeshInstance3D) -> void:
	if gun_barrel != null:
		global_position = gun_barrel.global_position
		return
	global_position = Vector3.ZERO


func _orient() -> void:
	if _dir.length_squared() < 0.0001:
		return
	if absf(_dir.dot(Vector3.UP)) > 0.98:
		look_at(global_position + _dir, Vector3.FORWARD)
	else:
		look_at(global_position + _dir, Vector3.UP)


func _ensure_tracer(size_ref: MeshInstance3D) -> void:
	if _tracer != null:
		return
	if _tracer_material == null:
		_tracer_material = ShaderMaterial.new()
		_tracer_material.shader = preload("res://shaders/drone_mg_tracer.gdshader")

	_tracer = MeshInstance3D.new()
	_tracer.name = "Tracer"
	if reference_has_capsule(size_ref):
		_tracer.mesh = size_ref.mesh
	else:
		var capsule := CapsuleMesh.new()
		capsule.radius = FALLBACK_RADIUS
		capsule.height = FALLBACK_HEIGHT
		_tracer.mesh = capsule
	_tracer.material_override = _tracer_material
	_tracer.set_instance_shader_parameter(&"length_m", _tracer.mesh.get_aabb().size.y)
	_tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tracer.transform = Transform3D(
		Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, -1.0, 0.0)),
		Vector3.ZERO
	)
	add_child(_tracer)


func _physics_process(delta: float) -> void:
	var previous := global_position
	global_position += _dir * _speed * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()
		return
	var gap := _ground_clearance(global_position)
	if gap <= 0.0:
		# Clip the last two-metre step to the local slope before checking a near miss.
		var start_gap := maxf(_ground_clearance(previous), 0.0)
		global_position = previous.lerp(global_position, start_gap / maxf(start_gap - gap, 0.0001))
	_check_flyby(previous)
	if gap <= 0.0:
		_impact()
		queue_free()


func _check_flyby(previous: Vector3) -> void:
	if not is_instance_valid(_rider):
		return
	var listener := _rider.global_position + Vector3.UP
	if (listener - global_position).dot(_dir) > 0.0:
		return
	# Test only the segment that crossed the rider, never the line below the dune.
	_rider = null
	if (listener - previous).dot(_dir) <= 0.0:
		return
	var closest := Geometry3D.get_closest_point_to_segment(listener, previous, global_position)
	if closest.distance_squared_to(listener) <= FLYBY_RADIUS_M * FLYBY_RADIUS_M:
		EnemyAudio.play(self, &"gun_flyby", closest)


func _ground_clearance(at: Vector3) -> float:
	var ground := _terrain.sample_height(at.x, at.z) if _terrain != null else 0.0
	return at.y - ground - GROUND_OFFSET_M


func _impact() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var ground_y := 0.0
	if _terrain != null:
		ground_y = _terrain.sample_height(global_position.x, global_position.z)
	var point := Vector3(global_position.x, ground_y, global_position.z)
	EnemyAudio.play(self, &"gun_sand", point)
	SandImpactDustScript.spawn(
		tree,
		point,
		_terrain,
		SandParticleVfxScript.BurstPreset.MG,
		RunRandom.effects.randf_range(0.74, 1.0), 0.0, 0.0, _dir
	)
