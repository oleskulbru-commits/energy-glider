extends RefCounted

const FloorField := preload("res://scripts/test/fractured_wasteland_height.gd")

## Only the thin strip where a full-depth cut meets dry sand. Both sides
## of a split edge must share the exact same rim, even at a sharp turn.
var _points: PackedVector3Array
var _normals: PackedVector3Array
var _uv: PackedVector2Array
var _paint: PackedColorArray
var _tri: PackedInt32Array
var _corners: Dictionary[int, Vector2i] = {}
var _walls: Dictionary[int, Vector2i] = {}
var _tops: Dictionary[int, bool] = {}
var _splits: Dictionary[Vector2i, int] = {}


func weather(arrays: Array, width: int) -> void:
	_paint = arrays[Mesh.ARRAY_COLOR]
	_tri = arrays[Mesh.ARRAY_INDEX]
	# ChunkBuilder splits each square TR to BL. Skip unbroken squares,
	# including the deep floor and the interiors of the combat shelves.
	var row := (width - 1) * 6
	for z in width - 1:
		for x in width - 1:
			var i := z * width + x
			var a := _paint[i].b
			var b := _paint[i + 1].b
			var c := _paint[i + width].b
			var d := _paint[i + width + 1].b
			if a == b and b == c and c == d:
				continue
			var t := z * row + x * 6
			if a + b + c == 1.0:
				if a == 1.0:
					_rim(t, 0, t + 3)
				elif b == 1.0 and x > 0:
					_rim(t, 1, t - 3)
				elif c == 1.0 and z > 0:
					_rim(t, 2, t - row + 3)
			if b + d + c == 1.0:
				if d == 1.0:
					_rim(t + 3, 1, t)
				elif b == 1.0 and z < width - 2:
					_rim(t + 3, 0, t + row)
				elif c == 1.0 and x < width - 2:
					_rim(t + 3, 2, t + 6)
	if _walls.is_empty():
		return
	_points = arrays[Mesh.ARRAY_VERTEX]
	_normals = arrays[Mesh.ARRAY_NORMAL]
	_uv = arrays[Mesh.ARRAY_TEX_UV]
	var step := ChunkBuilder.CHUNK_SIZE / float(width - 1)
	var original := _points.duplicate()
	for i in _corners:
		# Pin the perimeter. The neighbouring worker can have another LOD.
		if i % width in [0, width - 1] or i < width or i >= width * (width - 1):
			continue
		var pair := _corners[i]
		if pair.x < 0 or pair.y < 0:
			continue
		var bend := (original[pair.x] + original[pair.y]) * 0.5 - original[i]
		bend.y = 0.0
		_points[i] += (bend * 0.48).limit_length(step * 0.225)
		_points[i].y -= 0.035 + 0.105 * _chip(original[i])
		_paint[i].a = 0.0
	for wall in _walls:
		var edge := _walls[wall]
		var a := edge.x
		var b := edge.y
		var deep := _tri[wall] + _tri[wall + 1] + _tri[wall + 2] - a - b
		var along := _points[b] - _points[a]
		var side := Vector3(along.z, 0.0, -along.x).normalized()
		var first := _points.size()
		for f in [0.33, 0.67]:
			var p := _points[a].lerp(_points[b], f)
			var grit := _chip(p)
			p += side * (grit - 0.5) * (step * 0.103)
			p.y -= 0.028 + grit * 0.13
			_points.append(p)
			_normals.append(_normals[a].lerp(_normals[b], f).normalized())
			_uv.append(_uv[a].lerp(_uv[b], f))
			_paint.append(Color(lerpf(_paint[a].r, _paint[b].r, f), 0.0, 0.0, 0.0))
		_splits[Vector2i(b, a)] = first
		_tri[wall] = deep
		_tri[wall + 1] = a
		_tri[wall + 2] = first
		_tri.append_array(PackedInt32Array([deep, first, first + 1, deep, first + 1, b]))
	for top in _tops:
		_fill_top(top)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_COLOR] = _paint
	arrays[Mesh.ARRAY_INDEX] = _tri


func _rim(wall: int, corner: int, top: int) -> void:
	# Two cuts meeting back to back have no dry surface to dress.
	if _paint[_tri[top]].b + _paint[_tri[top + 1]].b + _paint[_tri[top + 2]].b > 0.0:
		return
	var a := _tri[wall + (corner + 1) % 3]
	var b := _tri[wall + (corner + 2) % 3]
	_walls[wall] = Vector2i(a, b)
	_tops[top] = true
	_corners[a] = Vector2i(_corners.get(a, Vector2i(-1, -1)).x, b)
	_corners[b] = Vector2i(a, _corners.get(b, Vector2i(-1, -1)).y)


func _chip(p: Vector3) -> float:
	return float(hash(Vector2i(roundi(p.x * 32.0), roundi(p.z * 32.0))) & 255) / 255.0


