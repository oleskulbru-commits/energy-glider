extends SceneTree

## Offline only. Run with --headless --script res://scripts/tools/bake_glider_head.gd
## after re-exporting Eve. The regions below use her head's bind-pose coordinates.
const HEAD := preload("res://resources/meshes/glider_skin/head.res")
const GOGGLES := preload("res://resources/meshes/glider_skin/goggles.res")
const Density := preload("res://scripts/materials/texel_density.gd")
const Mask := preload("res://scripts/tools/glider_mask.gd")
const OUTPUT := "res://assets/materials/glider_head.res"
const FRAME_OUTPUT := "res://assets/materials/rider_goggles.res"
const COVERAGE := 8
const RADIUS := 0.0065
const HAIR := Color("170f0d")
const HAIR_RED_LIMIT := 0.18

var _cells: Dictionary[Vector3i, Array] = {}
var _hair_roughness: Dictionary[Vector2i, float] = {}


func _initialize() -> void:
	var material := HEAD.surface_get_material(0).duplicate() as StandardMaterial3D
	var source := Image.load_from_file(ProjectSettings.globalize_path(material.albedo_texture.resource_path))
	if source == null or source.get_size() != Vector2i(128, 128):
		push_error("Check Eve's source atlas and bind-pose regions before rebaking.")
		quit(1)
		return

	# Repair at the original resolution before grouping at character density.
	_index_surface(source)
	var size := source.get_width() * 4
	source.resize(size, size, Image.INTERPOLATE_NEAREST)
	var locks := _repair(source)
	var grid := Density.character_atlas(size, 1094.2)
	var error := _save(material, _coarse_color(source, grid, locks), grid, OUTPUT)
	if error == OK:
		var frame := GOGGLES.surface_get_material(0).duplicate() as StandardMaterial3D
		var paint := Image.load_from_file(ProjectSettings.globalize_path(frame.albedo_texture.resource_path))
		var frame_grid := Density.character_atlas(paint.get_width(), 504.3, 2)
		paint.resize(frame_grid, frame_grid, Image.INTERPOLATE_LANCZOS)
		error = _save(frame, paint, frame_grid, FRAME_OUTPUT)
	if error != OK:
		push_error("Could not bake rider materials: " + error_string(error))
		quit(1)
		return
	print("Baked ", OUTPUT, " and ", FRAME_OUTPUT)
	quit()


func _save(material: StandardMaterial3D, paint: Image, grid: int, path: String) -> Error:
	# Keep packed surface maps on the logical grid. No automatic mip chain
	# here, as it would reintroduce bleed between the tightly packed islands.
	for channel in [&"normal_texture", &"roughness_texture"]:
		var texture := material.get(channel) as Texture2D
		var image := Image.load_from_file(ProjectSettings.globalize_path(texture.resource_path))
		if image == null:
			return ERR_FILE_CANT_READ
		image.resize(grid, grid, Image.INTERPOLATE_LANCZOS)
		if path == OUTPUT and channel == &"roughness_texture":
			for pixel in _hair_roughness:
				var orm := image.get_pixelv(pixel)
				orm.g = _hair_roughness[pixel]
				image.set_pixelv(pixel, orm)
		material.set(channel, ImageTexture.create_from_image(image))
	material.metallic_texture = material.roughness_texture
	material.albedo_texture = ImageTexture.create_from_image(paint)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if path == OUTPUT:
		material.resource_name = "Glider Head"
		material.set_meta(&"coverage_samples", COVERAGE)
	return ResourceSaver.save(material, path, ResourceSaver.FLAG_COMPRESS)


