extends SceneTree

## Export the actual imported corner order, then pack Blender's diffuse transfer.
## See docs/tower-lighting.md. Inputs and outputs use metres and Godot Y up.
const ROOT := "res://resources/meshes/upgrade_tower/"
const SOLIS_ROOT := "res://resources/meshes/home_tower/"
const SOLIS_PARTS := {
	"structure": ^"Structure", "approach": ^"Approach", "horizon": ^"Horizon",
	"relay": ^"Relay", "station": ^"ServiceWorks",
}
const SOLIS_COVER := 45.0
const Density := preload("res://scripts/materials/texel_density.gd")
const HULLS := {
	"structure": preload("res://assets/3dmodels/world/upgrade_tower.glb"),
	"approach": preload("res://assets/3dmodels/world/upgrade_tower_mid.glb"),
	"horizon": preload("res://assets/3dmodels/world/upgrade_tower_far.glb"),
}
const PARTS := ["structure", "approach", "horizon", "relay", "bonus_radar", "bonus_radar_far"]
const STEEL := preload("res://assets/materials/tower_steel.tres")
const SOLAR := preload("res://assets/materials/tower_solar.tres")


func _source(part: String) -> ArrayMesh:
	if not HULLS.has(part):
		return load(ROOT + part + ".res") as ArrayMesh
	var model := HULLS[part].instantiate() as MeshInstance3D
	var mesh := model.mesh as ArrayMesh
	model.free()
	return mesh


func _finish(part: String, source: ArrayMesh, i: int) -> Material:
	if HULLS.has(part):
		if i == 1:
			return STEEL
		if i == 2 and part != "horizon":
			return SOLAR
	return source.surface_get_material(i)


func _export(part: String, source: ArrayMesh, folder: String, pose := Transform3D.IDENTITY) -> void:
	var file := FileAccess.open(folder.path_join(part + ".bin"), FileAccess.WRITE)
	for i in source.get_surface_count():
		var a := source.surface_get_arrays(i)
		var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var colors: PackedColorArray = a[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		if pose != Transform3D.IDENTITY:
			# Solis mounts the relay and the trimmed hull at an angle to the bay.
			points = pose * points
			for j in normals.size():
				normals[j] = pose.basis * normals[j]
		var surface := _finish(part, source, i)
		file.store_line(surface.resource_name if surface else "Service")
		file.store_32(points.size())
		file.store_32(indices.size())
		file.store_buffer(points.to_byte_array())
		file.store_buffer(normals.to_byte_array())
		file.store_buffer(colors.to_byte_array())
		if not HULLS.has(part):
			var finish: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
			file.store_buffer(finish.to_byte_array())
		file.store_buffer(indices.to_byte_array())
	file.close()


func _pack(part: String, source: ArrayMesh, folder: String, destination: String, solis: bool) -> bool:
	var channels := 1 if solis or part.begins_with("bonus_radar") else 2
	# The station already carries the gate and workshop in CUSTOM0.
	var slot := Mesh.ARRAY_CUSTOM1 if part == "station" else Mesh.ARRAY_CUSTOM0
	var surfaces := source._get_surfaces()
	var output := ArrayMesh.new()
	output.resource_name = source.resource_name
	for i in source.get_surface_count():
		var finish := _finish(part, source, i)
		if finish and finish != STEEL and finish != SOLAR:
			continue
		if source.surface_get_format(i) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES:
			push_error("Light transfer expects uncompressed UVs on " + part)
			return false
		var a := source.surface_get_arrays(i)
		var path := folder.path_join("%s-%d" % [part, i])
		var count: int = a[Mesh.ARRAY_VERTEX].size()
		for channel in channels:
			var buffer := FileAccess.get_file_as_bytes(path + ("-bonus" if channel else "") + ".rgba")
			if buffer.size() != count * 4:
				push_error("Missing or mismatched light data for " + path)
				return false
			a[slot + channel] = buffer
		if part == "approach" and finish == SOLAR:
			# The simplified panels are wider than their UV islands. Their
			# authored area-weighted median is 23.51 texels/m with SOLAR.
			# Always start from the authored islands, even on a Solis rebake.
			var panels := _source(part).surface_get_arrays(i) if solis else a
			if panels[Mesh.ARRAY_VERTEX] != a[Mesh.ARRAY_VERTEX]:
				push_error("Solar panel layout has changed on " + part)
				return false
			var uv: PackedVector2Array = panels[Mesh.ARRAY_TEX_UV]
			for j in uv.size():
				uv[j] *= Density.WORLD / 23.51
			a[Mesh.ARRAY_TEX_UV] = uv
		if finish:
			surfaces[i]["material"] = finish
		# Replace only the attribute stream in Godot's ArrayMesh storage.
		# Re-encoding packed normals and tangents on each bake causes drift.
		var attributes := ArrayMesh.new()
		attributes.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var packed := attributes._get_surfaces()[0] as Dictionary
		surfaces[i]["attribute_data"] = packed["attribute_data"]
		surfaces[i]["format"] = packed["format"]
	output._set_surfaces(surfaces)
	var path := destination.path_join(part + ".res")
	return ResourceSaver.save(output, path, ResourceSaver.FLAG_COMPRESS) == OK


func _pack_contact(folder: String, destination: String) -> bool:
	var width := roundi(SOLIS_COVER * Density.WORLD)
	var data := FileAccess.get_file_as_bytes(folder.path_join("contact.rgba"))
	if data.size() != width * width * 4:
		push_error("Missing or mismatched Solis ground contact")
		return false
	var image := Image.create_from_data(width, width, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	var cover := ImageTexture.create_from_image(image)
	return ResourceSaver.save(cover, destination.path_join("contact.res"), ResourceSaver.FLAG_COMPRESS) == OK


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or args[0] not in ["export", "pack", "export-solis", "pack-solis"]:
		push_error("Expected -- export|pack|export-solis|pack-solis <bake directory> [output directory]")
		quit(1)
		return
	var solis := args[0].ends_with("-solis")
	var exporting := args[0].begins_with("export")
	var destination := args[2] if args.size() > 2 else (SOLIS_ROOT if solis else ROOT)
	DirAccess.make_dir_recursive_absolute(args[1])
	# Both assemblies have matching corner counts but different occluders.
	var contact_info := args[1].path_join("contact.txt")
	if (FileAccess.file_exists(contact_info) and not solis) \
			or (solis and FileAccess.file_exists(args[1].path_join("bonus_radar.bin"))) \
			or (solis and not exporting and not FileAccess.file_exists(contact_info)):
		push_error("Keep Solis and upgrade tower bakes in separate directories")
		quit(1)
		return
	var home: Node
	if solis and exporting:
		home = load("res://scenes/world/home_tower.tscn").instantiate()
		var meta := FileAccess.open(contact_info, FileAccess.WRITE)
		meta.store_line("%s %s" % [SOLIS_COVER, Density.WORLD])
		meta.close()
	var ok := true
	for part: String in (SOLIS_PARTS.keys() if solis else PARTS):
		var source := load(SOLIS_ROOT + part + ".res") as ArrayMesh if solis else _source(part)
		if exporting:
			var pose := Transform3D.IDENTITY
			if home:
				var node := home.get_node("OutpostVisual").get_node(SOLIS_PARTS[part]) as MeshInstance3D
				pose = node.transform
			_export(part, source, args[1], pose)
		elif not _pack(part, source, args[1], destination, solis):
			ok = false
			break
		print(args[0], " ", part)
	if home:
		home.free()
	if solis and not exporting and ok:
		ok = _pack_contact(args[1], destination)
	quit(0 if ok else 1)
