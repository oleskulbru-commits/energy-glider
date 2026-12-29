extends RefCounted

## Each seed owns one solid plate. Clip against the same neighboring seeds on
## either side of a chunk boundary, so there's no seam or duplicated edge.
const FloorField := preload("res://scripts/test/fractured_wasteland_height.gd")
const ACROSS := 10
const SPACING := ChunkBuilder.CHUNK_SIZE / ACROSS
const PROFILE := 6 # Sand, shoulder, lip, undercut, resistant ledge, deep wall.
const WALL_DEPTH := FloorField.CHASM_DEPTH + 36.0

var vents := PackedVector3Array()
var rubble: Array[Transform3D] = []
var distant_indices := PackedInt32Array()
var shadow_faces := PackedVector3Array()
var plume_bounds := Rect2()
var plume_crests: Dictionary[Vector2i, Vector3] = {}
var _sites: Dictionary[Vector2i, Vector2] = {}
var _field: FloorField
var _rng := RandomNumberGenerator.new()
var _wear := FastNoiseLite.new()
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _uv := PackedVector2Array()
var _indices := PackedInt32Array()


func build(field: FloorField, key: Vector2i) -> Array:
	_field = field
	_wear.seed = field.world_seed + 197
	_wear.frequency = 0.16
	_wear.fractal_octaves = 3
	for x in ACROSS:
		for z in ACROSS:
			var id := key * ACROSS + Vector2i(x, z)
			var site := _site(id)
			if field.badlands_weight(site.x, site.y) < 0.08:
				continue
			_rng.seed = hash(Vector3i(id.x, field.world_seed + 13, id.y))
			var polygon := _polygon(id, site)
			_plate(site, polygon)
			# An uncut Voronoi corner always lies between three inset plates.
			# Alternate sides and leave the central approach clear.
			if id.x % 4 == 0 and id.y == (2 if id.x % 8 == 0 else -2):
				var point := site + polygon[0]
				if field.badlands_weight(point.x, point.y) > 0.84:
					vents.append(Vector3(point.x, field.sample_height(point.x, point.y), point.y))
	return _arrays()


func _arrays() -> Array:
	if _indices.is_empty():
		return []
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_INDEX] = _indices
	return arrays


static func plate_center(id: Vector2i, seed_value: int) -> Vector2:
	var value := hash(Vector3i(id.x, seed_value, id.y))
	var jitter := Vector2(value & 65535, value >> 16 & 65535) / 65535.0
	# Limit jitter in the middle row so the route crosses gaps instead
	# of following the same fissure lengthwise for fifty metres.
	var spread := Vector2(0.56, 0.36) if id.y == 0 else Vector2(0.82, 0.82)
	return (Vector2(id) + Vector2(0.5, 0.0) + (jitter - Vector2.ONE * 0.5) * spread) * SPACING


func _site(id: Vector2i) -> Vector2:
	if not _sites.has(id):
		_sites[id] = plate_center(id, _field.world_seed)
	return _sites[id]


func _polygon(id: Vector2i, site: Vector2) -> PackedVector2Array:
	var d := SPACING * 1.5
	var poly := PackedVector2Array([Vector2(-d, -d), Vector2(d, -d), Vector2(d, d), Vector2(-d, d)])
	for x in range(-2, 3):
		for z in range(-2, 3):
			if x == 0 and z == 0:
				continue
			var axis := _site(id + Vector2i(x, z)) - site
			var limit := axis.length_squared() * 0.5
			poly = _clip(poly, axis, limit)
	return poly


func _clip(poly: PackedVector2Array, axis: Vector2, limit: float) -> PackedVector2Array:
	var clipped := PackedVector2Array()
	var prev := poly[-1]
	var a := prev.dot(axis) - limit
	for point in poly:
		var b := point.dot(axis) - limit
		if (a > 0.0) != (b > 0.0):
			clipped.append(prev.lerp(point, a / (a - b)))
		if b <= 0.0:
			clipped.append(point)
		prev = point
		a = b
	return clipped


func _plate(site: Vector2, corners: PackedVector2Array) -> void:
	var size := _rng.randf_range(0.66, 0.95)
	var uplift := _rng.randf_range(-0.75, 0.44)
	var tone := _rng.randf()
	var blend := _field.badlands_weight(site.x, site.y)
	# Spend most of the geometry on exposed rock along the playable crossing.
	var step := lerpf(0.78, 3.4, smoothstep(90.0, 390.0, absf(site.y)))
	step += 2.0 * (1.0 - smoothstep(0.33, 0.62, blend))
	_emit_plate(site, corners, size, uplift, tone, blend, step)


