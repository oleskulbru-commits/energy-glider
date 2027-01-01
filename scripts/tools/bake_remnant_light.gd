extends SceneTree

## Rebuild from the project root, using the same scratch directory for each step.
## godot --headless --script scripts/tools/bake_remnant_light.gd -- export
## blender -b --factory-startup --python scripts/tools/bake_remnant_light.py
## godot --headless --script scripts/tools/bake_remnant_light.gd -- pack
const Site := preload("res://scripts/test/terraforming/site.gd")
const Field := preload("res://scripts/test/terraforming/light_field.gd")
const BUILDERS := [
	preload("res://scripts/test/terraforming/biodome.gd"),
	preload("res://scripts/test/terraforming/utilities.gd"),
	preload("res://scripts/test/terraforming/canyon_waterworks.gd"),
	preload("res://scripts/test/terraforming/evaporation_fields.gd"),
]
const FAMILIES := ["dome","utility","canyon","salt"]
const TEMP := "res://.godot/remnant_bake/"
const ASSETS := "res://resources/meshes/terraforming/"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["export","pack"]:
		printerr("Expected export or pack")
		quit(1)
		return
	var packing := args[0] == "pack"
	DirAccess.make_dir_recursive_absolute(ASSETS if packing else TEMP)
	for family in BUILDERS.size():
		for style in 3:
			var name := "%s_%d" % [FAMILIES[family],style]
			if packing:
				if not _pack(family, style, name):
					printerr("Invalid or missing bake for ", name)
					quit(1)
					return
			else:
				_export(family, style, name)
	quit()


func _prototype(family: int, style: int) -> Site:
	var site := Site.new(style)
	site.bed.source = func(_x: float, _z: float) -> float: return 0.0
	BUILDERS[family].new().build(site)
	return site


func _export(family: int, style: int, name: String) -> void:
	var site := _prototype(family,style)
	var positions := PackedVector3Array()
	var faces := PackedInt32Array()
	var reflectance := PackedFloat32Array()
	for title in site.parts:
		# Thin glass transmits sky. The bed is already a light source.
		if title == Site.GLASS or title == Site.SAND:
			continue
		var part := site.parts[title]
		var ids: PackedInt32Array = part[Mesh.ARRAY_INDEX]
		var colors: PackedColorArray = part[Mesh.ARRAY_COLOR]
		var tags: PackedVector2Array = part[Mesh.ARRAY_TEX_UV2]
		var offset := positions.size()
		positions.append_array(part[Mesh.ARRAY_VERTEX])
		for i in range(0,ids.size(),3):
			var k := ids[i]
			if title == Site.MINERALS and tags[k].x == 3.0:
				continue
			for j in 3:
				faces.append(ids[i+j]+offset)
			reflectance.append(colors[k].srgb_to_linear().get_luminance())
	var output := FileAccess.open(TEMP+name+".meshbin",FileAccess.WRITE)
	output.store_32(positions.size())
	output.store_32(reflectance.size())
	output.store_buffer(positions.to_byte_array())
	output.store_buffer(faces.to_byte_array())
	output.store_buffer(reflectance.to_byte_array())
	print(name, " triangles ",reflectance.size(), " bounds ",_bounds(positions))


func _bounds(points: PackedVector3Array) -> AABB:
	var bounds := AABB(points[0],Vector3.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	return bounds


func _pack(family: int, style: int, name: String) -> bool:
	var file := FileAccess.open(TEMP+name+".volume",FileAccess.READ)
	if not file:
		return false
	var size := Vector3i(file.get_32(),file.get_32(),file.get_32())
	var field := Field.new()
	if family == Site.SALT and style != 2:
		field.gates = _prototype(family,style).gates
	field.origin = Vector3(file.get_float(),file.get_float(),file.get_float())
	field.spacing = Vector3(file.get_float(),file.get_float(),file.get_float())
	var stride := size.x*size.y*4
	if mini(size.x, mini(size.y, size.z)) < 2 or file.get_length() != 36+stride*size.z:
		return false
	for z in size.z:
		field.slices.append(Image.create_from_data(size.x,size.y,false,Image.FORMAT_RGBA8,file.get_buffer(stride)))
	print(name, " probes ",size)
	return ResourceSaver.save(field,ASSETS+name+".res",ResourceSaver.FLAG_COMPRESS) == OK
