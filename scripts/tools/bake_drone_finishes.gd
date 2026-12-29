extends SceneTree

## Offline only. Run --headless --script res://scripts/tools/bake_drone_finishes.gd.
## The launcher, racked rounds and both flying rounds share UVs, but have
## different physical scales. Don't tile or scale the painted UV islands.
const Density := preload("res://scripts/materials/texel_density.gd")
const BODY := preload("res://assets/materials/enemies/rebel_drone_body.tres")
const GUN := preload("res://assets/3dmodels/enemies/drones/drone_machinegun_module_v001.glb")
const LASER := preload("res://assets/3dmodels/enemies/drones/drone_laser_module_v001.glb")
const LAUNCHER := preload("res://assets/3dmodels/enemies/drones/drone_rocket_module_v001.glb")
const OUTPUT := "res://assets/materials/enemies/"

var _grain := FastNoiseLite.new()


func _initialize() -> void:
	_grain.seed = 419
	_grain.frequency = 0.39
	_grain.fractal_octaves = 2
	# Medians measured on the live meshes with their pivot and parent transforms.
	var launcher := _source(LAUNCHER, "Missile_Launcher")
	for job: Array in [
		["drone_hull", BODY, 36.6],
		["drone_gun", _source(GUN, "tripo_node_2ed2b918"), 19.9],
		["drone_laser", _source(LASER, "Drone_Laser_Cannon"), 20.4],
		["drone_launcher", launcher, 25.3],
		["racked_missile", launcher, 13.3],
		["drone_missile", launcher, 33.3 / 1.75],
		["homing_missile", launcher, 33.3],
	]:
		var err := _bake(job[0], job[1], job[2])
		if err != OK:
			push_error("Cannot bake %s: %s" % [job[0], error_string(err)])
			quit(1)
			return
	quit()


func _source(scene: PackedScene, node_name: String) -> StandardMaterial3D:
	var model := scene.instantiate()
	var mesh := model.find_child(node_name, true, false) as MeshInstance3D
	var material := mesh.get_active_material(0) as StandardMaterial3D
	model.free()
	return material


func _bake(label: String, original: StandardMaterial3D, measured: float) -> Error:
	var size := Density.character_atlas(original.albedo_texture.get_width(), measured)
	var maps: Array[Image] = []
	for texture: Texture2D in [original.albedo_texture, original.normal_texture, original.roughness_texture]:
		var image := Image.load_from_file(ProjectSettings.globalize_path(texture.resource_path))
		if image == null or image.get_size() != Vector2i(original.albedo_texture.get_size()):
			return ERR_INVALID_DATA
		image.convert(Image.FORMAT_RGB8)
		image.resize(size, size, Image.INTERPOLATE_CUBIC)
		maps.append(image)
	_finish(maps[0], maps[1], maps[2])
	for image in maps:
		var err := image.generate_mipmaps(image == maps[1])
		if err != OK:
			return err
	var error := maps[0].compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
	if error == OK:
		error = maps[1].compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_NORMAL)
	if error == OK:
		error = maps[2].compress(Image.COMPRESS_S3TC)
	if error != OK:
		return error
	var mat := original.duplicate() as StandardMaterial3D
	mat.albedo_texture = ImageTexture.create_from_image(maps[0])
	mat.normal_texture = ImageTexture.create_from_image(maps[1])
	mat.roughness_texture = ImageTexture.create_from_image(maps[2])
	mat.metallic_texture = mat.roughness_texture
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	print("Baked ", label, " at ", size)
	return ResourceSaver.save(mat, OUTPUT + label + ".res", ResourceSaver.FLAG_COMPRESS)


func _finish(color: Image, normal: Image, packed: Image) -> void:
	# Break up the enlarged paint with fine pits. Couple colour, micro-normal
	# and roughness so the chips catch the light instead of adding a noise layer.
	for y in color.get_height():
		for x in color.get_width():
			var grain := _grain.get_noise_2d(x, y)
			var pit := smoothstep(0.46, 0.76, grain)
			var coat := packed.get_pixel(x, y)
			coat.g = clampf(coat.g + 0.085 * grain + 0.19 * pit, 0.0, 1.0)
			packed.set_pixel(x, y, coat)
			color.set_pixel(x, y, color.get_pixel(x, y) * (1.0 - 0.085 * grain - 0.22 * pit))
			var n := normal.get_pixel(x, y)
			var direction := Vector3(n.r, n.g, n.b) * 2.0 - Vector3.ONE
			direction.x += 0.075 * (_grain.get_noise_2d(x + 1, y) - grain)
			direction.y += 0.075 * (_grain.get_noise_2d(x, y + 1) - grain)
			direction = direction.normalized() * 0.5 + Vector3.ONE * 0.5
			normal.set_pixel(x, y, Color(direction.x, direction.y, direction.z))
