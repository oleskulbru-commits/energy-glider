extends "res://scripts/tools/bake_tower_light.gd"

## The pump and pier have a single finish and one lighting stream each.
## Run export, Blender and pack as described in docs/biomes/salt-flats.md.
const WORKS := "res://resources/meshes/salt_flats/"
const CRUST := preload("res://assets/materials/salt_flats/salt_covered_mud_wb2jfbalw_color.res")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or args[0] not in ["export", "pack"]:
		push_error("Expected -- export|pack <bake directory> [output directory]")
		quit(1)
		return
	var destination := args[2] if args.size() > 2 else WORKS
	DirAccess.make_dir_recursive_absolute(args[1])
	for part: String in ["pump_station", "broken_pier"]:
		var source := load(WORKS + part + ".res") as ArrayMesh
		var bounds := source.get_aabb()
		var extent := Vector2(bounds.size.x, bounds.size.z) + Vector2.ONE * 8.0
		var pixels := Vector2i((extent * Density.WORLD).ceil())
		var path := args[1].path_join(part)
		if args[0] == "export":
			_export(part, source, args[1])
			var file := FileAccess.open(path + ".grid", FileAccess.WRITE)
			file.store_32(pixels.x)
			file.store_32(pixels.y)
			file.store_float(Density.WORLD)
			file.store_float(bounds.get_center().x)
			file.store_float(bounds.get_center().z)
			file.close()
		elif not _pack(part, source, args[1], destination, 1) or not _bed(
				path + ".bed", pixels, destination.path_join(part + "_bed.res")):
			push_error("Failed to pack " + part)
			quit(1)
			return
		print(args[0], " ", part, " ", pixels)
	quit()


func _bed(path: String, pixels: Vector2i, target: String) -> bool:
	var mask := FileAccess.get_file_as_bytes(path)
	if mask.size() != 2 * pixels.x * pixels.y:
		return false
	var scan := CRUST.get_image()
	if scan.is_compressed():
		scan.decompress()
	var bed := Image.create_empty(pixels.x, pixels.y, false, Image.FORMAT_RGBA8)
	for y in pixels.y:
		for x in pixels.x:
			var i := 2 * (x + y * pixels.x)
			if mask[i] == 0 and mask[i + 1] == 0:
				continue
			# Keep the bed grain visible through a broken fringe of pale salt.
			var grain := scan.get_pixel(x % scan.get_width(), posmod(-y - 1, scan.get_height()))
			var shade := mask[i] / 255.0
			var fringe := mask[i + 1] / 255.0 * smoothstep(0.26, 0.56, grain.a)
			var salt := fringe * (1.0 - shade)
			var alpha := shade + salt
			if alpha < 0.003:
				continue
			var chalk := grain.srgb_to_linear() * 2.12 + Color(0.17, 0.18, 0.19)
			var color := (chalk * (salt / alpha)).linear_to_srgb()
			color.a = alpha
			bed.set_pixel(x, y, color)
	return ResourceSaver.save(ImageTexture.create_from_image(bed), target, ResourceSaver.FLAG_COMPRESS) == OK
