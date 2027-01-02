extends SceneTree

## Pack the Blender spans as one opaque surface each. The steel is sampled
## in metres, so the transfer field needs no extra UVs or lightmap atlas.
const ROOT := "res://resources/meshes/fractured_wasteland/"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Expected -- <bake directory> [output directory] [parts ...]")
		quit(1)
		return
	var destination := args[1] if args.size() > 1 else ROOT
	DirAccess.make_dir_recursive_absolute(destination)
	var parts := args.slice(2) if args.size() > 2 else PackedStringArray(["broken_span", "fallen_span", "anchor"])
	for part in parts:
		if not _pack(args[0].path_join(part), destination.path_join(part + ".res")):
			push_error("Missing or invalid span bake for " + part)
			quit(1)
			return
	quit()


func _pack(source: String, path: String) -> bool:
	var file := FileAccess.open(source + ".bin", FileAccess.READ)
	if not file or file.get_line() != "Service":
		return false
	var count := file.get_32()
	var length := file.get_32()
	var light := FileAccess.get_file_as_bytes(source + "-0.rgba")
	if not count or light.size() != count * 4 or file.get_length() - file.get_position() != count * 48 + length * 4:
		return false
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL]:
		var points := PackedVector3Array()
		for i in count:
			points.append(Vector3(file.get_float(), file.get_float(), file.get_float()))
		arrays[channel] = points
	var colors := PackedColorArray()
	for i in count:
		colors.append(Color(file.get_float(), file.get_float(), file.get_float(), file.get_float()))
	# Use vertex alpha for metalness. No UV2 stream at runtime.
	for i in count:
		colors[i].a = file.get_float()
		file.get_float()
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_CUSTOM0] = light
	arrays[Mesh.ARRAY_INDEX] = file.get_buffer(length * 4).to_int32_array()
	var span := ArrayMesh.new()
	span.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	print(path, " ", span.get_aabb(), " ", length / 3, " triangles")
	return ResourceSaver.save(span, path, ResourceSaver.FLAG_COMPRESS) == OK
