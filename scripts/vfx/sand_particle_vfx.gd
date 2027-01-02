class_name SandParticleVfx
extends RefCounted

## Shared draw material for sand. Each emitter keeps its own particle simulation.

enum BurstPreset {
	LIGHT,
	HEAVY,
	MG,
	DEATH,
	CLIMB,
	EXPLOSION,
	LASER,
	LEAP_LANDING,
}

# Keep colour and density on the emitter so simultaneous effects can share
# one draw material. Profiles are built once, including the sRGB conversion.
class Profile:
	var soil: Vector3
	var dust: Vector3
	var density: float

	func _init(grains: Vector3, fines: Vector3, scale: float) -> void:
		soil = grains
		dust = fines
		density = scale

	func with_density(scale: float) -> Profile:
		return Profile.new(soil, dust, scale)

	func apply_to(emitter: GeometryInstance3D) -> void:
		emitter.set_instance_shader_parameter(&"sand_soil", soil)
		emitter.set_instance_shader_parameter(&"sand_fines", dust)
		emitter.set_instance_shader_parameter(&"density_scale", density)


# Visual targets are relative to a full blast. The density multipliers below
# compensate for base alpha, overlap and duration. Keep wind as the reference
# at 10–20% and distant haze at 5–10%.
#
# Idle 5–10%, wake 15–25%, cruise 25–35%, boost 50–60%.
# The idle multiplier stacks with the existing 0.35 speed factor.
const IDLE_SPRAY_RATIO := 0.65
static var hover := _profile("e6a36c", "f4c396", 6.5)
static var boost := _profile("f0b982", "ffdab0", 8.0)
static var glider_wake := hover.with_density(0.85)
static var glider_landing := hover.with_density(1.25)
# The launch wave uses smaller, more widely spaced puffs than an impact.
static var glider_jump := hover.with_density(2.35)

# Brief contact clouds use fewer puffs than a landing. Salt uses the
# loose sand profile with the skimmer's mineral tint in the shared shader.
static var loose_contact := hover.with_density(2.3)
static var sandstone_contact := _profile("b76035", "e9a969", 2.1)
static var basalt_contact := _profile("554644", "998275", 2.0)

# Steps 15–25%, digging 35–45%, charging 45–55%, leap landing 65–75%.
static var crawler := _profile("c8794c", "db9768", 0.60)
static var heavy_impact := crawler.with_density(1.0)
static var digging := _profile("b9623d", "e2a174", 0.90)
static var charger_breach := digging.with_density(2.15)
static var charger := _profile("ce7846", "e9ae78", 1.10)
static var charger_step := charger.with_density(0.65)
static var leaper := _profile("c66e42", "e5a570", 0.95)
# The landing ring spreads 24 puffs over a much wider area than a step.
static var leap_landing := leaper.with_density(3.2)
static var debris := _profile("b96540", "d99568", 0.85)

# Machine gun 30–40%, laser impact 80–95%, rocket impact 85–100%.
const RIFLE_WAKE_DENSITY := 0.80
static var bullet := _profile("d4844c", "ebb17d", 0.80)
static var explosion := _profile("bd673d", "eab17e", 1.6)
static var rocket_wave := explosion.with_density(1.10)
static var ground_blast := explosion.with_density(1.0)
static var laser := _profile("d77c45", "f0b780", 1.05)
static var laser_wake := laser.with_density(0.72)

