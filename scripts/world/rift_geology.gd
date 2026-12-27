extends Node3D

## Two batched draws for the whole event. Emission times are in game seconds.
const DUST := preload("res://shaders/rift_eruption.gdshader")
const ROCK := preload("res://shaders/rift_ejecta.gdshader")
var _points := PackedVector3Array()
var _launches := PackedColorArray()
var _dust := ShaderMaterial.new()
var _rock := ShaderMaterial.new()
var _age := 0.0
var _end := 0.0


func emit_at(pos: Vector3, normal: Vector2, delay: float, size: float) -> void:
	_points.append(pos)
	_launches.append(Color(delay, normal.x, normal.y, size))
	_end = maxf(_end, delay + 4.0)


func launch() -> void:
	if _points.is_empty():
		queue_free()
		return
	var bounds := AABB(_points[0], Vector3.ZERO)
	for p in _points:
		bounds = bounds.expand(p)
	_dust.shader = DUST
	_rock.shader = ROCK
	_batch(QuadMesh.new(), _dust, 9, bounds.grow(40.0))
	_batch(_sandstone(), _rock, 3, bounds.grow(40.0))
	# Falling rubble outlasts the transient eruption meshes.
	var sound := preload("res://scripts/world/rift_sound.gd").new()
	get_parent().add_child(sound)
	sound.start(_points, _launches, bounds)
	_points.clear()
	_launches.clear()


func _batch(shape: Mesh, material: ShaderMaterial, count: int, bounds: AABB) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = shape
	batch.instance_count = count * _points.size()
	batch.custom_aabb = bounds
	for i in _points.size():
		var pose := Transform3D(Basis.IDENTITY, _points[i])
		for j in count:
			batch.set_instance_transform(i * count + j, pose)
			batch.set_instance_custom_data(i * count + j, _launches[i])
	var part := MultiMeshInstance3D.new()
	part.multimesh = batch
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)


func _sandstone() -> ArrayMesh:
	# Uneven, flat-shaded chips with a broken upper face.
	var points := PackedVector3Array([
		Vector3(-0.7, -0.4, -0.4), Vector3(0.6, -0.3, -0.6),
		Vector3(0.8, -0.4, 0.3), Vector3(-0.5, -0.3, 0.6),
		Vector3(-0.4, 0.5, -0.2), Vector3(0.5, 0.2, -0.4),
		Vector3(0.45, 0.24, 0.38), Vector3(-0.6, 0.36, 0.3)])
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	for i in [0,3,2, 0,2,1, 4,5,6, 4,6,7, 0,1,5, 0,5,4,
			1,2,6, 1,6,5, 2,3,7, 2,7,6, 3,0,4, 3,4,7]:
		surface.add_vertex(points[i])
	surface.generate_normals()
	return surface.commit()


func _process(delta: float) -> void:
	_age += delta
	_dust.set_shader_parameter("elapsed", _age)
	_rock.set_shader_parameter("elapsed", _age)
	if _age >= _end:
		queue_free()