func _emit_plate(site: Vector2, corners: PackedVector2Array, size: float, uplift: float,
		tone: float, blend: float, step: float) -> void:
	var outline := _outline(site, corners, size, uplift, step)
	var center := _crest(site, uplift)
	var hub := _vertices.size()
	_vertex(center, Vector3.UP, Color(blend, 1.0, tone), Vector2(0.0, -SPACING * 0.5))
	var along := 0.0
	var rim := PackedInt32Array([hub + 1])
	var last_distance := 0.0
	# Duplicate only the final profile so distance around the edge never
	# interpolates backwards across the last strip of cliff.
	for i in outline.size() + 1:
		var k := i % outline.size()
		var here := outline[k]
		var before := outline[k - 1]
		var after := outline[(k + 1) % outline.size()]
		var tangent := (here - before).normalized() + (after - here).normalized()
		var outward := Vector3(tangent.z, 0.0, -tangent.x).normalized()
		if i > 0:
			along += before.distance_to(here)
		var current := _vertices.size()
		_profile(center, here, outward, blend, tone, along)
		if i == 0:
			continue
		var prev := current - PROFILE
		for j in PROFILE - 1:
			_triangle(prev + j, prev + j + 1, current + j + 1)
			_triangle(prev + j, current + j + 1, current + j)
		# The far mesh keeps the silhouette and reuses the same vertex buffer.
		# Skip the small recesses and the sub-metre bends as a group.
		if along - last_distance >= 2.6 or k == 0:
			rim.append(current)
			if blend >= 0.5 and plume_bounds.has_area():
				_record_shoulder(_vertices[current + 1])
			last_distance = along
		if blend > 0.6 and absf(here.z) < 280.0 and _rng.randf() < 0.037:
			_scatter_chips(prev, current)
	_emit_top(hub, rim)


## Pick the highest shoulder in each quadrant while building the rim.
## Plates can overhang a neighbouring chunk, but each source has one owner.
func _record_shoulder(point: Vector3) -> void:
	var xz := Vector2(point.x, point.z)
	if not plume_bounds.has_point(xz):
		return
	var sector := Vector2i((xz - plume_bounds.position) * (ChunkBuilder.CRESTS_PER_SIDE / ChunkBuilder.CHUNK_SIZE))
	if not plume_crests.has(sector) or point.y > plume_crests[sector].y:
		plume_crests[sector] = point


func _emit_top(hub: int, rim: PackedInt32Array) -> void:
	# Each rim entry is the first vertex of a profile retained by the far mesh.
	for a in range(rim[0], rim[-1], PROFILE):
		_triangle(hub, a, a + PROFILE)
		shadow_faces.append(_vertices[hub])
		shadow_faces.append(_vertices[a + 2])
		shadow_faces.append(_vertices[a + PROFILE + 2])
	for i in rim.size() - 1:
		_far_strip(hub, rim[i], rim[i + 1])


func _far_strip(hub: int, a: int, b: int) -> void:
	distant_indices.append_array(PackedInt32Array([
		hub, a + 1, b + 1,
		a + 1, a + 2, b + 2, a + 1, b + 2, b + 1,
		a + 2, a + 5, b + 5, a + 2, b + 5, b + 2,
	]))


func _scatter_chips(a: int, b: int) -> void:
	# Embed thin flakes directly in the shoulder triangles. These are smaller
	# than the board's clearance and share the course's batched stone mesh.
	var edge_dir := _vertices[b] - _vertices[a]
	var angle := atan2(-edge_dir.z, edge_dir.x)
	var scale := _rng.randf_range(0.17, 0.48)
	for i in _rng.randi_range(3, 6):
		var edge := _vertices[a + 1].lerp(_vertices[b + 1], _rng.randf())
		var point := edge.lerp(_vertices[a], _rng.randf_range(0.03, 0.64))
		var radius := scale if i == 0 else scale * _rng.randf_range(0.17, 0.66)
		var size := Vector3(radius, radius * _rng.randf_range(0.20, 0.45), radius * 0.72)
		var basis := Basis(Vector3.UP, angle + _rng.randf_range(-0.7, 0.7))
		rubble.append(Transform3D(basis * Basis.from_scale(size), point - Vector3.UP * size.y * 0.12))


