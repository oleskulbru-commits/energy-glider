extends MultiMeshInstance3D

## A single recycled strip of world-space stamps. Each remembers whether
## the board was over liquid or powder when it passed this point.
const CAPACITY := 128
const LIFETIME := 2.2
const WIDTH_M := 4.6
var _clock := 0.0
var _last := Vector3.INF
var _last_time := 0.0
var _last_stamp := -LIFETIME
var _index := 0
var _material := ShaderMaterial.new()


func _init(density: float) -> void:
	name = "SurfaceWake"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var strip := PlaneMesh.new()
	strip.size = Vector2.ONE
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = strip
	batch.instance_count = CAPACITY
	batch.visible_instance_count = 0
	multimesh = batch
	_material.shader = preload("res://shaders/test/salt_wake.gdshader")
	_material.set_shader_parameter(&"weathering", WindStreaks.SAND_NOISE)
	_material.set_shader_parameter(&"density", density)
	material_override = _material


func clear() -> void:
	_last = Vector3.INF
	_index = 0
	multimesh.visible_instance_count = 0


func update_track(delta: float, contact: Vector3, brine: float, scour: float) -> void:
	_clock += delta
	if multimesh.visible_instance_count > 0:
		if _clock - _last_stamp > LIFETIME:
			clear()
		else:
			_material.set_shader_parameter(&"seconds", _clock)
	if maxf(brine, scour) < 0.025:
		_last = Vector3.INF
		return
	if not _last.is_finite() or _last.distance_squared_to(contact) > 16.0:
		_last = contact
		_last_time = _clock
		return
	var path := contact - _last
	var length_m := path.length()
	if length_m < 0.92:
		return
	var axis := path / length_m
	var side := Vector3.UP.cross(axis).normalized()
	var frame := Basis(side * WIDTH_M, axis.cross(side), axis * (length_m + 0.028))
	var center := 0.5 * (contact + _last) + Vector3.UP * 0.027
	multimesh.set_instance_transform(_index, Transform3D(frame, center))
	multimesh.set_instance_custom_data(_index, Color(_clock, brine, scour, _clock - _last_time))
	multimesh.visible_instance_count = maxi(_index + 1, multimesh.visible_instance_count)
	_material.set_shader_parameter(&"seconds", _clock)
	_index = (_index + 1) % CAPACITY
	_last_stamp = _clock
	_last_time = _clock
	_last = contact

