extends RefCounted

## Offline only. Move whole painted islands without rotating the tangent-space
## normals. All distances in the layout are base-level texels until packing.
const Density := preload("res://scripts/materials/texel_density.gd")
const OUTPUT := "res://resources/meshes/enemies/"
const BORDER := 4
const CELLS := 64

class Island:
	var faces: Array[int] = []
	var box: Rect2
	var extent: Vector2i

var _faces_by_cell := {}
var _repaired := {}
var _skyline := PackedInt32Array()
var _original := PackedVector2Array()
var _paint := PackedVector2Array()
var _target := PackedVector2Array()


func build(mesh: ArrayMesh, scale: Vector3, edge: int, missile := false, shell := false) -> bool:
	var data := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var metres := PackedVector3Array()
	for i in indices:
		metres.append(points[i] * scale)
		_original.append(uv[i])
	_paint = _original.duplicate()
	_target = _original.duplicate()

	# The smooth-normal importer can split vertices along hard creases.
	# Connect by authored UV, including mirrored halves of the shell.
	var at_uv := {}
	var fins := {}
	var islands: Array[Island] = []
	var visited := {}
	for i in range(0, indices.size(), 3):
		var a := uv[indices[i]]
		var b := uv[indices[i + 1]]
		var c := uv[indices[i + 2]]
		var flat := absf((b - a).cross(c - a)) < 1e-12
		# A few leg faces join unrelated parts of the original atlas.
		var split := shell and maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a))) > 0.16
		if flat and missile:
			# Both triangles collapse onto the same hull edge. Detach that
			# edge before discovering the cylindrical paint islands.
			var edge_key := Rect2(a, Vector2.ZERO).expand(b).expand(c)
			if not fins.has(edge_key):
				fins[edge_key] = Island.new()
			fins[edge_key].faces.append(i)
			visited[i] = true
			continue
		if split or flat:
			_repaired[i] = true
			var patch := Island.new()
			patch.faces.append(i)
			_project(patch, metres, false)
			islands.append(patch)
			visited[i] = true
			continue
		for p: Vector2 in [a, b, c]:
			if not at_uv.has(p):
				at_uv[p] = []
			at_uv[p].append(i)

	if missile and fins.size() != 3:
		return false
	for fin: Island in fins.values():
		if fin.faces.size() != 2:
			return false
		_project(fin, metres, true)
		islands.append(fin)

	for i in range(0, indices.size(), 3):
		if visited.has(i):
			continue
		var island := Island.new()
		var pending := [i]
		while not pending.is_empty():
			var face: int = pending.pop_back()
			if visited.has(face):
				continue
			visited[face] = true
			island.faces.append(face)
			for j in range(face, face + 3):
				var p := _original[j]
				if at_uv.has(p):
					pending.append_array(at_uv[p])
					at_uv.erase(p)
		var rate := _median(island, metres)
		if rate <= 0.0:
			return false
		# Some emitter rings join the casing at a seam but have over twice
		# its density. Separate groups of faces, leaving isolated bevels alone.
		var detail := Island.new()
		for j in island.faces:
			if _measure(j, metres).x > 1.6 * rate:
				detail.faces.append(j)
		if detail.faces.size() >= 12:
			var detail_rate := _median(detail, metres)
			for face in detail.faces:
				island.faces.erase(face)
				for j in range(face, face + 3):
					_target[j] *= Density.CHARACTER / detail_rate
			islands.append(detail)
			rate = _median(island, metres)
		for face in island.faces:
			for j in range(face, face + 3):
				_target[j] *= Density.CHARACTER / rate
		islands.append(island)
	return _pack(islands, edge)


func _measure(i: int, metres: PackedVector3Array) -> Vector2:
	var u := _original[i + 1] - _original[i]
	var v := _original[i + 2] - _original[i]
	var a := metres[i + 1] - metres[i]
	var b := metres[i + 2] - metres[i]
	var area := a.cross(b).length()
	return Vector2(sqrt(absf(u.cross(v)) / area), area) if area > 1e-12 else Vector2.ZERO


func _median(island: Island, metres: PackedVector3Array) -> float:
	var areas: Array[Vector2] = []
	var total := 0.0
	for i in island.faces:
		var sample := _measure(i, metres)
		if sample.y > 0.0:
			areas.append(sample)
			total += sample.y
	areas.sort()
	var half := total * 0.5
	for sample in areas:
		half -= sample.y
		if half <= 0.0:
			return sample.x
	return 0.0


func _project(island: Island, metres: PackedVector3Array, fin: bool) -> void:
	var i := island.faces[0]
	var a := metres[i]
	var b := metres[i + 1]
	var c := metres[i + 2]
	var axis := Vector3.BACK if fin else a.direction_to(b)
	var across := (b - a).cross(c - a).cross(axis).normalized()
	for face in island.faces:
		for j in range(face, face + 3):
			var p := metres[j] - a
			_target[j] = Vector2(p.dot(axis), p.dot(across)) * Density.CHARACTER
			# The fin had only a line of paint. Use the launcher's worn metal
			# panel for both faces. Keep broken slivers on one local swatch.
			_paint[j] = _original[i]
	if fin:
		var box := _bounds(island)
		for face in island.faces:
			for j in range(face, face + 3):
				var t := (_target[j] - box.position) / box.size
				_paint[j] = Vector2(0.040, 0.556) + t * Vector2(0.20, 0.064)


