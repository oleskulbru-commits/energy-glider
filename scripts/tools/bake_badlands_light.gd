extends SceneTree

## Export the sculpted and tucked profiles in metres, then pack both
## transfers into the original vertex order. No change to the source assets.
const Rocks := preload("res://scripts/test/badlands_mesa_rocks.gd")
const Beds := preload("res://scripts/test/badlands_cliff_beds.gd")
const Bake := preload("res://scripts/test/badlands_light.gd")
const Export := preload("res://scripts/tools/bake_canyon_light.gd")
const TARGET := "res://resources/meshes/badlands/lighting.res"


func _export(path: String, pose: Transform3D, arrays: Array, box: AABB, wall: bool) -> bool:
	var layout := "%d %f %f %f %f" % [Bake.SIDE, box.position.x, box.position.z, box.size.x, box.size.z]
	if not Export.write_sandstone(path, pose, arrays, layout):
		return false
	if not wall:
		return true
	# Both shoulders share a centre. The shader chooses each half separately.
	arrays[Mesh.ARRAY_VERTEX] = Rocks.wall_points(arrays, 3)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var packed: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in normals.size():
		var c := packed[i]
		normals[i] = (Vector3(c.r, c.g, c.b) * 2.0 - Vector3.ONE).normalized()
	return Export.write_sandstone(path + "_folded", pose, arrays, layout)


func _pack(bake: Bake, id: int, path: String, arrays: Array) -> bool:
	for channel in (2 if Rocks.is_wall(id) else 1):
		var base := path + ("_folded" if channel else "")
		var light := FileAccess.get_file_as_bytes(base + "-0.rgba")
		var cover := FileAccess.get_file_as_bytes(base + ".cover")
		if light.size() != 4 * arrays[Mesh.ARRAY_VERTEX].size() or cover.size() != Bake.SIDE * Bake.SIDE:
			push_error("Missing or mismatched light bake for " + base)
			return false
		arrays[Mesh.ARRAY_CUSTOM0 + channel] = light
		if channel:
			bake.folded[id] = cover
		else:
			bake.coverage.append(cover)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	bake.attributes.append(mesh._get_surfaces()[0].attribute_data)
	return true


func _courses(bake: Bake, folder: String, exporting: bool) -> bool:
	# These repeating cliff strips are bent along the contour at runtime.
	# Reconstruct outward normals from each cross-section before tracing.
	for family in [Beds.BED, Beds.CROWN]:
		var path := folder.path_join("mesa_course_%d" % family)
		var arrays := Beds.COURSES.surface_get_arrays(family)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if exporting:
			var normals := PackedVector3Array()
			for i in points.size():
				var row := i % Beds.ROWS
				var a := i if row == 0 else i - 1
				var b := i if row == Beds.ROWS - 1 else i + 1
				normals.append(Vector3.RIGHT.cross(points[b] - points[a]).normalized())
			arrays[Mesh.ARRAY_NORMAL] = normals
			var pose := Transform3D(Basis.from_scale(Vector3(8, 12, 6)), Vector3.ZERO)
			if not Export.write_sandstone(path, pose, arrays, "33 -8 -10 112 26"):
				return false
		else:
			var data := FileAccess.get_file_as_bytes(path + "-0.rgba")
			if data.size() != 4 * points.size():
				push_error("Missing cliff strip lighting for " + path)
				return false
			var profile := PackedColorArray()
			for i in range(0, data.size(), 4):
				profile.append(Color.from_rgba8(data[i], data[i + 1], data[i + 2], maxi(1, data[i + 3])))
			# The last column and first are the same cut in the rock.
			for i in Beds.ROWS:
				profile[i] = profile[i].lerp(profile[i - Beds.ROWS], 0.5)
				profile[i - Beds.ROWS] = profile[i]
			bake.courses.append(profile)
	return true


func _bake(args: PackedStringArray) -> bool:
	if args.size() < 2 or args[0] not in ["export", "pack"]:
		push_error("Expected -- export|pack <bake directory> [output resource]")
		return false
	if DirAccess.make_dir_recursive_absolute(args[1]) != OK:
		return false
	var bake := Bake.new()
	if not _courses(bake, args[1], args[0] == "export"):
		return false
	for id in Rocks.MODELS.size():
		var mesh := Rocks.MODELS[id]
		var path := args[1].path_join("mesa_%02d" % id)
		var scale := Vector3(16, 22, 6) if Rocks.is_wall(id) else Vector3.ONE
		var pose := Transform3D(Basis.from_scale(scale), Vector3.ZERO)
		var box := pose * mesh.get_aabb()
		var pad := clampf(0.48 * box.size.y, 3.5, 17.0)
		box.position -= Vector3(pad, 0.0, pad)
		box.size += Vector3(pad * 2.0, 0.0, pad * 2.0)
		var arrays := mesh.surface_get_arrays(0)
		if args[0] == "export":
			if not _export(path, pose, arrays, box, Rocks.is_wall(id)):
				return false
		else:
			if not _pack(bake, id, path, arrays):
				return false
			bake.bounds.append(pose.affine_inverse() * box)
	print(args[0], " ", Rocks.MODELS.size(), " Badlands meshes")
	if args[0] == "export":
		return true
	var target := args[2] if args.size() > 2 else TARGET
	return DirAccess.make_dir_recursive_absolute(target.get_base_dir()) == OK \
			and ResourceSaver.save(bake, target, ResourceSaver.FLAG_COMPRESS) == OK


func _initialize() -> void:
	quit(0 if _bake(OS.get_cmdline_user_args()) else 1)
