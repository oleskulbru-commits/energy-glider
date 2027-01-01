extends "res://scripts/tools/bake_tower_light.gd"

## The salt kit is generated in Godot. Export the actual smoothed geometry
## and keep the traced transfer in the same vertex order for every seed.
const Deposits := preload("res://scripts/test/salt_flats_rocks.gd")
const Exporter := preload("res://scripts/tools/bake_canyon_light.gd")
const Bake := preload("res://scripts/test/salt_flats_light.gd")
const WORKS := "res://resources/meshes/salt_flats/"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] not in ["export", "pack"]:
		printerr("Expected -- export|pack <bake directory>")
		quit(1)
		return
	quit(0 if _run(args[1], args[0] == "export") else 1)


func _run(folder: String, exporting: bool) -> bool:
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return false
	var bake := Bake.new()
	for kind in Deposits.NAMES.size():
		var path := folder.path_join("salt_" + Deposits.NAMES[kind])
		var mesh := Deposits._model(kind).finish(null, 0.16 if kind >= Deposits.SPUR else 0.055)
		var box := mesh.get_aabb()
		var pad := clampf(box.size.y * 0.60, 0.25, 4.0)
		box.position -= Vector3(pad, 0.0, pad)
		box.size += Vector3(2.0 * pad, 0.0, 2.0 * pad)
		var side := Bake.Contacts.SIDE
		if exporting:
			var layout := "%d %f %f %f %f" % [side, box.position.x, box.position.z, box.size.x, box.size.z]
			if not Exporter.write_sandstone(path, Transform3D.IDENTITY, mesh.surface_get_arrays(0),
					layout, Color(0.81, 0.77, 0.71)):
				return false
		else:
			var data := FileAccess.get_file_as_bytes(path + "-0.rgba")
			var mask := FileAccess.get_file_as_bytes(path + ".cover")
			if data.size() != 4 * mesh.surface_get_array_len(0) or mask.size() != side * side:
				push_error("Missing or mismatched lighting for " + path)
				return false
			bake.transfer.append(data)
			bake.boxes.append(box)
			bake.cover.append(mask)
	for part in ["east_gauge", "west_gauge"]:
		var gauge := load(WORKS + part + ".res") as ArrayMesh
		if exporting:
			_export(part, gauge, folder)
		elif not _pack(part, gauge, folder, WORKS, 1):
			return false
	return exporting or ResourceSaver.save(bake, Bake.PATH, ResourceSaver.FLAG_COMPRESS) == OK