func _coarse_color(image: Image, grid: int, locks: Image) -> Image:
	# Never combine hair with skin, even if both islands share one texel.
	# Store extra coverage samples along boundaries only. A continuous patch
	# of the same material has one colour per logical texel.
	var scale := COVERAGE
	image.convert(Image.FORMAT_RGB8)
	image.resize(grid * scale, grid * scale, Image.INTERPOLATE_NEAREST)
	locks.resize(image.get_width(), image.get_height(), Image.INTERPOLATE_NEAREST)
	for y in grid:
		for x in grid:
			var total: Array[Color] = [Color.TRANSPARENT, Color.TRANSPARENT]
			var hair := Color(0, 0, 0, 0)
			var origin := Vector2i(x, y) * scale
			for j in scale:
				for i in scale:
					var pixel := origin + Vector2i(i, j)
					var c := image.get_pixelv(pixel)
					var skin := c.r > HAIR_RED_LIMIT
					total[int(skin)] += c
					if not skin:
						hair += locks.get_pixelv(pixel)
			# Quantize after averaging, so highlights occupy a whole character texel.
			# The packed roughness map has no sub-texel coverage at the hairline.
			if hair.a > 0.0:
				var tone := roundf(clampf((hair.r / hair.a - 0.055) * 1.25, 0.0, 1.0) * 5.0) / 5.0
				if hair.a == scale * scale:
					_hair_roughness[Vector2i(x, y)] = 0.915 - 0.30 * tone
				hair = Color("110b0b").lerp(Color("48342b"), tone)
			for k in 2:
				if total[k].a > 0.0:
					total[k] /= total[k].a
			for j in scale:
				for i in scale:
					var p := origin + Vector2i(i, j)
					var skin := image.get_pixelv(p).r > HAIR_RED_LIMIT
					var lock := not skin and locks.get_pixelv(p).a > 0.0
					image.set_pixelv(p, hair if lock else total[int(skin)])
	return image


# Index original texel centres in 3D. Two neighbours on a cheek may be at
# opposite ends of the atlas, and an adjacent texel can belong to the bun.
func _index_surface(source: Image) -> void:
	var size := source.get_width()
	var guide := Image.create(size, size, false, Image.FORMAT_RGBA8)
	Mask.paint(guide, HEAD, func(p: Vector3, frame: Basis, uv: Vector2) -> Color:
		var cell: Array = _cells.get_or_add(Vector3i((p / RADIUS).floor()), [])
		cell.append([p, frame.z, source.get_pixelv(Vector2i(uv * size))])
		return Color.WHITE
	)


func _repair(image: Image) -> Image:
	var size := image.get_width()
	var locks := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var data := HEAD.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var surface := {}
	var distances: Dictionary[Vector2i, float] = {}
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var u := uv[a] * size
		var v := uv[b] * size
		var w := uv[c] * size
		var normal := (points[c] - points[a]).cross(points[b] - points[a]).normalized()
		# Sample the triangle including its edges. Several hair triangles
		# collapse to lines in UV space and would miss a texel-centre test.
		var longest := maxf(u.distance_to(v), maxf(u.distance_to(w), v.distance_to(w)))
		var steps := maxi(1, ceili(3.0 * longest))
		for j in steps + 1:
			var f := float(j) / steps
			for k in steps - j + 1:
				var g := float(k) / steps
				var h := 1.0 - f - g
				var st := u * f + v * g + w * h
				var pixel := Vector2i(st.floor().posmod(size))
				var distance := st.distance_squared_to(st.floor() + Vector2.ONE * 0.5)
				if distance < distances.get(pixel, 1.0):
					distances[pixel] = distance
					surface[pixel] = [points[a] * f + points[b] * g + points[c] * h, normal]

	for pixel: Vector2i in surface:
		var sample: Array = surface[pixel]
		var edge := distances[pixel] > 0.3 * 0.3
		var color := _repair_color(sample[0], sample[1], image.get_pixelv(pixel), edge)
		image.set_pixelv(pixel, color)
		# Use the repaired hair coverage and exclude dark facial features.
		var p: Vector3 = sample[0] * 1000.0 - Vector3(0.0, 1700.0, -276.0)
		if color.r <= HAIR_RED_LIMIT and (p.y > 78.0 or (p.y > 17.0 and (p.z < -29.0 or absf(p.x) > 57.0))
				or (p.y > -8.0 and p.z < -51.0)):
			locks.set_pixelv(pixel, Color(_hair_light(p), 0.0, 0.0))
	return locks