func _bounds(island: Island) -> Rect2:
	var box := Rect2(_target[island.faces[0]], Vector2.ZERO)
	for i in island.faces:
		for j in range(i, i + 3):
			box = box.expand(_target[j])
	return box


func _pack(islands: Array[Island], edge: int) -> bool:
	# A skyline pack leaves an independent gutter for mipmaps on every side.
	for island in islands:
		island.box = _bounds(island)
		island.extent = Vector2i(island.box.size.ceil()) + Vector2i.ONE * (2 * BORDER)
	islands.sort_custom(func(a: Island, b: Island): return a.extent.y > b.extent.y)
	_skyline.resize(edge)
	for island in islands:
		var size := island.extent
		var best := Vector2i(0, edge)
		for x in range(edge - size.x + 1):
			var y := 0
			for col in range(x, x + size.x):
				y = maxi(y, _skyline[col])
				if y >= best.y:
					break
			if y < best.y:
				best = Vector2i(x, y)
		if best.y + size.y > edge:
			push_error("UV layout exceeds %d px at island %s" % [edge, size])
			return false
		for col in range(best.x, best.x + size.x):
			_skyline[col] = best.y + size.y
		var offset := Vector2(best) + Vector2.ONE * BORDER - island.box.position
		for i in island.faces:
			for j in range(i, i + 3):
				_target[j] = (_target[j] + offset) / edge
	return true


## Rasterise once for all channels. The source maps are already resized from
## the original, uncompressed export. Keep the edges padded before mip generation.
func transfer(maps: Array[Image], size: int) -> Array[Image]:
	var source := Vector2(maps[0].get_size())
	var lookup := PackedInt32Array()
	lookup.resize(size * size)
	lookup.fill(-1)
	for i in range(0, _target.size(), 3):
		var a := _target[i] * size
		var b := _target[i + 1] * size
		var c := _target[i + 2] * size
		var triangle := Transform2D(b - a, c - a, a)
		if absf(triangle.determinant()) < 0.00001:
			continue
		var inverse := triangle.affine_inverse()
		var lo := Vector2i(a.min(b).min(c).floor())
		var hi := Vector2i(a.max(b).max(c).ceil())
		# Sub-texel strips can miss every pixel centre. Seed their colour
		# without overwriting any actual coverage.
		var mid := Vector2i((a + b + c) / 3.0)
		if lookup[mid.y * size + mid.x] < 0:
			lookup[mid.y * size + mid.x] = _pixel((_paint[i] + _paint[i + 1] + _paint[i + 2]) / 3.0, source)
		for y in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var t := inverse * Vector2(x + 0.5, y + 0.5)
				var s := 1.0 - t.x - t.y
				if minf(s, minf(t.x, t.y)) < -0.0001:
					continue
				var uv := _paint[i] * s + _paint[i + 1] * t.x + _paint[i + 2] * t.y
				lookup[y * size + x] = _pixel(uv, source)
	_extend_edges(lookup, size)
	var result: Array[Image] = []
	var width := int(source.x)
	for map in maps:
		var image := Image.create(size, size, false, Image.FORMAT_RGB8)
		for i in lookup.size():
			var p := lookup[i]
			image.set_pixel(i % size, i / size, map.get_pixel(p % width, p / width))
		result.append(image)
	return result


func _pixel(uv: Vector2, size: Vector2) -> int:
	var p := Vector2i((uv * size).clamp(Vector2.ZERO, size - Vector2.ONE))
	return p.y * int(size.x) + p.x


# Propagate the nearest painted texel through the entire gutter. Empty
# black space would darken the smallest mip levels on distant enemies.
func _extend_edges(lookup: PackedInt32Array, size: int) -> void:
	var queue := PackedInt32Array()
	for i in lookup.size():
		if lookup[i] >= 0:
			queue.append(i)
	var head := 0
	var steps := PackedInt32Array([-1, 1, -size, size])
	while head < queue.size():
		var i := queue[head]
		head += 1
		for step in steps:
			var j := i + step
			if j < 0 or j >= lookup.size() or lookup[j] >= 0:
				continue
			if (step == -1 and i % size == 0) or (step == 1 and j % size == 0):
				continue
			lookup[j] = lookup[i]
			queue.append(j)


