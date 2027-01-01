extends SceneTree

## Bake projected contact and wind drifts once, in the local XZ plane of the
## tower. The renderer projects these onto the actual streamed terrain.
const ROOT := "res://resources/meshes/upgrade_tower/"
const Density := preload("res://scripts/materials/texel_density.gd")
const SAND := preload("res://assets/materials/sand.tres")
# Same prevailing wind as dune_bed.gdshaderinc. Deposits outlast local gusts.
const WIND := Vector2(0.94, -0.341)
const CROSSWIND := Vector2(-WIND.y, WIND.x)
const Visual := preload("res://scripts/world/outpost_visual.gd")
const SHOE_ANGLE := PI / 2.0 - Visual.LEG_ROTATION
var _failed := false
var _noise := FastNoiseLite.new()


func _init() -> void:
	_noise.seed = 423
	_noise.frequency = 1.0
	_noise.fractal_octaves = 3
	var grain := SAND.albedo_texture.get_image()
	if grain.is_compressed():
		grain.decompress()
	_bake("tower_base", 25.0, true, grain)
	_bake("tower_shoe", 12.5, false, grain)
	_drift_mesh()
	quit(1 if _failed else 0)


func _distance(p: Vector2, core: bool) -> float:
	if core:
		return p.length() - 7.12
	# The square pad overhangs the narrower support on exposed slopes.
	var q := p.rotated(-SHOE_ANGLE).abs() - Vector2(1.77, 1.85)
	return q.max(Vector2.ZERO).length() + minf(0.0, maxf(q.x, q.y))


func _bake(label: String, metres: float, core: bool, grain: Image) -> void:
	var size := roundi(metres * Density.WORLD)
	var tint := SandMaterial.dune_tint(SAND).srgb_to_linear()
	var albedo := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p := (Vector2(x, y) + Vector2.ONE * (0.5 - size * 0.5)) / Density.WORLD
			var gap := _distance(p, core)
			if gap > 4.6:
				continue
			var across := p.dot(CROSSWIND)
			var lee := smoothstep(-0.5, 0.8, p.normalized().dot(WIND))
			# Long, broken fingers in the lee, with a scoured windward lip.
			var fluting := _noise.get_noise_2d(across * 0.53, p.dot(WIND) * 0.18)
			var breakup := _noise.get_noise_2dv(p * 1.7)
			var reach := lerpf(0.94, 3.12, lee) * (1.0 + 0.47 * fluting)
			var edge := maxf(0.0, gap + 0.065 * breakup)
			var bank := 1.0 - smoothstep(0.0, reach, edge)
			var crest := smoothstep(-0.63, 0.06, gap) * bank
			# Composite the tight contact over loose grains, preserving the
			# receiving material through the thinner edges of the deposit.
			var contact := 0.51 * exp(-edge * 4.2) + 0.28 * exp(-edge * 1.35)
			var uv := Vector2i(x % grain.get_width(), posmod(-y - 1, grain.get_height()))
			var sand := grain.get_pixelv(uv).srgb_to_linear() * tint * (0.84 + 0.28 * crest)
			var cover := clampf(bank * (0.58 + 0.24 * lee + 0.14 * breakup), 0.0, 0.9)
			var opacity := contact + cover * (1.0 - contact)
			if opacity < 0.003:
				continue
			var color := (sand * (cover * (1.0 - contact) / opacity)).linear_to_srgb()
			color.a = opacity
			albedo.set_pixel(x, y, color)
	_save(label, albedo)


# All five skirts are one mesh. The tower samples the terrain at eight
# stations around the shaft and four at the corners of each foot. UV.x
# encodes the first station and its interpolation fraction, UV.y the next
# station (including the wrap). No per-site mesh generation is needed.
func _drift_mesh() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stations := PackedVector2Array()
	var first := _ring(surface, stations, Vector2.ZERO, true, 0)
	for i in 4:
		var axis := Vector2.from_angle(SHOE_ANGLE - i * TAU / 4.0)
		first = _ring(surface, stations, axis * Visual.LEG_RADIUS, false, first)
	var mesh := surface.commit()
	mesh.set_meta(&"stations", stations)
	_write("sand_drifts", mesh)


func _ring(surface: SurfaceTool, stations: PackedVector2Array, center: Vector2, core: bool, first: int) -> int:
	var start := stations.size()
	var count := 8 if core else 4
	var detail := 14 if core else 10
	var radius := 7.2 if core else 1.9
	var corners := PackedVector2Array()
	for i in count:
		var direction := Vector2.from_angle(SHOE_ANGLE + TAU * i / count)
		var corner := direction if core else direction + direction.orthogonal()
		corners.append(corner)
		stations.append(center + corner * radius)
	const ROW := 6
	for i in count * detail:
		var sector := floori(float(i) / detail)
		var t := float(i % detail) / detail
		var next := (sector + 1) % count
		var radial := corners[sector].lerp(corners[next], t)
		if core:
			radial = radial.normalized()
		var p := center + radial * radius
		var lee := smoothstep(-0.58, 0.85, radial.normalized().dot(WIND))
		var shelter := _noise.get_noise_2dv(p * 0.41)
		var scallop := _noise.get_noise_2dv(p * 1.39)
		var crest := lerpf(-0.042, 0.245, lee) + 0.23 * shelter + 0.044 * scallop
		var reach := maxf(0.38, 0.48 + 1.38 * lee + 0.82 * shelter)
		# Bury both edges. A short inner lip gathers against the steel,
		# trailing off into a longer tongue on the sheltered side.
		var wake := radial.normalized().lerp(WIND, lee * 0.32)
		var offsets := [p - radial * 0.84, p - radial * 0.42, p,
				p + wake * reach * 0.29, p + wake * reach * 0.8, p + wake * reach * 1.32]
		# Match the surface normal at the outer lip. Buried skirts should
		# never tip the lighting on the exposed sand towards the horizon.
		var grade := maxf(0.0, crest) / reach
		var slopes := [0.0, -0.10, grade * 0.6, grade * 1.24, 0.0, 0.0]
		var heights := [-0.8, crest * 0.82, crest, crest * 0.64, crest * 0.21 - 0.045, -0.85]
		for j in ROW:
			surface.set_normal(Vector3(wake.x * slopes[j], 1.0, wake.y * slopes[j]).normalized())
			surface.set_uv(Vector2(start + sector + t, start + next))
			surface.add_vertex(Vector3(offsets[j].x, heights[j], offsets[j].y))
		var a := first + i * ROW
		var b := first + ((i + 1) % (count * detail)) * ROW
		for j in ROW - 1:
			for index in [a + j, a + j + 1, b + j, b + j, a + j + 1, b + j + 1]:
				surface.add_index(index)
	return first + ROW * count * detail


func _save(label: String, data: Image) -> void:
	data.generate_mipmaps()
	_write(label, ImageTexture.create_from_image(data))


func _write(label: String, resource: Resource) -> void:
	var err := ResourceSaver.save(resource, ROOT + label + ".res", ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Cannot save " + label + " " + error_string(err))
		_failed = true