func _outline(site: Vector2, corners: PackedVector2Array, size: float,
		uplift: float, step: float) -> PackedVector3Array:
	# Shear off the sharp cell corners before weathering the long edges.
	var anchors := PackedVector2Array()
	for i in corners.size():
		var a := corners[i] * size
		var b := corners[(i + 1) % corners.size()] * size
		var length := a.distance_to(b)
		if length < 0.3:
			continue
		if length < step:
			anchors.append((a + b) * 0.5)
		else:
			anchors.append(a.move_toward(b, minf(length * 0.25, _rng.randf_range(0.4, 2.0))))
			anchors.append(b.move_toward(a, minf(length * 0.25, _rng.randf_range(0.4, 2.0))))

	var outline := PackedVector3Array()
	for i in anchors.size():
		var a := anchors[i]
		var b := anchors[(i + 1) % anchors.size()]
		var count := maxi(1, roundi(a.distance_to(b) / step))
		for j in count:
			var t := 0.0 if j == 0 else (j + _rng.randf_range(-0.27, 0.27)) / count
			var ray := a.lerp(b, t)
			var p := site + ray
			var groove := _wear.get_noise_2dv(p)
			var flake := _wear.get_noise_2dv(p * 3.8)
			var bite := smoothstep(0.20, 0.68, groove + flake * 0.5)
			# Only retreat towards the seed. Even a deep notch cannot cross
			# a neighbour or stitch a thin bridge over a crevasse.
			var wear := maxf(0.0, 0.43 + groove * 0.86 + flake * 0.49 + bite * 1.12)
			ray = ray.move_toward(Vector2.ZERO, minf(wear, 0.24 * ray.length()))
			outline.append(_crest(site + ray, uplift))
	return outline


func _profile(center: Vector3, crest: Vector3, normal: Vector3, blend: float,
		tone: float, along: float) -> void:
	var ray := Vector3(crest.x - center.x, 0.0, crest.z - center.z)
	var radius := ray.length()
	var inward := -ray / radius
	var worn := 0.5 + _wear.get_noise_2d(crest.x * 2.1, crest.z * 2.1) * 0.5
	var bed := 0.5 + _wear.get_noise_2d(crest.x * 0.48, crest.z * 0.48) * 0.5
	var width := minf(radius * 0.13, 0.08 + worn * worn * 1.8)
	var apron := minf(radius * 0.42, width + 0.65 + bed * 1.7)
	var lip := 0.12 + 0.63 * worn
	var recess := 0.12 + 0.63 * (1.0 - worn)
	var shelf := 1.9 + 3.2 * bed
	# UV is in metres along the perimeter and down from the rim. The sand
	# extends inward at negative V, the exposed rock layers use positive V.
	var flat := center.lerp(crest, 1.0 - apron / radius)
	var shoulder := crest + inward * width - Vector3.UP * worn * 0.17
	_vertex(flat, Vector3.UP, Color(blend, 1.0, tone), Vector2(along, -apron))
	_vertex(shoulder, (Vector3.UP + normal * 0.27).normalized(),
		Color(blend, 0.82, tone), Vector2(along, -width))
	_vertex(crest - Vector3.UP * lip, (normal + Vector3.UP * width).normalized(),
		Color(blend, 0.63, tone), Vector2(along, 0.0))
	_vertex(crest + inward * recess - Vector3.UP * (lip + shelf * 0.38),
		(normal - Vector3.UP * 0.22).normalized(), Color(blend, 0.44, tone), Vector2(along, shelf * 0.38))
	_vertex(crest + inward * (recess * 0.14) - Vector3.UP * (lip + shelf),
		(normal + Vector3.UP * 0.26).normalized(), Color(blend, 0.32, tone), Vector2(along, shelf))
	_vertex(crest + inward * recess - Vector3.UP * WALL_DEPTH, normal,
		Color(blend, 0.32, tone), Vector2(along, WALL_DEPTH - lip))


func _crest(point: Vector2, uplift: float) -> Vector3:
	var x := point.x
	var z := point.y
	var weight := _field.badlands_weight(x, z)
	var bed := _field.sample_height(x, z)
	var height := _field.crust_height(z, bed, weight)
	var exposure := smoothstep(0.15, 0.65, weight)
	height += uplift * (0.18 + smoothstep(16.0, 64.0, absf(z))) * exposure
	return Vector3(x, minf(height, 29.0) - 1.35 * (1.0 - exposure), z)


func _vertex(point: Vector3, normal: Vector3, color: Color, uv: Vector2) -> void:
	_vertices.append(point)
	_normals.append(normal)
	_colors.append(color)
	_uv.append(uv)


func _triangle(a: int, b: int, c: int) -> void:
	_indices.append(a)
	_indices.append(b)
	_indices.append(c)