const SAND_PARTICLE_MATERIAL := preload("res://assets/materials/vfx/sand_particle.tres")
const ROCKET_SMOKE_MATERIAL := preload("res://assets/materials/vfx/rocket_smoke_particle.tres")
const DRONE_MISSILE_SMOKE_MATERIAL := preload("res://assets/materials/vfx/drone_missile_smoke_particle.tres")
const FIRE_V1_PARTICLE_MATERIAL := preload("res://assets/materials/vfx/fire_v1_particle.tres")
const FIRE_V2_PARTICLE_MATERIAL := preload("res://assets/materials/vfx/fire_v2_particle.tres")
const LIGHT_BURST_SCENE := preload("res://scenes/effects/sand_burst_light_gpu.tscn")
const HEAVY_BURST_SCENE := preload("res://scenes/effects/sand_burst_heavy_gpu.tscn")
const MG_BURST_SCENE := preload("res://scenes/effects/sand_burst_mg_gpu.tscn")
const DEATH_BURST_SCENE := preload("res://scenes/effects/sand_burst_death_gpu.tscn")
const CLIMB_BURST_SCENE := preload("res://scenes/effects/sand_burst_climb_gpu.tscn")
const EXPLOSION_BURST_SCENE := preload("res://scenes/effects/sand_burst_explosion_gpu.tscn")
const LASER_IMPACT_FIRE_SCENE := preload("res://scenes/effects/laser_impact_fire_gpu.tscn")

const DEFAULT_VISIBILITY_AABB := AABB(Vector3(-4.0, -2.0, -4.0), Vector3(8.0, 4.0, 8.0))
const FREE_BUFFER_SEC := 0.1
const EMITTER_QUAD_SIZE := Vector2(2.0, 2.0)
# Reserve the full boost stream. Changing only the emission ratio keeps
# existing puffs alive when the rider starts or releases boost.
const HOVER_AMOUNT := 192
const HOVER_CRUISE_RATIO := 128.0 / HOVER_AMOUNT
const HOVER_LIFETIME := 0.205
const WAKE_AMOUNT := 48
const WAKE_LIFETIME := 1.25

const SMOKE_RIM_TEXTURE := preload("res://assets/vfx/effect_textures/radial_smoke_puff_v2.png")
const RIM := 0.25
const RIM_TINT := 0.57
const PROXIMITY_FADE_DISTANCE := 1.0

const MISSILE_TRAIL_QUAD_SIZE := Vector2(1.6, 1.6)
const MISSILE_TRAIL_NOZZLE_Z := 0.42
const ROCKET_TRAIL_COLOR := Color(1.0, 0.68, 0.32, 0.55)
const DRONE_TRAIL_COLOR := Color(0.45, 0.68, 1.0, 0.55)
const DEBRIS_FLAME_COLOR := Color(1.0, 1.0, 1.0, 0.95)
const DEBRIS_FLAME_TRAIL_OFFSET := Vector3(0.0, 0.2, 0.0)
const DEBRIS_FLAME_QUAD_SIZE := Vector2(2.2, 2.2)
const DEBRIS_FLAME_LIFETIME := 0.72
const DEBRIS_FLAME_AMOUNT := 96

static var _rocket_material: StandardMaterial3D
static var _rocket_process: ParticleProcessMaterial
static var _landing_process: ParticleProcessMaterial


static func _profile(soil_hex: String, dust_hex: String, density: float) -> Profile:
	var a := Color(soil_hex).srgb_to_linear()
	var b := Color(dust_hex).srgb_to_linear()
	return Profile.new(Vector3(a.r, a.g, a.b), Vector3(b.r, b.g, b.b), density)


static func burst_profile(preset: BurstPreset) -> Profile:
	match preset:
		BurstPreset.CLIMB:
			return digging
		BurstPreset.DEATH:
			return debris
		BurstPreset.LIGHT, BurstPreset.MG:
			return bullet
		BurstPreset.EXPLOSION:
			return explosion
		BurstPreset.LASER:
			return laser
		BurstPreset.LEAP_LANDING:
			return leap_landing
		_:
			return heavy_impact


static func configure_leap_landing(burst: GPUParticles3D) -> void:
	# Spread the heavy burst's existing 24 puffs out along the landing plane.
	# Only this preset uses the ring, even when a crawler is nearby.
	if _landing_process == null:
		_landing_process = burst.process_material.duplicate() as ParticleProcessMaterial
		_landing_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		_landing_process.emission_ring_axis = Vector3.UP
		_landing_process.emission_ring_height = 0.03
		_landing_process.emission_ring_radius = 0.42
		_landing_process.emission_ring_inner_radius = 0.36
		_landing_process.initial_velocity_min = 0.85
		_landing_process.initial_velocity_max = 1.35
		_landing_process.spread = 8.0
		_landing_process.radial_velocity_min = 3.3
		_landing_process.radial_velocity_max = 4.0
		_landing_process.gravity = Vector3(0.0, -3.5, 0.0)
	burst.local_coords = true
	burst.process_material = _landing_process