func _fill_top(top: int) -> void:
	# An inside corner can have two or even three chipped sides.
	var a := _tri[top]
	var b := _tri[top + 1]
	var c := _tri[top + 2]
	var center := _points.size()
	_points.append((_points[a] + _points[b] + _points[c]) / 3.0)
	_normals.append((_normals[a] + _normals[b] + _normals[c]).normalized())
	_uv.append((_uv[a] + _uv[b] + _uv[c]) / 3.0)
	_paint.append((_paint[a] + _paint[b] + _paint[c]) / 3.0)
	var ring := PackedInt32Array()
	for i in 3:
		var x := _tri[top + i]
		var y := _tri[top + (i + 1) % 3]
		ring.append(x)
		var split: int = _splits.get(Vector2i(x, y), -1)
		if split >= 0:
			ring.append(split + 1)
			ring.append(split)
	_tri[top] = center
	_tri[top + 1] = ring[-1]
	_tri[top + 2] = ring[0]
	for i in ring.size() - 1:
		_tri.append(center)
		_tri.append(ring[i])
		_tri.append(ring[i + 1])


## The dry edges already agree. Excavation can start between two samples
## on one grid and miss the other. Close only the vertical opening between
## the two cut profiles, leaving the original lips and collision untouched.
func seal_cuts(arrays: Array, uncut: PackedVector3Array, width: int, east_width: int, field: FloorField) -> void:
	_points = arrays[Mesh.ARRAY_VERTEX]
	_normals = arrays[Mesh.ARRAY_NORMAL]
	_uv = arrays[Mesh.ARRAY_TEX_UV]
	_paint = arrays[Mesh.ARRAY_COLOR]
	_tri = arrays[Mesh.ARRAY_INDEX]
	# Each profile stores world Z and fractional excavation depth.
	var west := PackedVector2Array()
	var east := PackedVector2Array()
	var start := uncut[width - 1]
	for i in width:
		var k := (i + 1) * width - 1
		west.append(Vector2(uncut[k].z, _paint[k].b))
	var step := ChunkBuilder.CHUNK_SIZE / (east_width - 1)
	var intervals := ChunkBuilder.COLLISION_VERTS_PER_SIDE - 1
	var west_stride := (width - 1) / intervals
	var east_stride := (east_width - 1) / intervals
	for i in east_width:
		# Shared samples already include the cut. Only evaluate the extra
		# points of the neighbouring grid on the stitched dry surface.
		var row := (i / east_stride) * west_stride
		if i % east_stride == 0:
			east.append(west[row])
			continue
		var k := (row + 1) * width - 1
		var p := uncut[k]
		p.z = start.z + i * step
		var t := (p.z - uncut[k].z) / ChunkBuilder.SHARED_STEP
		p.y = lerpf(p.y, uncut[k + west_stride * width].y, t)
		var drop := field.excavation(p, field.badlands_weight(p.x, p.z))
		east.append(Vector2(p.z, drop / FloorField.CHASM_DEPTH))

	# Walk the union of both grids. Their last sample is always shared.
	var i := 1
	var j := 1
	var depths := Vector2(west[0].y, east[0].y)
	while i < width and j < east_width:
		var z := minf(west[i].x, east[j].x)
		var u := inverse_lerp(west[i - 1].x, west[i].x, z)
		var v := inverse_lerp(east[j - 1].x, east[j].x, z)
		var end := uncut[i * width - 1].lerp(uncut[(i + 1) * width - 1], u)
		var next := Vector2(lerpf(west[i - 1].y, west[i].y, u), lerpf(east[j - 1].y, east[j].y, v))
		_seal_strip(start, depths, end, next)
		start = end
		depths = next
		if west[i].x == z:
			i += 1
		if east[j].x == z:
			j += 1
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_COLOR] = _paint
	arrays[Mesh.ARRAY_INDEX] = _tri


func _seal_strip(a: Vector3, da: Vector2, b: Vector3, db: Vector2) -> void:
	var left := da.y - da.x
	var right := db.y - db.x
	if left * right < 0.0:
		# The higher side changes here. Split at the intersection so the
		# two triangles face opposite ways without overlapping.
		var t := left / (left - right)
		var meet := a.lerp(b, t)
		var depth := lerpf(da.x, db.x, t)
		_wall_triangle(a, da, meet, depth)
		_wall_triangle(b, Vector2(db.y, db.x), meet, depth)
		return
	if left != 0.0:
		_wall_triangle(a, da, b, db.x)
	if right != 0.0:
		_wall_triangle(b, Vector2(db.y, db.x), a, da.y)


func _wall_triangle(a: Vector3, depths: Vector2, b: Vector3, depth: float) -> void:
	var normal := Vector3.RIGHT * signf((depths.y - depths.x) * (b.z - a.z))
	for i in 3:
		var p := a if i < 2 else b
		var cut := depths[i] if i < 2 else depth
		p.y -= cut * FloorField.CHASM_DEPTH
		_tri.append(_points.size())
		_points.append(p)
		_normals.append(normal)
		_uv.append(Vector2(p.z, -p.y))
		_paint.append(Color(1.0, 0.0, cut))
