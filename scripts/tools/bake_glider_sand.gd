extends SceneTree

## Offline only. Run with --headless --script res://scripts/tools/bake_glider_sand.gd
## after changing the skin's UVs, normals or bind pose. Store short-range
## occlusion and fine cavities together in a single, mipmapped R8 mask.
const OUTPUT := "res://assets/materials/glider_sand/"
const SAMPLES := 40
# Resolution and local-space search radius. The goggle mesh is scaled down on the rig.
const MASKS := {
	"body": [512, 0.085], "gliderboard": [512, 0.11], "solar_panel": [512, 0.0],
	"head": [128, 0.023], "goggles": [128, 0.12], "mastbase": [128, 0.075],
}

var _noise := FastNoiseLite.new()
var _hemisphere := PackedVector3Array()


func _initialize() -> void:
	_noise.seed = 371
	_noise.frequency = 60.0
	# Evenly spread directions, including grazing angles that see shallow grooves.
	for i in SAMPLES:
		var z := (i + 0.5) / SAMPLES
		var xy := Vector2.from_angle(i * 2.39996323) * sqrt(1.0 - z * z)
		_hemisphere.append(Vector3(xy.x, xy.y, z))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for part: String in MASKS:
		var mask := _bake(part, MASKS[part][0], MASKS[part][1])
		var texture := ImageTexture.create_from_image(mask)
		var path := OUTPUT + part + ".res"
		var error := ResourceSaver.save(texture, path, ResourceSaver.FLAG_COMPRESS)
		if error != OK:
			push_error("Cannot save %s: %s" % [path, error_string(error)])
			quit(1)
			return
		print("Baked ", path)
	quit()


func _bake(part: String, size: int, radius: float) -> Image:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	_rasterize(image, part, radius)
	# Frame hardware and battens share the same atlas.
	if part == "mastbase":
		for piece in ["mastbasehammer", "mastbaserod", "mastjoint1", "mastjoint2", "mastjoint3",
				"mastjoint4", "battensbottom", "battensbottom2", "batten1", "batten2", "batten3"]:
			_rasterize(image, piece, radius)
	image.fix_alpha_edges()
	image.convert(Image.FORMAT_R8)
	image.generate_mipmaps()
	return image


func _rasterize(image: Image, part: String, radius: float) -> void:
	var mesh := load("res://resources/meshes/glider_skin/%s.res" % part) as ArrayMesh
	var surface := mesh.generate_triangle_mesh()
	var material := mesh.surface_get_material(0) as StandardMaterial3D
	var detail := Image.load_from_file(ProjectSettings.globalize_path(material.normal_texture.resource_path))
	var size := image.get_width()
	var data := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var u := uv[a] * size
		var v := uv[b] * size
		var w := uv[c] * size
		var triangle := Transform2D(v - u, w - u, u)
		var normal := (points[c] - points[a]).cross(points[b] - points[a]).normalized()
		if normal.is_zero_approx() or absf(triangle.determinant()) < 0.0001:
			continue
		var frame := Basis.looking_at(-normal, Vector3.UP if absf(normal.y) < 0.99 else Vector3.RIGHT)
		var inverse := triangle.affine_inverse()
		var lo := Vector2i(u.min(v).min(w).floor())
		var hi := Vector2i(u.max(v).max(w).ceil())
		for y in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var t := inverse * Vector2(x + 0.5, y + 0.5)
				var s := 1.0 - t.x - t.y
				if minf(s, minf(t.x, t.y)) < 0.0:
					continue
				var p := points[a] * s + points[b] * t.x + points[c] * t.y
				var texel := Vector2(x + 0.5, y + 0.5) / size
				var value := _panel_seams(p, texel) if part == "solar_panel" else (
						_deposit(part, p, frame, surface, radius) + _cavity(detail, texel))
				value *= 1.0 + 0.21 * _noise.get_noise_3dv(p)
				# Wrapped and shared UVs keep the deeper pocket.
				var pixel := Vector2i(posmod(x, size), posmod(y, size))
				value = maxf(value, image.get_pixelv(pixel).r)
				image.set_pixelv(pixel, Color(minf(value, 1.0), 0, 0, 1))


func _deposit(part: String, p: Vector3, frame: Basis, surface: TriangleMesh, radius: float) -> float:
	var origin := p + frame.z * radius * 0.006
	var blocked := 0.0
	for dir in _hemisphere:
		var hit := surface.intersect_segment(origin, origin + frame * dir * radius)
		if not hit.is_empty():
			blocked += 1.0 - origin.distance_to(hit.position) / radius
	var base := 0.06 + 0.075 * maxf(frame.z.y, 0.0)
	if part == "body":
		base += 0.13 * (1.0 - smoothstep(0.38, 1.1, p.y))
	elif part == "gliderboard":
		base += 0.085 * smoothstep(0.52, 1.45, p.z) + 0.07 * smoothstep(0.17, 0.30, absf(p.x))
	return base + 1.85 * blocked / SAMPLES


# Inward-facing tangent normals catch seams too small to exist in the geometry.
func _cavity(detail: Image, uv: Vector2) -> float:
	var size := detail.get_size()
	var pos := Vector2i(uv.posmod(1.0) * Vector2(size))
	var left := detail.get_pixel(posmod(pos.x - 1, size.x), pos.y).r
	var right := detail.get_pixel((pos.x + 1) % size.x, pos.y).r
	var up := detail.get_pixel(pos.x, posmod(pos.y - 1, size.y)).g
	var down := detail.get_pixel(pos.x, (pos.y + 1) % size.y).g
	return clampf(1.7 * (left - right + down - up), 0.0, 0.52)


func _panel_seams(p: Vector3, uv: Vector2) -> float:
	# The panel itself is flat. Its separate battens follow these bind-pose rows.
	var seam := absf(p.x - 0.014)
	for rib in [0.79, 1.16, 1.46, 1.93, 2.31, 2.68]:
		seam = minf(seam, absf(p.y - rib))
	var cells := (uv * 32.0).posmod(1.0)
	var edge := minf(cells.x, minf(cells.y, minf(1.0 - cells.x, 1.0 - cells.y)))
	var dust := 0.10 + 0.10 * (1.0 - smoothstep(0.36, 2.55, p.y))
	return dust + 0.84 * (1.0 - smoothstep(0.012, 0.068, seam)) + 0.33 * (1.0 - smoothstep(0.0, 0.12, edge))