static func burst_scene(preset: BurstPreset) -> PackedScene:
	match preset:
		BurstPreset.LIGHT:
			return LIGHT_BURST_SCENE
		BurstPreset.MG:
			return MG_BURST_SCENE
		BurstPreset.DEATH:
			return DEATH_BURST_SCENE
		BurstPreset.CLIMB:
			return CLIMB_BURST_SCENE
		BurstPreset.EXPLOSION:
			return EXPLOSION_BURST_SCENE
		BurstPreset.LASER:
			return LASER_IMPACT_FIRE_SCENE
		_:
			return HEAVY_BURST_SCENE


static func spawn_burst(
	tree: SceneTree,
	impact: Vector3,
	terrain: TerrainManager = null,
	preset: BurstPreset = BurstPreset.HEAVY,
	scale_mult: float = 1.0
) -> void:
	SandImpactDust.spawn(tree, impact, terrain, preset, scale_mult)


static func material_for_emitter() -> ShaderMaterial:
	return SAND_PARTICLE_MATERIAL


static func material_for_rocket_trail() -> StandardMaterial3D:
	if _rocket_material == null:
		_rocket_material = _smoke_material(ROCKET_SMOKE_MATERIAL)
	return _rocket_material


static func material_for_drone_missile_trail() -> StandardMaterial3D:
	return _smoke_material(DRONE_MISSILE_SMOKE_MATERIAL)


static func material_for_debris_flame_trail() -> ShaderMaterial:
	return FIRE_V1_PARTICLE_MATERIAL


static func material_for_laser_impact() -> ShaderMaterial:
	return FIRE_V2_PARTICLE_MATERIAL


static func _smoke_material(source: Material) -> StandardMaterial3D:
	var material := source.duplicate() as StandardMaterial3D
	material.rim_enabled = true
	material.rim = RIM
	material.rim_tint = RIM_TINT
	material.rim_texture = SMOKE_RIM_TEXTURE
	material.proximity_fade_enabled = true
	material.proximity_fade_distance = PROXIMITY_FADE_DISTANCE
	return material


static func emitter_quad_mesh(size: Vector2 = EMITTER_QUAD_SIZE) -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = size
	mesh.material = material_for_emitter()
	return mesh


static func configure_gpu_emitter(
	particles: GPUParticles3D,
	material: Material = null,
	quad_size: Vector2 = EMITTER_QUAD_SIZE
) -> void:
	if particles == null:
		return
	var resolved := material if material != null else material_for_emitter()
	var mesh := particles.draw_pass_1
	if mesh is QuadMesh:
		var quad := mesh as QuadMesh
		if quad.material != resolved:
			quad.material = resolved
		if quad.size == Vector2.ONE:
			quad.size = quad_size
	elif mesh == null:
		var quad := QuadMesh.new()
		quad.size = quad_size
		quad.material = resolved
		particles.draw_pass_1 = quad


static func configure_gpu_burst(
	burst: GPUParticles3D,
	material: Material = null
) -> void:
	configure_gpu_emitter(burst, material)


static func configure_gpu_hover_dust(
	particles: GPUParticles3D,
	material: Material = null
) -> void:
	if particles == null:
		return
	particles.emitting = false
	particles.amount = HOVER_AMOUNT
	particles.amount_ratio = HOVER_CRUISE_RATIO
	particles.lifetime = HOVER_LIFETIME
	particles.fixed_fps = 60
	particles.explosiveness = 0.0
	particles.randomness = 1.0
	particles.visibility_aabb = DEFAULT_VISIBILITY_AABB
	particles.local_coords = false
	particles.process_material = _hover_dust_process_material()
	configure_gpu_emitter(particles, material)
	hover.apply_to(particles)


