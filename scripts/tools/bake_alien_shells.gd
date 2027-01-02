extends SceneTree

## Offline only. Run with --headless --script res://scripts/tools/bake_alien_shells.gd
## after re-exporting either rig. Add -- --uv-only to skip the leaper.
## Keep each map on the same UV grid, including
## the normal and packed roughness/metallic maps that break up the highlights.
const Atlas := preload("res://scripts/tools/enemy_atlas.gd")
const FRACTURED := preload("res://assets/3dmodels/enemies/crawler/crawler_fractured_v001.glb")
const CRAWLER_EDGE := 640
const Mask := preload("res://scripts/tools/glider_mask.gd")
const Density := preload("res://scripts/materials/texel_density.gd")
const CRAWLER := preload("res://assets/3dmodels/enemies/crawler/crawler_animated_v001.glb")
const LEAPER := preload("res://assets/3dmodels/enemies/leaper/leaper_animated_v001.glb")
const OUTPUT := "res://assets/materials/enemies/"

var _plates := FastNoiseLite.new()
var _grain := FastNoiseLite.new()


func _initialize() -> void:
	_plates.seed = 361
	_plates.noise_type = FastNoiseLite.TYPE_CELLULAR
	_plates.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	_plates.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	_plates.fractal_type = FastNoiseLite.FRACTAL_NONE
	_plates.frequency = 0.066
	_grain.seed = 215
	_grain.frequency = 0.28
	_grain.fractal_octaves = 2
	var err := _bake_pair()
	if err == OK and not "--uv-only" in OS.get_cmdline_user_args():
		var model := LEAPER.instantiate()
		var bodies := model.find_children("*", "MeshInstance3D", true, false)
		err = _bake("leaper", bodies[0], Density.character_atlas(384, 103.1)) if bodies.size() == 1 else ERR_INVALID_DATA
		model.free()
	if err != OK:
		push_error("Could not bake shell: " + error_string(err))
	quit(int(err != OK))


func _bake_pair() -> Error:
	var model := CRAWLER.instantiate()
	var body := model.find_child("Crawler_Model", true, false) as MeshInstance3D
	var atlas := Atlas.new()
	var scale := CrawlerScaleUtil.animated_model_scale(SwarmPill.CRAWLER_LIVING_SCALE)
	if not body or not atlas.build(body.mesh, Vector3.ONE * scale, CRAWLER_EDGE, false, true):
		model.free()
		return ERR_INVALID_DATA
	# Cache the same transformed UVs on the 16 cut pieces. The death effect
	# can still use the living material directly with no per-kill changes.
	var broken := FRACTURED.instantiate()
	for piece: MeshInstance3D in broken.find_children("*", "MeshInstance3D", true, false):
		var mesh := atlas.remap_piece(piece.mesh, CrawlerScaleUtil.death_burst_scale())
		if not mesh:
			model.free()
			broken.free()
			return ERR_INVALID_DATA
		piece.mesh = mesh
	var err := atlas.save_mesh(body.mesh, "crawler")
	if err == OK:
		err = _bake("crawler", body, CRAWLER_EDGE, atlas)
	if err == OK:
		var edge := roundi(CRAWLER_EDGE * ChargerPill.CRAWLER_VISUAL_SCALE_MULT)
		err = _bake("charger", body, edge, atlas)
	model.free()
	if err != OK:
		broken.free()
		return err

	var finish := load(OUTPUT + "crawler_shell.res")
	for piece: MeshInstance3D in broken.find_children("*", "MeshInstance3D", true, false):
		piece.mesh.surface_set_material(0, finish)
	var shards := PackedScene.new()
	err = shards.pack(broken)
	broken.free()
	if err == OK:
		err = ResourceSaver.save(shards, Atlas.OUTPUT + "crawler_fractured.scn", ResourceSaver.FLAG_COMPRESS)
	return err


