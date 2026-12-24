extends MultiMeshInstance3D

## An expanding ring of dust. Each puff follows the height of the dune
## at the centre, halfway out and at the outer edge of the wave.
const WAVE := preload("res://shaders/rocket_sand_wave.gdshader")
const NOISE := preload("res://assets/materials/vfx/sand_noise.tres")
const IMPACT_RADIUS := 6.2
const IMPACT_SEC := 0.88
const LAUNCH_SEC := 0.52
const SPOKES := 32
static var _quad: QuadMesh
var _duration := IMPACT_SEC


func _init() -> void:
	if not _quad:
		var material := ShaderMaterial.new()
		material.shader = WAVE
		material.render_priority = 1
		material.set_shader_parameter(&"sand_noise", NOISE)
		_quad = QuadMesh.new()
		_quad.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = _quad
	batch.instance_count = SPOKES
	batch.custom_aabb = AABB(-Vector3.ONE * 10.0, Vector3.ONE * 20.0)
	for i in SPOKES:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	multimesh = batch
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED


func play(ground: Vector3, terrain: TerrainManager, radius: float, phase: float,
		strength: float, launch := false) -> void:
	global_position = ground
	_duration = LAUNCH_SEC if launch else IMPACT_SEC
	set_instance_shader_parameter(&"launch", launch)
	set_instance_shader_parameter(&"strength", strength)
	SandParticleVfx.rocket_wave.apply_to(self)
	# Sample only at impact. The shader interpolates heights as the wave travels.
	for i in SPOKES:
		var angle := TAU * float(i) / SPOKES + phase
		var offset := Vector2(cos(angle), sin(angle)) * radius * (1.0 + 0.06 * sin(angle * 5.0))
		var mid := terrain.sample_height(ground.x + offset.x * 0.5, ground.z + offset.y * 0.5)
		var end := terrain.sample_height(ground.x + offset.x, ground.z + offset.y)
		multimesh.set_instance_custom_data(i, Color(offset.x, offset.y, mid - ground.y, end - ground.y))
	reset_physics_interpolation()
	set_age(0.0)


func set_age(seconds: float) -> void:
	set_instance_shader_parameter(&"seconds", seconds)
	visible = seconds < _duration
