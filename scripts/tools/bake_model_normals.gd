extends SceneTree

## Standalone meshes bypass GLB import. Run after regenerating those assets:
## godot --headless --script res://scripts/tools/bake_model_normals.gd
const SmoothNormals := preload("res://scripts/materials/smooth_normals.gd")
const DIRECTORIES := [
	"res://resources/meshes/glider_skin",
	"res://resources/meshes/vfx",
	"res://resources/meshes/salt_flats",
	"res://assets/3dmodels/world/badlands",
]


func _initialize() -> void:
	var count := 0
	for directory: String in DIRECTORIES:
		for file in DirAccess.get_files_at(directory):
			# The cliff fitter reads these two ordered profiles as data.
			# Reindexing them would remove their repeated closing columns.
			if not file.ends_with(".res") or file == "sandstone_courses.res":
				continue
			if directory.ends_with("/vfx") and not file.begins_with("thruster_"):
				continue
			var path := directory.path_join(file)
			var source := load(path) as ArrayMesh
			if not source: # Skeleton bind poses live beside the player meshes.
				continue
			var mesh := SmoothNormals.bake(source)
			for key in source.get_meta_list():
				mesh.set_meta(key, source.get_meta(key))
			if source.has_meta(&"shadow_indices") and not _remap_shadow(source, mesh):
				push_error("Missing shadow vertex in " + path)
				quit(1)
				return
			if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
				push_error("Could not bake " + path)
				quit(1)
				return
			count += 1
	print("Baked %.1f degree Auto Smooth into %d standalone models." % [SmoothNormals.ANGLE_DEGREES, count])
	quit()


# Badlands uses a separate coarse outline for the shadow cascades. Its
# vertices can reference any of the new corners at the same position.
func _remap_shadow(source: ArrayMesh, mesh: ArrayMesh) -> bool:
	var before: PackedVector3Array = source.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var after: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var lookup: Dictionary[Vector3, int] = {}
	for i in after.size():
		lookup[after[i]] = i
	var ids := PackedInt32Array()
	for index: int in source.get_meta(&"shadow_indices"):
		var p := before[index]
		if not lookup.has(p):
			return false
		ids.append(lookup[p])
	mesh.set_meta(&"shadow_indices", ids)
	return true
