extends Node3D

## A moving, visual-only extension of the playable height field. A strip is
## one campaign column wide (so it never straddles a biome) and four tiles
## across. All three playable grid resolutions contain this 16 m lattice.
const SIZE := ChunkBuilder.CHUNK_SIZE
const STEP := 16
const TILES := 4
const COLS := int(SIZE) / STEP + 1
const ROWS := int(SIZE) * TILES / STEP + 1
const WORKERS := 2
const DUNES := 5
const BADLANDS := 7

static var _indices := ChunkBuilder._build_indices(COLS, ROWS)

var _radius: int
var _field: Callable
var _surface: ShaderMaterial
var _column_allowed: Callable
var _paint: Callable
var _configure: Callable
var _center := Vector2i.MAX
var _strips: Dictionary[Vector2i, MeshInstance3D] = {}
var _jobs: Dictionary[Vector2i, int] = {}
var _queue: Array[Vector2i] = []
var _window := Rect2i()


func _init(radius: int, field: Callable, surface: ShaderMaterial, column_allowed: Callable,
		configure := Callable(), paint := Callable()) -> void:
	name = "TerrainSkyline"
	_radius = radius
	_field = field
	_surface = surface
	_column_allowed = column_allowed
	_configure = configure
	_paint = paint
	_surface.set_shader_parameter(&"skyline_enabled", true)


func follow(track: Vector3) -> void:
	var center := Vector2i(floori(track.x / SIZE), floori(track.z / SIZE))
	if center != _center:
		_center = center
		_slide()
	# A teleport can invalidate the whole queue. Never submit a long backlog
	# of survey work ahead of playable terrain or its collision jobs.
	while _jobs.size() < WORKERS and not _queue.is_empty():
		var key: Vector2i = _queue.pop_back()
		_jobs[key] = WorkerThreadPool.add_task(_build.bind(key))


func _slide() -> void:
	var first := floori(float(_center.y - _radius) / TILES)
	var last := floori(float(_center.y + _radius) / TILES)
	_window = Rect2i(_center.x - _radius, first, 2 * _radius + 1, last - first + 1)
	for key in _strips.keys():
		if not _in_range(key):
			_strips[key].queue_free()
			_strips.erase(key)
	_queue.clear()
	for x in range(_window.position.x, _window.end.x):
		if _column_allowed.is_valid() and not _column_allowed.call(x):
			continue
		for z in range(first, last + 1):
			var key := Vector2i(x, z)
			if _in_range(key) and not _strips.has(key) and not _jobs.has(key):
				_queue.append(key)
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distance(a) > _distance(b))


func _distance(key: Vector2i) -> int:
	var dz := _center.y - clampi(_center.y, key.y * TILES, key.y * TILES + TILES - 1)
	# Closest edges of the strip and the rider's entire current tile.
	return Vector2i(maxi(0, absi(key.x - _center.x) - 1), maxi(0, absi(dz) - 1)).length_squared()


func _in_range(key: Vector2i) -> bool:
	return _window.has_point(key) and _distance(key) < _radius * _radius


func _build(key: Vector2i) -> void:
	var field: DuneHeight = _field.call()
	# A one-sample border makes normals agree at both ends of every strip.
	# Reuse those heights for the interior instead of resampling four times.
	const STRIDE := COLS + 2
	var heights := PackedFloat32Array()
	heights.resize(STRIDE * (ROWS + 2))
	var origin := Vector2(key.x, key.y * TILES) * SIZE
	for col in range(-1, COLS + 1):
		var x := origin.x + col * STEP
		for row in range(-1, ROWS + 1):
			heights[(row + 1) * STRIDE + col + 1] = field.sample_height(x, origin.y + row * STEP)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	vertices.resize(ROWS * COLS)
	normals.resize(vertices.size())
	if _paint.is_valid():
		colors.resize(vertices.size())
	for col in COLS:
		var x := origin.x + col * STEP
		for row in ROWS:
			var i := row * COLS + col
			var h := (row + 1) * STRIDE + col + 1
			vertices[i] = Vector3(x, heights[h], origin.y + row * STEP)
			normals[i] = Vector3(heights[h - 1] - heights[h + 1], 2.0 * STEP,
					heights[h - STRIDE] - heights[h + STRIDE]).normalized()
			if not colors.is_empty():
				colors[i] = _paint.call(field, vertices[i])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = _indices
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	_finish.call_deferred(key, arrays)


func _finish(key: Vector2i, arrays: Array) -> void:
	if not _jobs.has(key):
		return
	WorkerThreadPool.wait_for_task_completion(_jobs[key])
	_jobs.erase(key)
	if not _in_range(key):
		return
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var strip := MeshInstance3D.new()
	strip.mesh = mesh
	strip.material_override = _surface
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	strip.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	strip.set_instance_shader_parameter(&"skyline_patch", true)
	if _configure.is_valid():
		_configure.call(strip, key.x)
	add_child(strip)
	_strips[key] = strip


func settled() -> bool:
	return _center != Vector2i.MAX and _jobs.is_empty() and _queue.is_empty()


func _exit_tree() -> void:
	for job in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(job)
	_jobs.clear()
