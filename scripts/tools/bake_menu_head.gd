extends SceneTree

## Offline only. After bake_glider_head.gd, run this with --headless --script
## res://scripts/tools/bake_menu_head.gd to rebuild Eve's 85 mm title portrait.
const HEAD := preload("res://resources/meshes/glider_skin/head.res")
const SKIN := preload("res://assets/materials/glider_head.res")
const WISPS := "res://resources/meshes/glider_skin/menu_wisps.res"
const OUTPUT := "res://resources/meshes/glider_skin/menu_head.res"


func _initialize() -> void:
	var data := HEAD.surface_get_arrays(0)
	if HEAD.surface_get_array_len(0) != 4880 or HEAD.get_surface_count() != 1:
		push_error("Check Eve's face landmarks and LOD indices after re-export.")
		quit(1)
		return
	var material := SKIN.duplicate() as StandardMaterial3D
	var atlas := SKIN.albedo_texture.get_image()
	_paint_head(atlas, data)
	material.albedo_texture = ImageTexture.create_from_image(atlas)
	material.resource_name = "Eve Portrait"
	_refine_planes(data)
	_shape_hair(data)
	_bake_portrait(data)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data, [], _head_lods(),
			Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_name(0, HEAD.surface_get_name(0))
	mesh.surface_set_material(0, material)
	var error := ResourceSaver.save(mesh, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if error == OK:
		error = ResourceSaver.save(_wisps(), WISPS, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Could not bake the menu portrait: " + error_string(error))
		quit(1)
		return
	print("Baked ", OUTPUT, " and ", WISPS)
	quit()


func _head_lods() -> Dictionary:
	# ArrayMesh stores alternating thresholds and packed index buffers.
	# The original head uses 16-bit indices. Keep its vertex order and rig.
	var levels: Array = HEAD._surfaces[0].get("lods", [])
	var lods := {}
	for i in range(0, levels.size(), 2):
		var buffer: PackedByteArray = levels[i + 1]
		var indices := PackedInt32Array()
		for j in range(0, buffer.size(), 2):
			indices.append(buffer.decode_u16(j))
		lods[levels[i]] = indices
	return lods


func _paint_head(atlas: Image, data: Array) -> void:
	# Project the colour boundaries onto the original UV islands. Pad by a
	# texel for nearest sampling, always preferring the closest triangle.
	var size := atlas.get_width()
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var distances: Dictionary[Vector2i, float] = {}
	var samples: Dictionary[Vector2i, Vector3] = {}
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var center := (points[a] + points[b] + points[c]) / 3.0
		if center.y < 1.618 or (center.y < 1.73 and (center.z < -0.262 or absf(center.x) > 0.07)):
			continue
		var u := uv[a] * size
		var v := uv[b] * size
		var w := uv[c] * size
		var triangle := Transform2D(v - u, w - u, u)
		if absf(triangle.determinant()) < 0.0001:
			continue
		var inverse := triangle.affine_inverse()
		var lo := Vector2i(u.min(v).min(w).floor()) - Vector2i.ONE
		var hi := Vector2i(u.max(v).max(w).ceil()) + Vector2i.ONE
		for y in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var xy := Vector2(x + 0.5, y + 0.5)
				var t := inverse * xy
				if center.y > 1.73 and (t.x < 0.0 or t.y < 0.0 or t.x + t.y > 1.0):
					t = inverse * _closest_edge(xy, u, v, w)
				var f := Vector3(1.0 - t.x - t.y, t.x, t.y).max(Vector3.ZERO)
				f /= f.x + f.y + f.z
				var distance := (u * f.x + v * f.y + w * f.z).distance_squared_to(xy)
				var px := Vector2i(posmod(x, size), posmod(y, size))
				if distance > 1.5 or distance >= distances.get(px, INF):
					continue
				distances[px] = distance
				samples[px] = points[a] * f.x + points[b] * f.y + points[c] * f.z
	for px in samples:
		atlas.set_pixelv(px, _shade(samples[px] * 1000.0, atlas.get_pixelv(px)))


# Thin UV triangles at the part can pass between texel centres. Snap
# outside samples to the nearest edge to fill their nearest-filter padding.
func _closest_edge(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> Vector2:
	var ab := Geometry2D.get_closest_point_to_segment(p, a, b)
	var bc := Geometry2D.get_closest_point_to_segment(p, b, c)
	var ca := Geometry2D.get_closest_point_to_segment(p, c, a)
	var edge := ab if p.distance_squared_to(ab) < p.distance_squared_to(bc) else bc
	return ca if p.distance_squared_to(ca) < p.distance_squared_to(edge) else edge


# Face landmarks in bind-pose millimetres, measured up from 1.6 m.
func _shade(p: Vector3, original: Color) -> Color:
	var x := absf(p.x)
	var y := p.y - 1600.0
	if y > 144.0:
		return _hair(p, original)
	var strength := (1.0 - smoothstep(37.0, 57.0, x)) * smoothstep(-236.0, -211.0, p.z)
	strength *= smoothstep(35.0, 53.0, y) * (1.0 - smoothstep(111.0, 124.0, y))
	if strength <= 0.0:
		return original

	# Preserve the broad cheek and jaw blocks, attenuating stray dark texels
	# at the centre where the original atlas mixes skin, lips and nostrils.
	var skin := Color("c89171").lerp(Color("b8866b"), 1.0 - smoothstep(45.0, 75.0, y))
	var tint := clampf(original.r - skin.r, -0.061, 0.058)
	var front := (1.0 - smoothstep(14.0, 30.0, x)) * smoothstep(51.0, 64.0, y)
	if tint > 0.0:
		skin = skin.lightened(tint * (1.55 - 1.1 * front))
	else:
		skin = skin.darkened(-tint * (0.88 - 0.73 * front))
	var warmth := 1.0 - smoothstep(3.0, 18.0, Vector2(x, y - 102.0).length())
	skin = skin.lerp(Color("d48b6f"), 0.3 * warmth)
	if y >= 89.0:
		var nostril := Vector2((x - 8.7) / 3.4, (y - 96.5) / 2.0).length()
		skin = skin.lerp(Color("8d5242"), 0.74 * (1.0 - smoothstep(0.35, 1.55, nostril)))
		var tip := (1.0 - smoothstep(2.0, 5.7, x)) * (1.0 - smoothstep(95.0, 100.0, y))
		skin = skin.lerp(Color("d7997b"), 0.33 * tip)
	elif y < 88.0 and x < 28.0:
		skin = _lips(skin, x, y)
	return original.lerp(skin, strength)


func _lips(skin: Color, x: float, y: float) -> Color:
	var top := minf(78.76 + 0.51 * x, 83.12 - 0.42 * x)
	var bottom := maxf(67.35 + 0.058 * x, 63.53 + 0.47 * x)
	var crease := 74.25 - maxf(0.0, (x - 5.0) * 0.062) - maxf(0.0, (x - 12.0) * 0.18)
	var edge := 1.0 - smoothstep(18.4, 21.1, x)
	var upper := smoothstep(crease - 1.65, crease + 1.85, y) * (1.0 - smoothstep(top - 0.95, top + 1.1, y))
	var lower := smoothstep(bottom - 1.25, bottom + 1.35, y) * (1.0 - smoothstep(crease - 1.95, crease + 1.65, y))
	var seam := 1.0 - smoothstep(0.0, 2.0, absf(y - crease))
	var shadow := (1.0 - smoothstep(1.0, 5.0, absf(y - 65.6))) * (1.0 - smoothstep(6.0, 14.0, x))
	var highlight := (1.0 - smoothstep(0.2, 2.1, absf(y - 71.8))) * (1.0 - smoothstep(14.0, 20.8, x))
	skin = skin.lerp(Color("a96e55"), shadow * 0.6)
	skin = skin.lerp(Color("af695a"), upper * edge * 0.88).lerp(Color("b86658"), lower * edge * 0.92)
	skin = skin.lerp(Color("df8d74"), highlight * 0.24)
	return skin.lerp(Color("773e33"), seam * edge * 0.75)


func _refine_planes(data: Array) -> void:
	# Partially blend split normals across UV seams, keeping Eve's facets.
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var grouped: Dictionary[Vector3, Vector3] = {}
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		var face := (c - a).cross(b - a)
		var weighted := face.normalized() * sqrt(face.length())
		for p: Vector3 in [a, b, c]:
			if p.y >= 1.647 and p.y <= 1.726 and absf(p.x) <= 0.039 and p.z >= -0.226:
				grouped[p] = grouped.get(p, Vector3.ZERO) + weighted
	for i in points.size():
		var p := points[i]
		if not grouped.has(p):
			continue
		var average := grouped[p].normalized()
		var x := absf(p.x) * 1000.0
		var y := p.y * 1000.0 - 1600.0
		var blend := 0.5 if y > 90.0 else 0.27
		if x < 16.0 and y >= 91.0 and y < 102.0:
			var tip := Vector3(clampf(p.x * 36.0, -0.42, 0.42), -0.43, 0.88).normalized()
			average = average.lerp(tip, 0.54).normalized()
			blend = 0.72
		normals[i] = normals[i].lerp(average, blend).normalized()
		# Relax the corners and carry the lower lip slightly forward.
		if y > 71.4 and y < 72.2 and x > 17.0:
			points[i].y += 0.00145
		if y > 66.0 and y < 69.4 and x < 11.0:
			points[i].z += 0.0011
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_NORMAL] = normals


# Keep the painted planes attached to the face across UV seams and idle
# animation. CUSTOM0 stores the final bind pose in mm, relative to y = 1.6 m.
func _bake_portrait(data: Array) -> void:
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var landmarks := PackedFloat32Array()
	landmarks.resize(points.size() * 3)
	# Weight by area so the tiny triangles below the nose don't dominate.
	var grouped: Dictionary[Vector3, Vector3] = {}
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		var face := (c - a).cross(b - a)
		for point: Vector3 in [a, b, c]:
			grouped[point] = grouped.get(point, Vector3.ZERO) + face
	for i in points.size():
		var p := points[i] * 1000.0 - Vector3(0.0, 1600.0, 0.0)
		landmarks[i * 3] = p.x
		landmarks[i * 3 + 1] = p.y
		landmarks[i * 3 + 2] = p.z
		var x := absf(p.x)
		var weight := smoothstep(-242.0, -217.0, p.z) * (1.0 - smoothstep(41.0, 54.0, x))
		weight *= smoothstep(34.0, 52.0, p.y) * (1.0 - smoothstep(113.0, 130.0, p.y))
		if weight <= 0.0:
			continue
		var broad := Vector3(p.x * 0.020, clampf((p.y - 94.0) * 0.008, -0.45, 0.22), 1.0).normalized()
		var average := grouped[points[i]].normalized().lerp(broad, 0.52).normalized()
		var plane := normals[i].lerp(average, 0.38).normalized()
		var bridge := (1.0 - smoothstep(11.0, 18.0, x)) * smoothstep(84.0, 92.0, p.y)
		bridge *= 1.0 - smoothstep(105.0, 120.0, p.y)
		var nose := Vector3(clampf(p.x * 0.053, -0.49, 0.49),
				clampf((p.y - 102.0) * 0.06, -0.52, 0.12), 0.91).normalized()
		plane = plane.lerp(nose, bridge * 0.76).normalized()
		normals[i] = normals[i].lerp(plane, weight).normalized()
	data[Mesh.ARRAY_CUSTOM0] = landmarks
	data[Mesh.ARRAY_NORMAL] = normals


# Define the part and temples in bind-pose space, independent of UV seams.
func _hair(p: Vector3, original: Color) -> Color:
	var x := absf(p.x)
	var y := p.y - 1700.0
	var z := p.z + 276.0
	var side := 1.0 if p.x > 10.0 else -1.0
	var edge := 85.5 + 2.2 * sin((p.x - 2.0) * 0.127) - pow(x / 40.0, 3.0) * 13.3
	edge += sin(p.x * 0.49) * 0.48
	var root := y - maxf(edge, 39.0)
	root = maxf(root, (z - 81.0 + 0.007 * x * x) * 1.6)
	if z < -24.0:
		root = maxf(root, y - 24.0 + (-z - 24.0) * 0.6)
	elif z < 42.0 and x > 48.0:
		root = maxf(root, y - 38.0)
	var skin := original
	if z > 41.0 and y > 46.0 and x < 52.0:
		skin = original.lerp(Color("ca9675"), 0.87 * smoothstep(46.0, 65.0, y))
	if root <= -6.4:
		return skin

	# Follow the part across the forehead, then fan back into the knot.
	var sweep := Vector2(p.x - 10.0, (y - 43.0) * 0.85).length()
	sweep += 0.125 * (z - 70.0) + 2.8 * sin(y * 0.054 + side)
	var arch := atan2(p.x, y - 35.0) * 69.0 + 6.5 * sin(0.05 * z) + z * 0.19
	var bun := y + 0.33 * (65.0 - z) + 0.009 * p.x * p.x
	var crown := smoothstep(36.0, 77.0, 94.0 - z)
	var crown_t := maxf(crown, smoothstep(105.0, 119.0, y))
	var band := smoothstep(137.0, 144.0, y - 0.22 * z + 0.004 * x * x)
	var locks := lerpf(_lock(sweep, y + p.x * 0.25), _lock(arch, z), crown_t)
	locks = lerpf(locks, _lock(bun, p.x + 0.5 * z), band)
	var base := Color("1c1112")
	var gleam := smoothstep(0.74, 1.0, sin(sweep * 1.29 + sin(0.15 * y + p.x * 0.02)))
	gleam *= (1.0 - crown_t) * smoothstep(0.0, 12.0, root) * smoothstep(-0.6, 0.7, cos(0.14 * y + p.x * 0.16))
	var tone := base.lerp(Color("56362e"), clampf(locks + gleam * 0.14, 0.0, 1.0))
	tone = tone.darkened(0.22 * (1.0 - smoothstep(0.0, 8.0, root)))
	var part := 1.0 - smoothstep(1.0, 5.5, absf(p.x - 11.5 + (y - 90.0) * 0.15))
	tone = tone.darkened(part * 0.35 * (1.0 - smoothstep(94.0, 112.0, y)))
	return skin.lerp(tone, smoothstep(-6.4, 0.5, root))


func _lock(t: float, run: float) -> float:
	var v := t + sin(t * 0.16 + run * 0.08) * 1.3
	var broad := smoothstep(-0.7, 1.0, sin(v * 0.50))
	var fine := smoothstep(0.35, 1.0, sin(v * 1.22 + run * 0.025))
	var sheen := smoothstep(-0.45, 0.95, cos(0.072 * run + 0.12 * t))
	return broad * (0.2 + 0.37 * sheen) + fine * (0.11 + 0.16 * sheen)


func _shape_hair(data: Array) -> void:
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	for i in points.size():
		var p := points[i] * 1000.0
		var y := p.y - 1700.0
		var x := absf(p.x)
		var z := p.z + 276.0
		# Tuck the folded ribbons behind the ears and narrow the ends below.
		if (x > 68.8 or (y < 0.0 and x > 60.0)) and y > -28.0 and y < 65.0 and z > -36.0 and z < -20.0:
			var tuck := smoothstep(60.0, 68.0, x) * (1.0 - smoothstep(30.0, 65.0, y))
			points[i].x -= signf(p.x) * 0.012 * tuck
			points[i].z += 0.004 * tuck
		if x > 48.0 and y < -6.0 and y > -88.0 and z > -22.0 and z < -3.0:
			var center := 56.0 + 2.5 * sin((y + 35.0) * 0.102)
			var narrow := 0.66 * (1.0 - smoothstep(-23.0, -5.0, y))
			points[i].x = signf(p.x) * lerpf(x, center, narrow) * 0.001
		if y < 40.0:
			continue
		# Set the fringe closer to the forehead. Round the shading under the
		# curl, keeping the crown and bun faceted.
		var lift := smoothstep(71.0, 80.0, y) * (1.0 - smoothstep(101.0, 114.0, y))
		var curl := smoothstep(72.0, 89.0, z + 0.008 * x * x) * lift
		points[i].z -= 0.0066 * curl
		var roundness := Vector3(p.x, y - 41.0, z).normalized()
		var swept := Vector3(p.x * 0.8, y - 92.0, z - 19.0).normalized()
		var weight := smoothstep(62.0, 88.0, y + 0.012 * x * x)
		var fringe := lift * smoothstep(58.0, 72.0, z + 0.007 * x * x)
		var dome := roundness.lerp(swept, fringe)
		var blend := lerpf(0.39, 0.81, fringe) * weight * (1.0 - 0.72 * smoothstep(125.0, 146.0, y))
		normals[i] = normals[i].lerp(dome, blend).normalized()
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_NORMAL] = normals


# Control points in bind-pose millimetres, root radius, and wind response.
# The front strands sit closer to the scalp and catch less wind than the bun.
func _wisps() -> ArrayMesh:
	const STEPS := 13
	const LOCKS := [
		# Behind the knot
		[Vector3(17, 1848, -318), Vector3(93, 1836, -343), Vector3(45, 1791, -385), Vector3(55, 1758, -393), 1.66, 0.95],
		[Vector3(27, 1846, -322), Vector3(90, 1842, -354), Vector3(63, 1789, -389), Vector3(60, 1779, -397), 0.74, 0.83],
		[Vector3(23, 1838, -331), Vector3(75, 1825, -338), Vector3(44, 1778, -378), Vector3(43, 1765, -383), 0.65, 0.85],
		[Vector3(-16, 1846, -318), Vector3(-101, 1826, -337), Vector3(-90, 1800, -382), Vector3(-83, 1752, -407), 1.7, 0.92],
		[Vector3(-11, 1859, -332), Vector3(-99, 1838, -355), Vector3(-76, 1802, -388), Vector3(-93, 1785, -385), 0.75, 0.8],
		# Above the bun
		[Vector3(-30, 1855, -317), Vector3(-18, 1896, -299), Vector3(29, 1896, -304), Vector3(40, 1851, -318), 0.77, 0.19],
		[Vector3(-30, 1859, -320), Vector3(2, 1898, -320), Vector3(31, 1887, -312), Vector3(45, 1850, -316), 0.48, 0.2],
		# Fringe and temples
		[Vector3(11, 1798, -209), Vector3(24, 1787, -193), Vector3(37, 1775, -206), Vector3(37, 1759, -210), 0.62, 0.14],
		[Vector3(-13, 1796, -213), Vector3(-29, 1785, -190), Vector3(-19, 1778, -193), Vector3(-33, 1761, -199), 0.68, 0.22],
		[Vector3(-12, 1798, -211), Vector3(-29, 1789, -189), Vector3(-25, 1778, -183), Vector3(-35, 1760, -199), 0.44, 0.1],
		[Vector3(55, 1789, -295), Vector3(90, 1756, -317), Vector3(60, 1720, -310), Vector3(72, 1685, -310), 1.45, 0.41],
		[Vector3(53, 1785, -297), Vector3(74, 1759, -324), Vector3(74, 1717, -302), Vector3(64, 1688, -307), 0.8, 0.4],
		[Vector3(-55, 1768, -235), Vector3(-68, 1742, -230), Vector3(-94, 1708, -240), Vector3(-71, 1684, -255), 1.13, 0.37],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for strand in LOCKS.size():
		var lock: Array = LOCKS[strand]
		var a: Vector3 = lock[0]
		var b: Vector3 = lock[1]
		var c: Vector3 = lock[2]
		var d: Vector3 = lock[3]
		var radius: float = lock[4]
		var bend: float = lock[5]
		var side := Vector3.FORWARD
		for step in STEPS + 1:
			var t := float(step) / STEPS
			var center := a.bezier_interpolate(b, c, d, t)
			var axis := a.bezier_derivative(b, c, d, t).normalized()
			side = side.slide(axis).normalized()
			var width := radius * pow(1.0 - t, 0.86) + 0.07
			var base := (strand * (STEPS + 1) + step) * 4
			for k in 4:
				var n := side.rotated(axis, k * PI * 0.5)
				st.set_normal(n)
				# The existing loose-hair shader reads bend and phase from UV.
				st.set_uv(Vector2(t * bend, a.x * 0.3))
				st.add_vertex((center + n * width) * 0.001)
				if step > 0:
					var v := base + k
					var next := base + (k + 1) % 4
					for index in [v - 4, v, next - 4, v, next, next - 4]:
						st.add_index(index)
	return st.commit()
