extends RefCounted

## Auto Smooth in the rest pose. Reimport the GLBs and run
## bake_model_normals.gd after changing the shared cutoff.
const ANGLE_DEGREES := 30.0
# Include faces exactly at the cutoff despite float rounding.
const MIN_DOT := cos(deg_to_rad(ANGLE_DEGREES)) - 0.000001


static func bake(source: ArrayMesh) -> ArrayMesh:
	# A blend shape needs its own remapped vertices. None of the current
	# models use morphs, but leave such meshes intact if one is added.
	if source.get_blend_shape_count() > 0:
		return source
	var result := ArrayMesh.new()
	result.resource_name = source.resource_name
	var imported := ImporterMesh.from_mesh(source)
	var shared := _material_seams(imported)
	for i in source.get_surface_count():
		var arrays := imported.get_surface_arrays(i)
		var lods := {}
		for level in imported.get_surface_lod_count(i):
			lods[imported.get_surface_lod_size(i, level)] = imported.get_surface_lod_indices(i, level)
		var primitive := source.surface_get_primitive_type(i)
		if primitive == Mesh.PRIMITIVE_TRIANGLES:
			smooth_surface(arrays, lods, shared.get(i, PackedVector3Array()))
		var flags := source.surface_get_format(i) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		result.add_surface_from_arrays(primitive, arrays, [], lods, flags)
		result.surface_set_name(i, source.surface_get_name(i))
		result.surface_set_material(i, source.surface_get_material(i))
	result.shadow_mesh = source.shadow_mesh
	result.custom_aabb = source.custom_aabb
	return result


## Material slots can split a continuous model. Compute their base normals
## together, then return the corners to their original draw surfaces. Each
## slot's simplified LODs have their own independent topology.
static func _material_seams(mesh: ImporterMesh) -> Dictionary:
	var shared := {}
	if mesh.get_surface_count() < 2:
		return shared
	var points := PackedVector3Array()
	var starts := {}
	for i in mesh.get_surface_count():
		if mesh.get_surface_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := mesh.get_surface_arrays(i)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		starts[i] = points.size()
		if arrays[Mesh.ARRAY_INDEX] == null:
			points.append_array(vertices)
		else:
			for index in arrays[Mesh.ARRAY_INDEX]:
				points.append(vertices[index])
	var normals := PackedVector3Array()
	normals.resize(points.size())
	_smooth_level(points, normals, 0, points.size())
	var end := points.size()
	var slots := starts.keys()
	slots.reverse()
	for i in slots:
		shared[i] = normals.slice(starts[i], end)
		end = starts[i]
	return shared


## Also used by the procedural rock builders before uploading their mesh.
static func smooth_surface(arrays: Array, lods: Dictionary, normals := PackedVector3Array()) -> void:
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if indices.is_empty():
		indices = PackedInt32Array(range(arrays[Mesh.ARRAY_VERTEX].size()))
	var ends := PackedInt32Array([indices.size()])
	for distance in lods:
		indices.append_array(lods[distance])
		ends.append(indices.size())
	arrays[Mesh.ARRAY_INDEX] = indices
	var tool := SurfaceTool.new()
	if arrays[Mesh.ARRAY_BONES] != null and arrays[Mesh.ARRAY_BONES].size() == 8 * arrays[Mesh.ARRAY_VERTEX].size():
		tool.set_skin_weight_count(SurfaceTool.SKIN_8_WEIGHTS)
	tool.create_from_arrays(arrays)
	tool.deindex()
	var corners := tool.commit_to_arrays()
	var vertices: PackedVector3Array = corners[Mesh.ARRAY_VERTEX]
	var start := normals.size()
	normals.resize(vertices.size())
	for end in ends:
		if end > start:
			_smooth_level(vertices, normals, start, end)
		start = end
	corners[Mesh.ARRAY_NORMAL] = normals
	tool.create_from_arrays(corners)
	if corners[Mesh.ARRAY_TANGENT] != null and corners[Mesh.ARRAY_TEX_UV] != null:
		tool.generate_tangents()
	# Reindex only fully identical corners, retaining UV seams, bone weights
	# and any differences between the normals at different detail levels.
	tool.index()
	arrays.assign(tool.commit_to_arrays())
	indices = arrays[Mesh.ARRAY_INDEX]
	arrays[Mesh.ARRAY_INDEX] = indices.slice(0, ends[0])
	var level := 0
	for distance in lods:
		lods[distance] = indices.slice(ends[level], ends[level + 1])
		level += 1


static func _next(i: int) -> int:
	return i - 2 if i % 3 == 2 else i + 1


static func _root(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


static func _smooth_level(points: PackedVector3Array, normals: PackedVector3Array, start: int, end: int) -> void:
	# Find neighbours by position, including vertices split for UV seams or
	# the original flat normals. Touching at a single point is insufficient.
	var positions: Dictionary[Vector3, int] = {}
	var edges: Dictionary[Vector2i, Vector2i] = {}
	var parent := PackedInt32Array(range(end - start))
	for i in range(start, end, 3):
		var face := (points[i + 2] - points[i]).cross(points[i + 1] - points[i]).normalized()
		if face == Vector3.ZERO:
			continue
		for j in range(i, i + 3):
			normals[j] = face
			var a: int = positions.get_or_add(points[j], positions.size())
			var b: int = positions.get_or_add(points[_next(j)], positions.size())
			var edge := Vector2i(mini(a, b), maxi(a, b))
			var pair := edges.get(edge, Vector2i(-1, -1)) as Vector2i
			if pair.x == -1:
				edges[edge] = Vector2i(j, -1)
			elif pair.y == -1:
				edges[edge] = Vector2i(pair.x, j)
			else:
				edges[edge] = Vector2i(pair.x, -2) # Non-manifold.
	# Only join oppositely wound neighbours within the cutoff. Use the
	# original face normals so each edge is independent of traversal order.
	for pair: Vector2i in edges.values():
		var a := pair.x
		var b := pair.y
		if b < 0 or points[a] != points[_next(b)] or normals[a].dot(normals[b]) < MIN_DOT:
			continue
		parent[_root(parent, a - start)] = _root(parent, _next(b) - start)
		parent[_root(parent, b - start)] = _root(parent, _next(a) - start)
	# Corner angles keep the diagonal chosen to triangulate a quad from
	# biasing the highlight toward one side.
	var sums := PackedVector3Array()
	sums.resize(end - start)
	for i in range(start, end):
		var j := _next(i)
		var angle := (points[j] - points[i]).angle_to(points[_next(j)] - points[i])
		var root := _root(parent, i - start)
		sums[root] += normals[i] * angle
	for i in range(start, end):
		var n := sums[_root(parent, i - start)]
		normals[i] = n.normalized() if n.length_squared() > 0.0 else Vector3.UP
