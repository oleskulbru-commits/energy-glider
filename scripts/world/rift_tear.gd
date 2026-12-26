extends Node3D

## One independent tear. Local rows can run in either direction along either
## terrain axis. Every outer edge stays on the original chunk grid.
const STEP := 4
const TRAIL := 28.0
const LAYERS := [0.0, 0.45, 1.4, 3.8, 7.0, 12.0, 19.0, 29.0, 43.0]

var _area: Rect2i
var _origin: Vector2
var _along: Vector2
var _across: Vector2
var _length: int
var _span: int
var _stride: int
var _speed: float
var _front: float
var _source := 0
var _height := PackedFloat32Array()
var _normals := PackedVector3Array()
var _centres := PackedFloat32Array()
var _widths := PackedVector2Array()
var _surface := ArrayMesh.new()
var _cliffs := ArrayMesh.new()
var _sand := PackedVector3Array()
var _stone := PackedVector3Array()


func prepare(area: Rect2i, terrain: TerrainManager, rock: Material, rng: RandomNumberGenerator,
		across_route: bool, reverse: bool, delay: float, flank: int) -> void:
	_area = area
	_length = area.size.y if across_route else area.size.x
	_span = area.size.x if across_route else area.size.y
	_stride = 2 * (_span / STEP + 1)
	_speed = rng.randf_range(65.0, 112.0)
	_front = -delay * _speed
	_along = Vector2.DOWN if across_route else Vector2.RIGHT
	if reverse:
		_along = -_along
	_across = Vector2(-_along.y, _along.x)
	_origin = Vector2(area.get_center()) - (_along * _length + _across * _span) * 0.5
	for x in range(area.position.x, area.end.x + 1, STEP):
		for z in range(area.position.y, area.end.y + 1, STEP):
			_height.append(terrain.sample_height(-x, z))
			_normals.append(terrain.sample_normal(-x, z))

	var from := rng.randf_range(0.16, 0.84) * _span
	var to := _span - from + rng.randf_range(-12.0, 12.0)
	if flank != 0:
		from = 21.0 if flank > 0 else _span - 21.0
		to = rng.randf_range(0.32, 0.68) * _span
	var phase := rng.randf_range(0.0, TAU)
	var radius := rng.randf_range(4.5, 9.0)
	var jitter := 0.0
	for i in _length + 1:
		jitter = jitter * 0.67 + rng.randf_range(-1.25, 1.25)
		var bend := sin(phase + i * 0.071) * 7.0 + sin(i * 0.23) * 1.7
		var centre := lerpf(from, to, float(i) / _length) + bend + jitter
		centre = clampf(centre, 14.0, _span - 14.0)
		_centres.append(snappedf(centre, STEP) if i == 0 or i == _length else centre)
		var taper := smoothstep(0.0, 13.0, mini(i, _length - i))
		var width := taper * radius * (1.0 + 0.17 * sin(phase + i * 0.13))
		_widths.append(Vector2(rng.randf_range(0.84, 1.16), rng.randf_range(0.84, 1.16)) * width)
	_sand.resize((_length + 1) * _stride)
	_stone.resize((_length + 1) * LAYERS.size() * 2)
	_write_rows(0, _length)
	_build_mesh(_surface, _sand, _stride, terrain.sand_material, true)
	_build_mesh(_cliffs, _stone, LAYERS.size() * 2, rock, false)


func start_ahead(rider: Vector3, velocity: Vector3, offset: float) -> void:
	# Start the first transverse crack near the projected line, then let it
	# spread independently. Avoid the tapered ends of the preview mesh.
	var best := INF
	for i in range(13, _length - 12):
		var point := _origin + _along * i + _across * _centres[i]
		var seconds := (-point.x - rider.x) / velocity.x
		var error := absf(point.y - (rider.z + velocity.z * seconds + offset))
		if error < best:
			best = error
			_source = i


func start_beside(rider: Vector3) -> void:
	# The two flanking tears run west. Split outward from the rider's row.
	_source = clampi(roundi(-rider.x - _origin.x), 0, _length)