# Sweep away from the part, gather at the nape and wrap around the bun.
# Paint in bind-pose millimetres so the bands continue across atlas seams.
func _hair_light(p: Vector3) -> float:
	var sweep := Vector2(p.x - 9.0, 0.78 * (p.y - 44.0)).length() + 0.16 * p.z
	sweep += 4.2 * sin(p.y * 0.048 + 0.65 * signf(p.x - 9.0))
	var arch := atan2(p.x, maxf(p.y - 32.0, 1.0)) * 64.0 + 0.27 * p.z + 6.0 * sin(p.z * 0.044)
	var nape := p.x * (1.0 + 0.004 * p.y) + 4.5 * sin(0.055 * p.y + 0.025 * p.x) + 0.18 * p.y
	var wrap := p.y + 0.29 * p.x + 0.006 * p.x * p.x - 0.23 * p.z + 4.0 * sin(p.x * 0.045 + p.z * 0.031)
	var crown := lerpf(_lock(arch, p.z), _lock(sweep, p.y + 0.26 * p.x), smoothstep(16.0, 58.0, p.z))
	var back := smoothstep(37.0, 68.0, -p.z) * (1.0 - smoothstep(66.0, 136.0, p.y))
	crown = lerpf(crown, _lock(nape, p.y + 0.31 * p.x), back)
	var bun := smoothstep(132.0, 143.0, p.y - 0.22 * p.z + 0.004 * p.x * p.x)
	var light := lerpf(crown, _lock(wrap, p.x + 0.46 * p.z), bun)
	var shade := 0.77 + 0.23 * smoothstep(2.0, 48.0, p.y)
	shade -= 0.16 * (1.0 - smoothstep(2.0, 14.0, absf(p.y - 112.0 - 0.17 * p.z)))
	return clampf(light * shade, 0.0, 1.0)


func _lock(across: float, along: float) -> float:
	var line := across + 2.0 * sin(0.077 * along + 0.151 * across)
	var broad := sin(0.214 * line)
	var fine := sin(0.38 * line + 0.033 * along)
	var sheen := smoothstep(-0.5, 0.85, cos(0.071 * along + 0.048 * across))
	return 0.271 + 0.256 * broad + 0.115 * fine + 0.38 * sheen * smoothstep(-0.35, 0.95, broad) \
			+ 0.067 * sin(0.117 * (across + along))


func _repair_color(p: Vector3, normal: Vector3, source: Color, edge: bool) -> Color:
	var x := absf(p.x)
	# The crown, bun and back of the hair include isolated slivers with
	# no usable neighbours. Protect the eyes, brows, nostrils and lips.
	if p.y > 1.802 or (p.y > 1.718 and p.z < -0.304) or (x > 0.059 and p.y > 1.75) or (
			p.y > 1.776 and p.z < -0.24):
		return HAIR if source.r > 0.15 else source
	if p.z > -0.236 and p.y > 1.721 and p.y < 1.759 and x < 0.051:
		return source
	if p.z > -0.22 and x < 0.022 and p.y > 1.666 and p.y < 1.72:
		return source

	# Compare against the local median on similarly facing surfaces. Red
	# separates dark brown hair from skin in the original sRGB palette.
	var samples: Array[Color] = []
	var key := Vector3i((p / RADIUS).floor())
	for z in range(-1, 2):
		for y in range(-1, 2):
			for dx in range(-1, 2):
				for neighbor: Array in _cells.get(key + Vector3i(dx, y, z), []):
					if p.distance_squared_to(neighbor[0]) < RADIUS * RADIUS and normal.dot(neighbor[1]) > 0.12:
						samples.append(neighbor[2])
	if samples.size() < 3:
		return source
	samples.sort_custom(func(a: Color, b: Color) -> bool: return a.r < b.r)
	var median := samples[samples.size() / 2]
	if source.r > 0.15 and median.r < 0.13:
		return median
	var skin := (p.y < 1.68 and x < 0.049) or (p.y < 1.722 and p.z > -0.26 and x < 0.058) or (
			p.y < 1.782 and p.z > -0.209 and x < 0.042)
	if skin and median.r > 0.40 and source.r < median.r - 0.064:
		return median
	if edge and source.r > 0.2 and median.r > 0.23 and absf(source.r - median.r) > 0.095:
		return median
	return source
