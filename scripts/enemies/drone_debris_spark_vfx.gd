class_name DroneDebrisSparkVfx
extends Node

## Falling metal sheds hot flecks and smoke until ground impact.

const DroneDamageSparkVfxScript := preload("res://scripts/vfx/drone_damage_spark_vfx.gd")

const MIN_GROUND_SPEED := 1.0
const TERRAIN_COLLISION_LAYER := 1
const LOCAL_OFFSET := Vector3(0.0, 0.35, 0.0)
const SMOKE_SHADER := preload("res://shaders/drone_debris_smoke.gdshader")
const NOISE := preload("res://assets/materials/vfx/sand_noise.tres")

static var _smoke_quad: QuadMesh

var _body: RigidBody3D
var _sparks: GPUParticles3D
var _smoke: GPUParticles3D
var _particle_lifetime := DroneDamageSparkVfxScript.DEBRIS_PARTICLE_LIFETIME
var _stopping := false


static func attach(
	body: RigidBody3D,
	spark_color: Color,
	chunk_scale: float = 1.0
) -> void:
	if body == null:
		return
	var fx: DroneDebrisSparkVfx = load(
		"res://scripts/enemies/drone_debris_spark_vfx.gd"
	).new()
	fx._body = body
	fx._particle_lifetime = DroneDamageSparkVfxScript.DEBRIS_PARTICLE_LIFETIME
	body.add_child(fx)
	var spark_length := DroneDamageSparkVfxScript.debris_spark_length_for_chunk(chunk_scale)
	var emission_radius := DroneDamageSparkVfxScript.debris_emission_radius_for_chunk(chunk_scale)
	var offset := LOCAL_OFFSET * clampf(chunk_scale * 0.12, 0.35, 1.5)
	fx._sparks = DroneDamageSparkVfxScript.build_looping_sparks(
		body,
		spark_color,
		"DebrisSparks",
		offset,
		1.0,
		DroneDamageSparkVfxScript.DEBRIS_PARTICLE_LIFETIME,
		DroneDamageSparkVfxScript.DEBRIS_PARTICLE_AMOUNT,
		DroneDamageSparkVfxScript.DEBRIS_VISIBILITY_AABB,
		0.5,
		1.05,
		DroneDamageSparkVfxScript.DEBRIS_GLOW_STRENGTH,
		emission_radius,
		spark_length,
		false,
		0.7,
		2.6
	)
	# Let two of the four pieces burn. Leave the others readable against the smoke.
	if body.get_index() % 2 == 0:
		fx._attach_smoke(offset)
	# One failed turbine follows the wreckage. The other pieces stay quiet until contact.
	if body.get_index() == 0:
		EnemyAudio.follow(body, &"drone_fall")
	if not body.body_entered.is_connected(fx._on_body_entered):
		body.body_entered.connect(fx._on_body_entered)


func _attach_smoke(offset: Vector3) -> void:
	if not _smoke_quad:
		var material := ShaderMaterial.new()
		material.shader = SMOKE_SHADER
		material.set_shader_parameter(&"noise_map", NOISE)
		_smoke_quad = QuadMesh.new()
		_smoke_quad.material = material

	# World-space puffs peel off the spinning panel, then lift into the wind.
	var wind := get_tree().get_first_node_in_group(&"wind_field") as WindField
	var proc := ParticleProcessMaterial.new()
	proc.gravity = Vector3.UP * 2.4
	if wind:
		proc.gravity += wind.get_wind_at(_body.global_position) * 0.55
	proc.direction = Vector3.UP
	proc.spread = 75.0
	proc.initial_velocity_min = 0.15
	proc.initial_velocity_max = 0.65
	_smoke = GPUParticles3D.new()
	_smoke.name = "DebrisSmoke"
	_smoke.position = offset
	_smoke.amount = 18
	_smoke.lifetime = 0.86
	_smoke.local_coords = false
	_smoke.visibility_aabb = DroneDamageSparkVfxScript.DEBRIS_VISIBILITY_AABB
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke.process_material = proc
	_smoke.draw_pass_1 = _smoke_quad
	_body.add_child(_smoke)


func _on_body_entered(other: Node) -> void:
	if _stopping or _body == null or _sparks == null:
		return
	if not _is_terrain_body(other):
		return
	if _body.linear_velocity.length() < MIN_GROUND_SPEED:
		return
	EnemyAudio.stop(_body, &"drone_fall")
	EnemyAudio.play(_body, &"drone_debris_hit", _body.global_position)
	_stop_sparks()


func _stop_sparks() -> void:
	if _stopping:
		return
	_stopping = true
	if _smoke:
		_smoke.emitting = false
	if _body != null and _body.body_entered.is_connected(_on_body_entered):
		_body.body_entered.disconnect(_on_body_entered)
	if _sparks != null and is_instance_valid(_sparks):
		_sparks.emitting = false
		var timer := get_tree().create_timer(_particle_lifetime + 0.1)
		timer.timeout.connect(queue_free)
	else:
		queue_free()


func _is_terrain_body(other: Node) -> bool:
	if other is StaticBody3D or other is TerrainManager:
		return true
	if other is CollisionObject3D:
		return ((other as CollisionObject3D).collision_layer & TERRAIN_COLLISION_LAYER) != 0
	return false