static func configure_glider_wake(wake: GPUParticles3D) -> void:
	# Leave one expanding cloud roughly every 70 cm at cruising speed.
	# World-space particles stay over the track when the rider turns.
	wake.emitting = false
	wake.local_coords = false
	wake.position.y = 0.12
	wake.amount = WAKE_AMOUNT
	wake.lifetime = WAKE_LIFETIME
	wake.fixed_fps = 60
	wake.randomness = 0.28
	wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var reach := GliderPhysics.BOOST_ABSOLUTE_MAX * WAKE_LIFETIME + 4.0
	wake.visibility_aabb = AABB(-Vector3.ONE * reach, Vector3.ONE * reach * 2.0)
	wake.process_material = _wake_process_material()
	configure_gpu_emitter(wake)
	glider_wake.apply_to(wake)
	wake.set_instance_shader_parameter(&"camera_clearance", 2.1)


static func configure_gpu_impact_dust(
	particles: GPUParticles3D,
	material: Material = null
) -> void:
	if particles == null:
		return
	particles.emitting = false
	particles.amount = 24
	particles.lifetime = 1.0
	particles.one_shot = true
	particles.explosiveness = 0.9
	particles.randomness = 0.55
	particles.visibility_aabb = DEFAULT_VISIBILITY_AABB
	particles.local_coords = false
	particles.process_material = _impact_dust_process_material()
	configure_gpu_emitter(particles, material)
	glider_landing.apply_to(particles)


static func create_missile_smoke_trail(
	parent: Node3D,
	material: StandardMaterial3D,
	particle_color: Color = ROCKET_TRAIL_COLOR,
	scale_mult: float = 1.0
) -> GPUParticles3D:
	var trail := GPUParticles3D.new()
	trail.name = "SmokeTrail"
	parent.add_child(trail)
	configure_gpu_missile_trail(trail, material, particle_color, scale_mult)
	return trail


static func create_debris_flame_trail(
	parent: Node3D,
	scale_mult: float = 1.0,
	particle_color: Color = DEBRIS_FLAME_COLOR
) -> GPUParticles3D:
	var trail := GPUParticles3D.new()
	trail.name = "FlameTrail"
	parent.add_child(trail)
	configure_gpu_debris_flame_trail(trail, particle_color, scale_mult)
	return trail


static func configure_gpu_missile_trail(
	particles: GPUParticles3D,
	material: StandardMaterial3D,
	particle_color: Color = ROCKET_TRAIL_COLOR,
	scale_mult: float = 1.0
) -> void:
	if particles == null:
		return
	var mult := maxf(scale_mult, 0.01)
	particles.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, MISSILE_TRAIL_NOZZLE_Z * mult))
	particles.emitting = false
	particles.amount = 72
	particles.lifetime = 0.48
	particles.explosiveness = 0.08
	particles.randomness = 0.65
	particles.visibility_aabb = AABB(Vector3(-3.0, -3.0, -3.0) * mult, Vector3(6.0, 6.0, 6.0) * mult)
	particles.local_coords = false
	# Only the immutable curves and gradients are shared. Each missile still
	# has its own simulation, emission clock and world-space trail.
	if particle_color == ROCKET_TRAIL_COLOR:
		if _rocket_process == null:
			_rocket_process = _missile_trail_process_material(ROCKET_TRAIL_COLOR)
		particles.process_material = _rocket_process
	else:
		particles.process_material = _missile_trail_process_material(particle_color)
	var resolved := material if material != null else material_for_rocket_trail()
	configure_gpu_emitter(particles, resolved, MISSILE_TRAIL_QUAD_SIZE * mult)