func advance(delta: float) -> bool:
	var finish := maxi(_source, _length - _source) + TRAIL
	if _front >= finish:
		return true
	var first := maxi(0, floori(_front - TRAIL)) if _source == 0 else 0
	_front += _speed * delta
	if _front <= 0.0:
		return false
	var last := mini(_length, _source + ceili(_front))
	_write_rows(first, last)
	_upload(_surface, _sand, _stride, first, last)
	_upload(_cliffs, _stone, LAYERS.size() * 2, first, last)
	return _front >= finish


func _ground(point: Vector2) -> float:
	var grid := (point - Vector2(_area.position)) / STEP
	var stride := _area.size.y / STEP + 1
	var col := mini(floori(grid.x), _area.size.x / STEP - 1)
	var row := mini(floori(grid.y), stride - 2)
	var dx := grid.x - col
	var dz := grid.y - row
	var a := col * stride + row
	var b := a + stride
	if dx > dz:
		return _height[a] * (1.0 - dx) + _height[b] * (dx - dz) + _height[b + 1] * dz
	return _height[a] * (1.0 - dz) + _height[a + 1] * (dz - dx) + _height[b + 1] * dx


func _write_rows(first: int, last: int) -> void:
	for i in range(first, last + 1):
		var age := _front - absi(i - _source)
		var spread := 0.16 * smoothstep(0.0, 4.0, age) + 0.84 * smoothstep(1.0, TRAIL, age)
		var start := _origin + _along * i
		for bank in 2:
			var side := bank * 2 - 1
			var rim := _centres[i] + side * spread * _widths[i][bank]
			var lip := _ground(start + _across * rim)
			for j in _stride / 2:
				var v := minf(j * STEP, rim) if bank == 0 else maxf(j * STEP, rim)
				var pos := start + _across * v
				_sand[i * _stride + bank * (_stride / 2) + j] = Vector3(-pos.x, _ground(pos), pos.y)
			for j in LAYERS.size():
				var depth: float = LAYERS[j]
				var recess := minf(1.0, depth) * (0.55 * sin(i * 0.7 + j) + 0.35 * sin(i * 1.71 - j))
				var index := i * LAYERS.size() * 2 + (j if bank == 0 else 2 * LAYERS.size() - 1 - j)
				var pos := start + _across * (rim + side * spread * recess)
				_stone[index] = Vector3(-pos.x, lip - depth, pos.y)


func _build_mesh(mesh: ArrayMesh, points: PackedVector3Array, stride: int, material: Material, top: bool) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var indices := PackedInt32Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	for i in points.size():
		var j := i % stride
		if top:
			var grid := Vector2(-points[i].x - _area.position.x, points[i].z - _area.position.y) / STEP
			var pitch := _area.size.y / STEP + 1
			var x := mini(floori(grid.x), _area.size.x / STEP - 1)
			var z := mini(floori(grid.y), pitch - 2)
			var a := x * pitch + z
			var b := a + pitch
			var left := _normals[a].lerp(_normals[a + 1], grid.y - z)
			var right := _normals[b].lerp(_normals[b + 1], grid.y - z)
			normals.append(left.lerp(right, grid.x - x).normalized())
		else:
			uv.append(Vector2(float(i / stride), LAYERS[mini(j, stride - 1 - j)]))
		if i + stride >= points.size() or j == stride - 1 or (top and j == stride / 2 - 1):
			continue
		indices.append_array(PackedInt32Array([i, i + 1, i + stride, i + stride, i + 1, i + stride + 1]))
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = indices
	if top:
		arrays[Mesh.ARRAY_NORMAL] = normals
	else:
		arrays[Mesh.ARRAY_TEX_UV] = uv
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	mesh.custom_aabb = mesh.get_aabb().grow(16.0)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.layers |= TerrainManager.GROUND_LIGHT_MASK
	add_child(part)


func _upload(mesh: ArrayMesh, points: PackedVector3Array, stride: int, first: int, last: int) -> void:
	var offset := first * stride
	mesh.surface_update_vertex_region(0, offset * 12, points.slice(offset, (last + 1) * stride).to_byte_array())

