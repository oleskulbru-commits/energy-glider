extends SceneTree

## Run with -- export <folder>, trace with bake_fractured_light.py in
## background Blender, then -- pack <folder>. No live biome or save required.
const Exporter := preload("res://scripts/tools/bake_canyon_light.gd")
const Kit := preload("res://scripts/test/procedural_fractured_outcrops.gd")
const Course := preload("res://scripts/test/fractured_combat_outcrops.gd")
const Light := preload("res://scripts/test/fractured_light.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] not in ["export", "pack"]:
		printerr("Expected -- export|pack <folder>")
		quit(1)
		return
	quit(0 if _run(args[1], args[0] == "export") else 1)


func _run(folder: String, exporting: bool) -> bool:
	var short := Kit.new()
	var combat := Course.new()
	var meshes: Array[ArrayMesh] = []
	for i in 4:
		meshes.append(short._model(i))
	for i in 4:
		meshes.append(combat._model(i))
	meshes.append(combat.gravel())
	for kind in 2:
		meshes.append(Kit.Abyss.DeepRock.new(819 + kind).build(kind, null, short._lighting))

	var light := Light.new()
	for i in meshes.size():
		var path := folder.path_join("chip%d" % i)
		if exporting:
			if not Exporter.write_sandstone(path, Transform3D.IDENTITY, meshes[i].surface_get_arrays(0), ""):
				return false
		else:
			var data := FileAccess.get_file_as_bytes(path + "-0.rgba")
			if data.size() != 4 * meshes[i].surface_get_array_len(0):
				push_error("Missing or mismatched transfer for " + path)
				return false
			light.chips.append(data)
	if exporting:
		return _export_sites(folder)
	light.plates = _profile(folder.path_join("plates.vec4"))
	light.formations = _profile(folder.path_join("formations.vec4"))
	if light.plates.size() != 6 or light.formations.size() != 12:
		push_error("Missing plate or formation profile")
		return false
	for i in 2:
		var cover := FileAccess.get_file_as_bytes(folder.path_join("site%d.cover" % i))
		if cover.size() != Light.SIDE * Light.SIDE:
			push_error("Missing formation footprint")
			return false
		light.cover.append(cover)
	return ResourceSaver.save(light, Light.PATH, ResourceSaver.FLAG_COMPRESS) == OK


func _profile(path: String) -> PackedVector4Array:
	var values := FileAccess.get_file_as_bytes(path).to_float32_array()
	var profile := PackedVector4Array()
	if values.size() % 4 == 0:
		for i in range(0, values.size(), 4):
			profile.append(Vector4(values[i], values[i + 1], values[i + 2], values[i + 3]))
	return profile


func _export_sites(folder: String) -> bool:
	var placement := Transform3D(Basis.from_scale(Vector3(10, 9, 7)), Vector3.ZERO)
	var ground := func(_p: Vector3) -> float: return 0.0
	for i in 4:
		var form := Course.Weathered.new(0)
		if i < 2:
			form.add_site(placement, 551 + i * 137, true, ground)
		else:
			form.add_teeth(placement, 551 + i * 137, ground)
		form.prepare_surface(0.13)
		var path := folder.path_join("site%d" % i)
		if not Exporter.write_sandstone(path, Transform3D.IDENTITY, form._surface, ""):
			return false
		var file := FileAccess.open(path + ".tones", FileAccess.WRITE)
		if not file:
			return false
		file.store_buffer(form._surface[Mesh.ARRAY_TEX_UV].to_byte_array())
	return true
