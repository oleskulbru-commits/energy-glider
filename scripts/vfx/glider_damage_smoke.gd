extends GPUParticles3D

## A short, deck-relative plume stays connected to the damaged rail even
## at boost speed. The heat rises at rest and streams back in motion.
const IDLE := Vector3(0.6, 1.2, -0.7)
const CRUISE := Vector3(1.18, 0.55, -5.5)


func _init() -> void:
	name = "DamageSmoke"
	emitting = false
	position = Vector3(0.22, 0.12, -0.7)
	local_coords = true
	amount = 18
	lifetime = 0.55
	fixed_fps = 60
	visibility_aabb = AABB(Vector3(-2.5, -2.5, -6), Vector3(5, 6, 8))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var motion := ParticleProcessMaterial.new()
	motion.spread = 11.0
	motion.gravity = Vector3.UP * 2.3
	process_material = motion
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/drone_debris_smoke.gdshader")
	mat.set_shader_parameter(&"noise_map", preload("res://assets/materials/vfx/sand_noise.tres"))
	mat.set_shader_parameter(&"smolder", true)
	var quad := QuadMesh.new()
	quad.material = mat
	draw_pass_1 = quad


func trail(speed: float, reduced: bool) -> void:
	var wind := smoothstep(0.0, GliderPhysics.FLAT_MAX_SPEED, speed)
	var drift := IDLE.lerp(CRUISE, wind)
	var motion := process_material as ParticleProcessMaterial
	motion.direction = drift.normalized()
	motion.initial_velocity_min = drift.length() * 0.93
	motion.initial_velocity_max = drift.length() * 1.07
	amount_ratio = lerpf(0.22, 1.0, wind) * (0.35 if reduced else 1.0)
	if not emitting:
		emitting = true
