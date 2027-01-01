extends MultiMeshInstance3D

## An expanding ring of dust. Each puff follows the height of the dune
## at the centre, halfway out and at the outer edge of the wave.
const WAVE := preload("res://shaders/rocket_sand_wave.gdshader")
const NOISE := preload("res://assets/materials/vfx/sand_noise.tres")
const IMPACT_RADIUS := 6.2
const IMPACT_SEC := 0.88
const LAUNCH_SEC := 0.52
const SPOKES := 32
const OUTER_BATCH := 8
# rocket_sand_wave.gdshader uses the outer height when the cubic radius
# reaches 0.5, at t = 1 - cbrt(0.5). Finish early even on a long frame.
const OUTER_DEADLINE := 0.20
static var _quad: QuadMesh
var profile := SandParticleVfx.rocket_wave
var _duration := IMPACT_SEC
var _terrain: TerrainManager
var _center: Vector3
var _spokes := PackedColorArray()
var _next_outer := SPOKES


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
	_spokes.resize(SPOKES)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED


func play(ground: Vector3, terrain: TerrainManager, radius: float, phase: float,
		strength: float, launch := false, surface_normal := Vector3.ZERO) -> void:
	global_position = ground
	_duration = LAUNCH_SEC if launch else IMPACT_SEC
	set_instance_shader_parameter(&"launch", launch)
	set_instance_shader_parameter(&"strength", strength)
	profile.apply_to(self)
	# The first half of the ring needs only the midpoint. Keep the original
	# world-space offsets even if the effect is parented to the moving board.
	# A small takeoff ring can use the contact plane for both heights.
	# Larger waves still sample the terrain along each spoke.
	var planar := surface_normal.y > 0.0
	var slope := -Vector2(surface_normal.x, surface_normal.z) / surface_normal.y if planar else Vector2.ZERO
	_terrain = null if planar else terrain
	_center = ground
	_next_outer = SPOKES if planar else 0
	for i in SPOKES:
		var angle := TAU * float(i) / SPOKES + phase
		var offset := Vector2(cos(angle), sin(angle)) * radius * (1.0 + 0.06 * sin(angle * 5.0))
		if planar:
			var rise := slope.dot(offset)
			_spokes[i] = Color(offset.x, offset.y, rise * 0.5, rise)
		else:
			var mid := terrain.sample_height(ground.x + offset.x * 0.5, ground.z + offset.y * 0.5)
			_spokes[i] = Color(offset.x, offset.y, mid - ground.y, mid - ground.y)
		multimesh.set_instance_custom_data(i, _spokes[i])
	reset_physics_interpolation()
	set_age(0.0)


func set_age(seconds: float) -> void:
	set_instance_shader_parameter(&"seconds", seconds)
	visible = seconds < _duration
	if _next_outer == SPOKES or seconds <= 0.0:
		return
	if not visible or not is_instance_valid(_terrain) or _terrain.is_queued_for_deletion():
		_next_outer = SPOKES
		_terrain = null
		return
	var stop := SPOKES if seconds >= _duration * OUTER_DEADLINE else mini(_next_outer + OUTER_BATCH, SPOKES)
	for i in range(_next_outer, stop):
		var spoke := _spokes[i]
		spoke.a = _terrain.sample_height(_center.x + spoke.r, _center.z + spoke.g) - _center.y
		multimesh.set_instance_custom_data(i, spoke)
	_next_outer = stop
	if stop == SPOKES:
		_terrain = null