## Rebuild only the painted slot. Preserve the skin, secondary emissive
## surfaces, smooth normals and the original shadow geometry.
func remap_mesh(source: ArrayMesh, coords := PackedVector2Array()) -> ArrayMesh:
	if coords.is_empty():
		coords = _target.slice(0, _original.size())
	var tool := SurfaceTool.new()
	tool.create_from(source, 0)
	tool.deindex()
	var data := tool.commit_to_arrays()
	if data[Mesh.ARRAY_VERTEX].size() != coords.size():
		push_error("Source topology changed on " + source.resource_name)
		return null
	data[Mesh.ARRAY_TEX_UV] = coords
	tool.create_from_arrays(data)
	tool.generate_tangents()
	tool.index()
	var mesh := tool.commit()
	mesh.resource_name = source.resource_name
	mesh.surface_set_name(0, source.surface_get_name(0))
	for i in range(1, source.get_surface_count()):
		mesh.add_surface_from_arrays(source.surface_get_primitive_type(i), source.surface_get_arrays(i))
		mesh.surface_set_material(i, source.surface_get_material(i))
		mesh.surface_set_name(i, source.surface_get_name(i))
	mesh.shadow_mesh = source.shadow_mesh
	mesh.custom_aabb = source.custom_aabb
	return mesh


func save_mesh(source: ArrayMesh, label: String) -> Error:
	var mesh := remap_mesh(source)
	if not mesh:
		return ERR_INVALID_DATA
	return ResourceSaver.save(mesh, OUTPUT + label + ".res", ResourceSaver.FLAG_COMPRESS)


## Fracturing adds cut vertices and splits triangles. Match each piece to
## the original shell in UV space, then interpolate within that same island.
## The spatial index is shared by all pieces during the offline bake.
func remap_piece(mesh: ArrayMesh, scale: float) -> ArrayMesh:
	if _faces_by_cell.is_empty():
		for i in range(0, _original.size(), 3):
			var a := _original[i]
			var b := _original[i + 1]
			var c := _original[i + 2]
			var basis := Transform2D(b - a, c - a, a)
			if _repaired.has(i):
				continue
			var low := Vector2i((a.min(b).min(c) - Vector2.ONE * 0.0002) * CELLS)
			var high := Vector2i((a.max(b).max(c) + Vector2.ONE * 0.0002) * CELLS)
			var inverse := basis.affine_inverse()
			for y in range(low.y, high.y + 1):
				for x in range(low.x, high.x + 1):
					var key := Vector2i(x, y)
					if not _faces_by_cell.has(key):
						_faces_by_cell[key] = {}
					_faces_by_cell[key][i] = inverse

	var data := mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var result := PackedVector2Array()
	var cuts: Array[Island] = []
	var offsets := {}
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	for i in range(0, indices.size(), 3):
		var corners := [uv[indices[i]], uv[indices[i + 1]], uv[indices[i + 2]]]
		var center: Vector2 = (corners[0] + corners[1] + corners[2]) / 3.0
		var candidates: Dictionary = _faces_by_cell.get(Vector2i(center * CELLS), {})
		var best := INF
		var projected := PackedVector2Array()
		for face: int in candidates:
			var inverse: Transform2D = candidates[face]
			var coords := PackedVector2Array()
			var error := 0.0
			for corner: Vector2 in corners:
				var t := inverse * corner
				var w := Vector3(1.0 - t.x - t.y, t.x, t.y).max(Vector3.ZERO)
				w /= w.x + w.y + w.z
				var p := _original[face] * w.x + _original[face + 1] * w.y + _original[face + 2] * w.z
				error += p.distance_squared_to(corner)
				coords.append(_target[face] * w.x + _target[face + 1] * w.y + _target[face + 2] * w.z)
			if error < best:
				best = error
				projected = coords
		var a := vertices[indices[i]]
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		var area := (b - a).cross(c - a).length() * scale * scale
		if best < 0.000001 and _covers_face(projected, area):
			result.append_array(projected)
			continue
		# Interior faces have no equivalent on the living shell. Give them
		# their own space in the same atlas, retaining their original paint.
		var cut := Island.new()
		cut.faces.append(_target.size())
		cuts.append(cut)
		offsets[i] = _target.size()
		var axis := b - a
		for edge: Vector3 in [c - b, a - c]:
			if edge.length_squared() > axis.length_squared():
				axis = edge
		axis = axis.normalized()
		var across := (b - a).cross(c - a).cross(axis).normalized()
		for j in 3:
			var p := (vertices[indices[i + j]] - a) * scale
			_target.append(Vector2(p.dot(axis), p.dot(across)) * Density.CHARACTER)
			_paint.append(corners[j])
			result.append(Vector2.ZERO)
	if not _pack(cuts, _skyline.size()):
		return null
	# Packing sorts the cuts by height. Retain the original triangle order.
	for i: int in offsets:
		for j in 3:
			result[i + j] = _target[offsets[i] + j]
	return remap_mesh(mesh, result)


func _covers_face(coords: PackedVector2Array, area: float) -> bool:
	var edge := _skyline.size()
	var uv_area := absf((coords[1] - coords[0]).cross(coords[2] - coords[0]))
	var density := edge * sqrt(uv_area / maxf(area, 1e-12))
	return density > Density.CHARACTER * 0.5 and density < Density.CHARACTER * 2.0
