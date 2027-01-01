extends SceneTree

## Convert Blender's offline export into a single preloadable, CPU-only library.
const Fittings := preload("res://scripts/test/terraforming/fittings.gd")
const SOURCE := "res://.godot/remnant_bake/fittings.bin"
const DEST := "res://resources/meshes/terraforming/fittings.res"


func _initialize() -> void:
	var file := FileAccess.open(SOURCE, FileAccess.READ)
	if not file:
		push_error("Run model_remnants.py in Blender first")
		quit(1)
		return
	var kit := Fittings.new()
	while file.get_position() < file.get_length():
		var length := file.get_32()
		var count := file.get_32()
		var corners := file.get_32()
		if length == 0 or count == 0 or corners == 0 or corners % 3 or (
				file.get_position() + length + count*56 + corners*4 > file.get_length()):
			push_error("Damaged remnant export")
			quit(1)
			return
		var key := StringName(file.get_buffer(length).get_string_from_utf8())
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = file.get_buffer(count*12).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = file.get_buffer(count*12).to_vector3_array()
		arrays[Mesh.ARRAY_TEX_UV] = file.get_buffer(count*8).to_vector2_array()
		arrays[Mesh.ARRAY_COLOR] = file.get_buffer(count*16).to_color_array()
		arrays[Mesh.ARRAY_TEX_UV2] = file.get_buffer(count*8).to_vector2_array()
		arrays[Mesh.ARRAY_INDEX] = file.get_buffer(corners*4).to_int32_array()
		kit.modules[key] = arrays
	if kit.modules.is_empty() or ResourceSaver.save(kit, DEST, ResourceSaver.FLAG_COMPRESS) != OK:
		push_error("Could not pack remnant kit")
		quit(1)
		return
	print("Packed ", kit.modules.size(), " Blender modules")
	quit()
