extends MeshInstance3D

## Embedded scene meshes have no importer. Share one baked copy across
## all instances of the same projectile.
const SmoothNormals := preload("res://scripts/materials/smooth_normals.gd")
static var _meshes: Dictionary[ArrayMesh, ArrayMesh] = {}


func _ready() -> void:
	var source := mesh as ArrayMesh
	if not source:
		return
	if not _meshes.has(source):
		_meshes[source] = SmoothNormals.bake(source)
	mesh = _meshes[source]