static func configure_gpu_debris_flame_trail(
	particles: GPUParticles3D,
	particle_color: Color = DEBRIS_FLAME_COLOR,
	scale_mult: float = 1.0
) -> void:
	if particles == null:
		return
	var mult := maxf(scale_mult, 0.01)
	particles.transform = Transform3D(Basis.IDENTITY, DEBRIS_FLAME_TRAIL_OFFSET * mult)
	particles.emitting = true
	particles.amount = DEBRIS_FLAME_AMOUNT
	particles.lifetime = DEBRIS_FLAME_LIFETIME
	particles.explosiveness = 0.1
	particles.randomness = 0.55
	particles.visibility_aabb = AABB(Vector3(-4.0, -4.0, -4.0) * mult, Vector3(8.0, 8.0, 8.0) * mult)
	particles.local_coords = false
	particles.process_material = _debris_flame_trail_process_material(particle_color)
	configure_gpu_emitter(
		particles,
		material_for_debris_flame_trail(),
		DEBRIS_FLAME_QUAD_SIZE * mult
	)


static func _hover_dust_process_material() -> ParticleProcessMaterial:
	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	proc.emission_box_extents = Vector3(0.425, 0.025, 0.85)
	proc.direction = Vector3(0.0, 1.0, 0.0)
	proc.spread = 75.0
	proc.gravity = Vector3(0.0, -1.2, 0.0)
	proc.initial_velocity_min = 0.6
	proc.initial_velocity_max = 1.8
	proc.angle_min = 90.0
	proc.angle_max = 360.0
	# The oldest puffs pass closest to the chase camera. Taper them as they
	# fade to avoid shading large, nearly invisible quads.
	proc.scale_min = 0.20
	proc.scale_max = 0.44
	var scale := Curve.new()
	scale.add_point(Vector2(0.0, 1.0))
	scale.add_point(Vector2(0.50, 1.0))
	scale.add_point(Vector2(1.0, 0.15))
	proc.scale_curve = _curve_texture(scale)
	proc.color = Color(1.0, 1.0, 1.0, 0.32)
	proc.color_ramp = _gradient_texture(_hover_dust_gradient())
	proc.particle_flag_align_y = true
	proc.particle_flag_rotate_y = true
	return proc


static func _wake_process_material() -> ParticleProcessMaterial:
	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	proc.emission_box_extents = Vector3(0.28, 0.04, 0.18)
	proc.direction = Vector3.UP
	proc.spread = 28.0
	proc.gravity = Vector3(0.0, -0.42, 0.0)
	proc.initial_velocity_min = 0.85
	proc.initial_velocity_max = 1.65
	proc.angle_max = 360.0
	proc.scale_min = 1.9
	proc.scale_max = 2.6
	var growth := Curve.new()
	growth.add_point(Vector2(0.0, 0.30))
	growth.add_point(Vector2(0.12, 0.58))
	growth.add_point(Vector2(0.55, 0.84))
	growth.add_point(Vector2(1.0, 1.0))
	proc.scale_curve = _curve_texture(growth)
	# Let the short spray show through before the suspended dust fills in.
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.09, 0.45, 1.0])
	fade.colors = PackedColorArray([
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.95),
		Color(1, 1, 1, 0.68), Color(1, 1, 1, 0.0),
	])
	proc.color_ramp = _gradient_texture(fade)
	return proc


static func _impact_dust_process_material() -> ParticleProcessMaterial:
	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	proc.emission_sphere_radius = 0.12
	proc.direction = Vector3(0.0, 1.0, 0.0)
	proc.spread = 55.0
	proc.initial_velocity_min = 2.0
	proc.initial_velocity_max = 5.5
	proc.gravity = Vector3(0.0, -6.0, 0.0)
	proc.scale_min = 0.35
	proc.scale_max = 0.65
	proc.scale_curve = _curve_texture(_impact_dust_scale_curve())
	proc.color = Color(1.0, 1.0, 1.0, 0.75)
	proc.color_ramp = _gradient_texture(_impact_dust_gradient())
	return proc


