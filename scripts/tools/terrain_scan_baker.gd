extends SceneTree

## Offline packing shared by the terrain scan tools. Each entry maps the
## Quixel scan directory to its baked tile width at the dune texel density.
const SOURCE_SIZE := 256


func bake(output: String, scans: Dictionary[String, int]) -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Expected the directory containing the resized 256 px scans")
		quit(1)
		return
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	if error != OK:
		push_error("Cannot create %s (%s)" % [output, error_string(error)])
		quit(1)
		return
	for scan in scans:
		if not _pack(args[0], scan, output.path_join(scan.to_lower()), scans[scan]):
			quit(1)
			return
	quit()


func _pack(folder: String, scan: String, target: String, width: int) -> bool:
	var id := scan.rsplit("_", true, 1)[1]
	var prefix := folder.path_join(scan).path_join("%s_%d_" % [id, SOURCE_SIZE])
	var maps: Dictionary[String, Image] = {}
	var size := Vector2i.ZERO
	for channel: String in ["Albedo", "Displacement", "Normal", "Roughness", "AO"]:
		var path := prefix + channel + ".png"
		var image := Image.load_from_file(path)
		# The eroded cliff scan is 2:1. Keep its native aspect and require
		# every packed channel to line up with the albedo texels.
		if image != null and channel == "Albedo":
			size = image.get_size()
		if image == null or size.x != SOURCE_SIZE or image.get_size() != size:
			push_error("Missing or wrong-sized map: " + path)
			return false
		maps[channel] = image

	# Keep color separate from the linear normal, roughness and occlusion
	# data. Displacement only guides erosion and sand cover in the shader.
	var color := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var surface := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	for y in size.y:
		for x in size.x:
			var albedo := maps["Albedo"].get_pixel(x, y)
			albedo.a = maps["Displacement"].get_pixel(x, y).r
			color.set_pixel(x, y, albedo)
			var normal := maps["Normal"].get_pixel(x, y)
			surface.set_pixel(x, y, Color(normal.r, normal.g,
				maps["Roughness"].get_pixel(x, y).r, maps["AO"].get_pixel(x, y).r))
	return _save(color, target + "_color", width) and _save(surface, target + "_surface", width)


func _save(image: Image, target: String, width: int) -> bool:
	if width != SOURCE_SIZE:
		# Filter across all four wrap seams before extracting the centre tile.
		var size := image.get_size()
		var scaled := Vector2i(width, roundi(float(width) * size.y / size.x))
		var padded := Image.create(size.x * 3, size.y * 3, false, image.get_format())
		for x in 3:
			for y in 3:
				padded.blit_rect(image, Rect2i(Vector2i.ZERO, size), Vector2i(x, y) * size)
		padded.resize(scaled.x * 3, scaled.y * 3, Image.INTERPOLATE_LANCZOS)
		image = padded.get_region(Rect2i(scaled, scaled))
	image.generate_mipmaps()
	var tile := ImageTexture.create_from_image(image)
	tile.resource_name = target.get_file()
	var path := target + ".res"
	var error := ResourceSaver.save(tile, path, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Cannot save %s (%s)" % [path, error_string(error)])
		return false
	print("Packed ", path, " ", image.get_size())
	return true
