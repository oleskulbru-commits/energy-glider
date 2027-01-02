extends SceneTree

## Offline only. Run --headless --script res://scripts/tools/bake_drone_finishes.gd.
## Add -- --uv-only to leave the hull and launcher finishes untouched.
const Atlas := preload("res://scripts/tools/enemy_atlas.gd")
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
	var err := _bake_modules()
	if err != OK:
		push_error("Cannot bake drone finishes: " + error_string(err))
	quit(int(err != OK))


func _bake_modules() -> Error:
	var launcher := LAUNCHER.instantiate()
	var rounds: Array[ArrayMesh] = []
	for i in range(1, 7):
		rounds.append(launcher.find_child("Missile_Projectile_%d" % i, true, false).mesh)
	var steel := launcher.find_child("Missile_Launcher", true, false).get_active_material(0) as StandardMaterial3D
	launcher.free()
	if not "--uv-only" in OS.get_cmdline_user_args():
		for job: Array in [["drone_hull", BODY, 36.6], ["drone_launcher", steel, 25.3]]:
			var size := Density.character_atlas(job[1].albedo_texture.get_width(), job[2])
			var err := _bake(job[0], job[1], size)
			if err != OK:
				return err

	# Each module includes its mount and drone scale. Grid sizes include
	# space for gutters and never change the requested island density.
	for job: Array in [
		["drone_gun", GUN, "tripo_node_2ed2b918", 2.2086, 656],
		["drone_laser", LASER, "Drone_Laser_Cannon", 2.286, 880],
	]:
		var model: Node = job[1].instantiate()
		var module := model.find_child(job[2], true, false) as MeshInstance3D
		var mesh := module.mesh as ArrayMesh
		var finish := module.get_active_material(0) as StandardMaterial3D
		model.free()
		var atlas := Atlas.new()
		if not atlas.build(mesh, Vector3.ONE * float(job[3]), job[4]):
			return ERR_INVALID_DATA
		var err := atlas.save_mesh(mesh, job[0])
		if err == OK:
			err = _bake(job[0], finish, job[4], atlas)
		if err != OK:
			return err

	# All six rounds have the same UVs and topology, with different origins.
	var rack := Atlas.new()
	if not rack.build(rounds[0], Vector3.ONE * 2.2086, 368, true):
		return ERR_INVALID_DATA
	for i in rounds.size():
		var err := rack.save_mesh(rounds[i], "round_%d" % (i + 1))
		if err != OK:
			return err
	var err := _bake("racked_missile", steel, 368, rack)
	if err != OK:
		return err

	# The flying round uses the first mesh with a shorter Z axis. The
	# incoming version is 1.75 times larger and shares the same layout.
	var flight := Atlas.new()
	if not flight.build(rounds[0], Vector3(1.0, 1.0, 0.775), 192, true):
		return ERR_INVALID_DATA
	err = flight.save_mesh(rounds[0], "missile")
	if err == OK:
		err = _bake("homing_missile", steel, 192, flight)
	if err == OK:
		err = _bake("drone_missile", steel, 336, flight)
	return err


func _bake(label: String, original: StandardMaterial3D, size: int, atlas: Atlas = null) -> Error:
	var maps: Array[Image] = []
	for texture: Texture2D in [original.albedo_texture, original.normal_texture, original.roughness_texture]:
		var image := Image.load_from_file(ProjectSettings.globalize_path(texture.resource_path))
		if image == null or image.get_size() != Vector2i(original.albedo_texture.get_size()):
			return ERR_INVALID_DATA
		image.convert(Image.FORMAT_RGB8)
		# Use an oversampled source for the transfer, especially for the
		# small part of the launcher's paint used by the flying missiles.
		var width := maxi(1024, size * 2) if atlas else size
		image.resize(width, width, Image.INTERPOLATE_CUBIC)
		maps.append(image)
	if atlas:
		maps = atlas.transfer(maps, size)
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
