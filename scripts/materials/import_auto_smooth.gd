@tool
extends EditorScenePostImport

## Bake Auto Smooth in the import cache. Animated characters keep their skin and
## shared meshes stay shared, including the missile launcher's projectiles.
const SmoothNormals := preload("res://scripts/materials/smooth_normals.gd")


func _post_import(scene: Node) -> Object:
	var models := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		models.append(scene)
	var baked: Dictionary[ArrayMesh, ArrayMesh] = {}
	for model: MeshInstance3D in models:
		var mesh := model.mesh as ArrayMesh
		if mesh == null:
			continue
		if not baked.has(mesh):
			baked[mesh] = SmoothNormals.bake(mesh)
		model.mesh = baked[mesh]
	return scene