static func _missile_trail_process_material(particle_color: Color) -> ParticleProcessMaterial:
	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	proc.emission_sphere_radius = 0.05
	proc.direction = Vector3(0.0, 0.0, 1.0)
	proc.spread = 22.0
	proc.gravity = Vector3(0.0, 0.35, 0.0)
	proc.initial_velocity_min = 0.35
	proc.initial_velocity_max = 1.4
	proc.angle_min = -180.0
	proc.angle_max = 180.0
	proc.scale_min = 0.22
	proc.scale_max = 0.48
	proc.scale_curve = _curve_texture(_missile_trail_scale_curve())
	proc.color = particle_color
	proc.color_ramp = _gradient_texture(_missile_trail_color_ramp(particle_color))
	return proc


static func _debris_flame_trail_process_material(particle_color: Color) -> ParticleProcessMaterial:
	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	proc.emission_sphere_radius = 0.14
	proc.direction = Vector3(0.0, 1.0, 0.0)
	proc.spread = 34.0
	proc.gravity = Vector3(0.0, 0.55, 0.0)
	proc.initial_velocity_min = 0.55
	proc.initial_velocity_max = 2.0
	proc.angle_min = -180.0
	proc.angle_max = 180.0
	proc.scale_min = 0.38
	proc.scale_max = 0.78
	proc.scale_curve = _curve_texture(_debris_flame_trail_scale_curve())
	proc.color = particle_color
	proc.color_ramp = _gradient_texture(_debris_flame_trail_color_ramp(particle_color))
	return proc


static func _hover_dust_gradient() -> Gradient:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.108 / HOVER_LIFETIME, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.56),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	return gradient


static func _impact_dust_scale_curve() -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.55))
	curve.add_point(Vector2(0.25, 0.82))
	curve.add_point(Vector2(1.0, 1.0))
	return curve


static func _impact_dust_gradient() -> Gradient:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.2, 0.5, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.72),
		Color(1.0, 1.0, 1.0, 0.55),
		Color(1.0, 1.0, 1.0, 0.22),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	return gradient


static func _missile_trail_scale_curve() -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.35))
	curve.add_point(Vector2(0.35, 0.72))
	curve.add_point(Vector2(1.0, 0.95))
	return curve


static func _missile_trail_color_ramp(particle_color: Color) -> Gradient:
	var gradient := Gradient.new()
	var bright := Color(
		minf(particle_color.r * 1.35, 1.0),
		minf(particle_color.g * 1.2, 1.0),
		minf(particle_color.b * 1.15, 1.0),
		minf(particle_color.a * 1.12, 1.0)
	)
	var mid := Color(
		particle_color.r,
		particle_color.g,
		particle_color.b,
		particle_color.a * 0.68
	)
	var fade := Color(0.85, 0.82, 0.78, 0.0)
	gradient.offsets = PackedFloat32Array([0.0, 0.18, 0.55, 1.0])
	gradient.colors = PackedColorArray([bright, mid, fade, fade])
	return gradient


static func _debris_flame_trail_scale_curve() -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.45))
	curve.add_point(Vector2(0.28, 0.82))
	curve.add_point(Vector2(1.0, 1.0))
	return curve


static func _debris_flame_trail_color_ramp(particle_color: Color) -> Gradient:
	var gradient := Gradient.new()
	var bright := Color(
		particle_color.r * 1.35,
		particle_color.g * 1.22,
		particle_color.b * 1.12,
		particle_color.a
	)
	var mid := Color(
		particle_color.r * 0.95,
		particle_color.g * 0.78,
		particle_color.b * 0.5,
		particle_color.a * 0.78
	)
	var fade := Color(
		particle_color.r * 0.45,
		particle_color.g * 0.22,
		particle_color.b * 0.08,
		0.0
	)
	gradient.offsets = PackedFloat32Array([0.0, 0.22, 0.62, 1.0])
	gradient.colors = PackedColorArray([bright, mid, fade, fade])
	return gradient


static func _gradient_texture(gradient: Gradient) -> GradientTexture1D:
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


static func _curve_texture(curve: Curve) -> CurveTexture:
	var texture := CurveTexture.new()
	texture.curve = curve
	return texture