func _bake(kind: String, body: MeshInstance3D, size: int, atlas: Atlas = null) -> Error:
	var original := body.get_active_material(0) as StandardMaterial3D
	if not original or not original.albedo_texture or not original.normal_texture \
			or not original.roughness_texture or original.roughness_texture != original.metallic_texture:
		return ERR_INVALID_DATA
	var material := original.duplicate() as StandardMaterial3D
	var color := _source(material.albedo_texture)
	var normal := _source(material.normal_texture)
	var packed := _source(material.roughness_texture)
	for image: Image in [color, normal, packed]:
		if image == null or image.get_size() != Vector2i(256, 256):
			return ERR_INVALID_DATA

	var soft := color.duplicate() as Image
	soft.resize(160, 160, Image.INTERPOLATE_LANCZOS)
	soft.resize(size, size, Image.INTERPOLATE_CUBIC)
	color.resize(size, size, Image.INTERPOLATE_LANCZOS)
	normal.resize(size, size, Image.INTERPOLATE_CUBIC)
	packed.resize(size, size, Image.INTERPOLATE_CUBIC)

	var mesh := body.mesh as ArrayMesh
	if atlas:
		var maps := atlas.transfer([color, normal, packed, soft], size)
		color = maps[0]
		normal = maps[1]
		packed = maps[2]
		soft = maps[3]
		mesh = atlas.remap_mesh(mesh)

	# Sample in bind space so the new relief wraps around the shell even
	# where the UVs split. The left and right sides share mirrored islands.
	var relief := Image.create(size, size, false, Image.FORMAT_RGBA8)
	# Preserve the original pattern frequency as the packed grid grows.
	var scale := size * (0.53 if kind == "leaper" else 0.60 * 592.0 / CRAWLER_EDGE)
	var sample := func(p: Vector3, _frame: Basis, _uv: Vector2) -> Color:
		p.x = absf(p.x)
		return _chitin(p * scale)
	Mask.paint(relief, mesh, sample)
	relief.fix_alpha_edges()
	_finish(color, normal, packed, soft, relief)

	for image: Image in [color, normal, packed]:
		image.convert(Image.FORMAT_RGB8)
		if image.generate_mipmaps(image == normal) != OK:
			return ERR_CANT_CREATE
	# BC7 colour, BC5 tangent normals and BC1 packed material with mipmaps.
	var err := color.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
	if err == OK:
		err = normal.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_NORMAL)
	if err == OK:
		err = packed.compress(Image.COMPRESS_S3TC)
	if err != OK:
		return err
	material.resource_name = kind.capitalize() + " shell"
	material.albedo_texture = ImageTexture.create_from_image(color)
	material.normal_texture = ImageTexture.create_from_image(normal)
	material.roughness_texture = ImageTexture.create_from_image(packed)
	material.metallic_texture = material.roughness_texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	return ResourceSaver.save(material, OUTPUT + kind + "_shell.res", ResourceSaver.FLAG_COMPRESS)


func _source(texture: Texture2D) -> Image:
	# Use the export before the importer applies GPU block compression.
	return Image.load_from_file(ProjectSettings.globalize_path(texture.resource_path))


func _chitin(p: Vector3) -> Color:
	# Encode height, mottling and the edges of the plates in one temporary map.
	var grain := _grain.get_noise_3dv(p)
	var fleck := _grain.get_noise_3dv(p * 1.89)
	var growth := _grain.get_noise_3dv(p * 0.23)
	var seam := 1.0 + _plates.get_noise_3dv(p * Vector3(1.0, 1.32, 0.8) + Vector3.ONE * growth * 3.0)
	var groove := 1.0 - smoothstep(0.0, 0.115, seam)
	var lip := 1.0 - smoothstep(0.0, 0.11, absf(seam - 0.15))
	var ridge := (0.55 * lip - groove) * smoothstep(-0.55, 0.20, growth)
	var height := 0.5 + 0.27 * ridge + 0.18 * grain + 0.13 * fleck
	return Color(height, 0.5 + 0.4 * growth, 0.5 + 0.45 * ridge, 1.0)


func _finish(color: Image, normal: Image, packed: Image, soft: Image, relief: Image) -> void:
	var size := color.get_width()
	for y in size:
		for x in size:
			var c := color.get_pixel(x, y)
			var h := relief.get_pixel(x, y)
			if h == Color.TRANSPARENT:
				continue
			# Keep the dark recesses and coloured eye glints clear.
			var shell := smoothstep(0.08, 0.32, c.r) * smoothstep(-0.08, 0.07, c.r - c.b)
			var detail := (h.r - 0.5) * 0.54 + (h.g - 0.5) * 0.16 + (h.b - 0.5) * 0.28
			var blurred := soft.get_pixel(x, y)
			var contrast := clampf(c.g - blurred.g, -0.12, 0.12)
			var value := (c + Color(contrast, contrast, contrast, 0.0) * 0.4) * (1.0 + shell * detail)
			var glint := smoothstep(0.04, 0.26, c.b - c.r)
			value += (c - blurred) * (glint * 0.65)
			color.set_pixel(x, y, value.clamp())

			# Godot tangent-space +Y points up the image.
			var dx := relief.get_pixel(maxi(0, x - 1), y).r - relief.get_pixel(mini(size - 1, x + 1), y).r
			var dy := relief.get_pixel(x, mini(size - 1, y + 1)).r - relief.get_pixel(x, maxi(0, y - 1)).r
			var n := normal.get_pixel(x, y)
			var v := Vector3(n.r, n.g, n.b) * 2.0 - Vector3.ONE
			v = (v + Vector3(dx, dy, 0.0) * (0.45 * shell)).normalized() * 0.5 + Vector3.ONE * 0.5
			normal.set_pixel(x, y, Color(v.x, v.y, v.z))
			var orm := packed.get_pixel(x, y)
			orm.g = clampf(orm.g - shell * detail * 0.22, 0.0, 1.0)
			packed.set_pixel(x, y, orm)
