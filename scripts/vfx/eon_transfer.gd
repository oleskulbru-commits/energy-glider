extends MultiMeshInstance3D

## A single set of paths drives the flowing light and the glints at its tips.
## The heart and its fused sand stay at the strike site during extraction.
const FLIGHT := 0.32
const FLIGHT_DISTANCE := 9.0
const TRAILS_END := 0.61
const DURATION := 1.02
const RELEASE_SEC := 0.19
const RIBBON := preload("res://assets/vfx/shaders/eon_ribbon.gdshader")
const SPARKS := preload("res://assets/vfx/shaders/eon_sparks.gdshader")

static var _ribbons: MultiMesh
static var _glints: MultiMesh
static var _single: MultiMesh
static var _few_glints: MultiMesh

var _sparks := MultiMeshInstance3D.new()
var _heart: MeshInstance3D
var _origin: Vector3
var _start: Vector3
var _side: Vector3
var _age := 0.0


static func _batch(mesh: PrimitiveMesh, count: int) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = count
	for i in count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	return batch


func start(origin: Vector3, heart: MeshInstance3D = null) -> void:
	name = "EonTransfer"
	position.y = 0.78
	_origin = origin
	_start = global_position
	_side = (_start - origin).cross(Vector3.UP).normalized()
	if _side.is_zero_approx():
		_side = Vector3.RIGHT
	if get_parent() is GliderPlayer:
		get_parent().run_ended.connect(queue_free)
	_heart = heart
	if _heart:
		_heart.visibility_parent = NodePath()
		_heart.top_level = true
		_heart.reparent(self)
	if not _ribbons:
		var strip := PlaneMesh.new()
		strip.subdivide_width = 35
		strip.material = ShaderMaterial.new()
		strip.material.shader = RIBBON
		var quad := QuadMesh.new()
		quad.material = ShaderMaterial.new()
		quad.material.shader = SPARKS
		_ribbons = _batch(strip, 3)
		_single = _batch(strip, 1)
		_glints = _batch(quad, 55)
		_few_glints = _batch(quad, 17)
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	multimesh = _single if reduced else _ribbons
	_sparks.multimesh = _few_glints if reduced else _glints
	add_child(_sparks)
	for layer: MultiMeshInstance3D in [self, _sparks]:
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		layer.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		layer.set_instance_shader_parameter(&"reduced", reduced)
		# The path spans the pickup and the moving pilot, even during a jump.
		layer.extra_cull_margin = _start.distance_to(_origin) + 4.0
	_process(0.0)


func _process(delta: float) -> void:
	_age += delta
	if _age >= DURATION:
		queue_free()
		return
	if _age < TRAILS_END:
		# Boosting can carry the camera past the heart before the trails arrive.
		var travel_time := _start.distance_to(global_position) * FLIGHT / FLIGHT_DISTANCE
		_age = maxf(_age, minf(travel_time, TRAILS_END))
		var source := to_local(_origin)
		var side := global_basis.inverse() * _side
		set_instance_shader_parameter(&"source", source)
		set_instance_shader_parameter(&"side", side)
		_sparks.set_instance_shader_parameter(&"source", source)
		_sparks.set_instance_shader_parameter(&"side", side)
	if _heart:
		if _age >= RELEASE_SEC:
			_heart.queue_free()
			_heart = null
		else:
			_heart.set_instance_shader_parameter(&"harvest", _age / RELEASE_SEC)
	set_instance_shader_parameter(&"seconds", _age)
	_sparks.set_instance_shader_parameter(&"seconds", _age)
