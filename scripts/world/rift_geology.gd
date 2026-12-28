extends Node3D

## Each tear has its own culling bounds and eruption window.
const DUST := preload("res://shaders/rift_eruption.gdshader")
const ROCK := preload("res://shaders/rift_ejecta.gdshader")
class Burst:
	var bounds: AABB
	var start := INF
	var end := 0.0
	var dust: MultiMeshInstance3D
	var rocks: MultiMeshInstance3D
	var count: int

var _bursts: Array[Burst] = []
var _quad := QuadMesh.new()
var _chips := _sandstone()
var _points := PackedVector3Array()
var _launches := PackedColorArray()
var _dust := ShaderMaterial.new()
var _rock := ShaderMaterial.new()
var _age := 0.0
var _end := 0.0
var _entry := Vector2.INF
var _exit := Vector2.INF


func _ready() -> void:
	_dust.shader = DUST
	_rock.shader = ROCK


func prepare(tear: Node3D) -> void:
	var first := _points.size()
	tear.schedule_eruptions(self)
	if first == _points.size():
		return
	var burst := Burst.new()
	burst.bounds = AABB(_points[first], Vector3.ZERO)
	burst.count = _points.size() - first
	for i in range(first, _points.size()):
		burst.bounds = burst.bounds.expand(_points[i])
		burst.start = minf(burst.start, _launches[i].r)
		burst.end = maxf(burst.end, _launches[i].r + 3.5)
	burst.dust = _batch(_quad, _dust, 9, burst.bounds.grow(26.0), first)
	burst.rocks = _batch(_chips, _rock, 3, burst.bounds.grow(32.0), first)
	_bursts.append(burst)


func _on_runway(pos: Vector3) -> bool:
	var point := Vector2(-pos.x, pos.z)
	return point.distance_squared_to(Geometry2D.get_closest_point_to_segment(point, _entry, _exit)) <= 16.0


func protect_entry(entry: Vector2, exit: Vector2) -> void:
	_entry = entry
	_exit = exit
	# Most batches already exist at trigger time. Age out just the affected
	# instances without rebuilding their multimeshes.
	var first := 0
	for burst in _bursts:
		for i in burst.count:
			if not _on_runway(_points[first + i]):
				continue
			_launches[first + i].r = -10.0
			for part in [burst.dust, burst.rocks]:
				var batch: MultiMesh = part.multimesh
				for index in range(i, batch.instance_count, burst.count):
					batch.set_instance_custom_data(index, Color(-10.0, 0.0, 0.0, 0.0))
		first += burst.count


func emit_at(pos: Vector3, normal: Vector2, delay: float, size: float) -> void:
	if _entry != Vector2.INF and _on_runway(pos):
		return
	_points.append(pos)
	_launches.append(Color(delay, normal.x, normal.y, size))
	_end = maxf(_end, delay + 4.0)


func launch(sound: Node) -> void:
	if _points.is_empty():
		queue_free()
		return
	var bounds := AABB(_points[0], Vector3.ZERO)
	for p in _points:
		bounds = bounds.expand(p)
	set_process(true)
	_process(0.0)
	# Falling rubble outlasts the transient eruption meshes.
	sound.add_wave(_points, _launches, bounds)
	_points.clear()
	_launches.clear()


func _batch(shape: Mesh, material: ShaderMaterial, count: int, bounds: AABB, first: int) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = shape
	var sites := _points.size() - first
	batch.instance_count = count * sites
	batch.custom_aabb = bounds
	# Layer-major order lets us drop the smallest particles with one count change.
	for i in sites:
		var pose := Transform3D(Basis.IDENTITY, _points[first + i])
		var data := _launches[first + i]
		for j in count:
			data.a = _launches[first + i].a + 2.0 * j
			batch.set_instance_transform(j * sites + i, pose)
			batch.set_instance_custom_data(j * sites + i, data)
	var part := MultiMeshInstance3D.new()
	part.hide()
	part.multimesh = batch
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part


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
	var camera := get_viewport().get_camera_3d()
	var eye := camera.global_position if camera else Vector3.ZERO
	for burst in _bursts:
		if _age < burst.start or _age >= burst.end:
			burst.dust.hide()
			burst.rocks.hide()
			continue
		var dist := eye.distance_to(eye.clamp(burst.bounds.position, burst.bounds.end))
		var dust := 9 if dist < 160.0 else (3 if dist < 340.0 else (1 if dist < 750.0 else 0))
		var rocks := 3 if dist < 180.0 else (1 if dist < 360.0 else 0)
		_show_layers(burst.dust, dust * burst.count)
		_show_layers(burst.rocks, rocks * burst.count)
	_dust.set_shader_parameter("elapsed", _age)
	_rock.set_shader_parameter("elapsed", _age)
	if _age >= _end:
		queue_free()


func _show_layers(part: MultiMeshInstance3D, count: int) -> void:
	part.visible = count > 0
	if count > 0 and part.multimesh.visible_instance_count != count:
		part.multimesh.visible_instance_count = count
