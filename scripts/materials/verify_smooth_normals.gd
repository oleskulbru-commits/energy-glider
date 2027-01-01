extends SceneTree

## godot --headless --script res://scripts/materials/verify_smooth_normals.gd
const SmoothNormals := preload("res://scripts/materials/smooth_normals.gd")
const Talus := preload("res://scripts/test/badlands_talus.gd")
var _failed := false


func _initialize() -> void:
	for degrees in [15.0, 29.99, 30.0, 30.01, 45.0, 90.0, 155.0]:
		_check_fold(degrees)
	_check_material_seam(20.0)
	_check_material_seam(90.0)
	_check_procedural_rocks()
	_check_model(preload("res://resources/meshes/glider_skin/body.res"), "Rider", true)
	_check_model(preload("res://resources/meshes/glider_skin/gliderboard.res"), "Board", false)
	for drone in ["missile", "laser", "gun"]:
		for part in ["hull", "module"]:
			var path := "res://resources/meshes/enemies/rebel/%s_%s.res" % [drone, part]
			_check_model(load(path), drone + " " + part, false)
	for scene: PackedScene in [
		preload("res://assets/3dmodels/enemies/crawler/crawler_animated_v001.glb"),
		preload("res://assets/3dmodels/enemies/leaper/leaper_animated_v001.glb"),
		preload("res://assets/3dmodels/enemies/drones/Rebel_Drone_Body_v001.glb"),
	]:
		var model := scene.instantiate()
		var part := model.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
		_check_model(part.mesh, part.name, part.skin != null)
		model.free()
	if not _failed:
		print("30 degree Auto Smooth verification passed.")
	quit(int(_failed))


func _check(value: bool, message: String) -> void:
	if not value:
		_failed = true
		push_error(message)


func _check_fold(degrees: float) -> void:
	# Two equal triangles meet at a split UV seam. The last triangle only
	# touches one corner and the coarse LOD contains just the left triangle.
	var tip := Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(degrees))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3.UP, Vector3.ZERO, Vector3.LEFT,
		Vector3.ZERO, Vector3.UP, tip,
		Vector3.ZERO, Vector3.DOWN, Vector3(-2, 0, 0.2)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		Vector2.ONE, Vector2.RIGHT, Vector2.ZERO,
		Vector2.ZERO, Vector2.DOWN, Vector2.RIGHT,
		Vector2.ZERO, Vector2.DOWN, Vector2.LEFT])
	var lods := {2.0: PackedInt32Array([0, 1, 2])}
	SmoothNormals.smooth_surface(arrays, lods)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var left := Vector3.BACK
	var right := tip.cross(Vector3.UP)
	var expected := (left + right).normalized()
	var join := degrees <= 30.0
	for i in 2:
		_check(normals[ids[i]].is_equal_approx(expected if join else left), "Left fold at %s degrees" % degrees)
		_check(normals[ids[4 - i]].is_equal_approx(expected if join else right), "Right fold at %s degrees" % degrees)
	_check(normals[ids[6]].is_equal_approx(normals[ids[7]]), "Disconnected faces were joined")
	_check(uv[ids[1]] == Vector2.RIGHT and uv[ids[3]] == Vector2.ZERO, "Lost UV seam")
	_check(normals[lods[2.0][1]].is_equal_approx(left), "Smoothing bled between LODs")


func _check_material_seam(degrees: float) -> void:
	var source := ArrayMesh.new()
	var tip := Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(degrees))
	for face in [[Vector3.UP, Vector3.ZERO, Vector3.LEFT], [Vector3.ZERO, Vector3.UP, tip]]:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(face)
		source.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var result := SmoothNormals.bake(source)
	_check(result.get_surface_count() == 2, "Lost material slot")
	var right := tip.cross(Vector3.UP)
	for i in 2:
		var expected := Vector3.BACK if i == 0 else right
		if degrees <= 30.0:
			expected = (Vector3.BACK + right).normalized()
		var arrays := result.surface_get_arrays(i)
		for j in 2:
			var n: Vector3 = arrays[Mesh.ARRAY_NORMAL][arrays[Mesh.ARRAY_INDEX][j]]
			_check(n.dot(expected) > 0.9999, "Material seam at %s degrees" % degrees)


func _check_procedural_rocks() -> void:
	_check_edges(Talus.build_stone(null).surface_get_arrays(0), "Fractured stone")
	var rock := ImporterMesh.from_mesh(Talus.build_sandstone(null))
	var arrays := rock.get_surface_arrays(0)
	_check_edges(arrays, "Sandstone")
	_check(rock.get_surface_lod_count(0) > 0, "Sandstone lost its distant mesh")
	for level in rock.get_surface_lod_count(0):
		arrays[Mesh.ARRAY_INDEX] = rock.get_surface_lod_indices(0, level)
		_check_edges(arrays, "Distant sandstone")


func _check_model(mesh: ArrayMesh, label: String, skinned: bool) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var count := mesh.surface_get_array_len(0)
	_check(arrays[Mesh.ARRAY_TANGENT].size() == 4 * count, label + " lost tangents")
	if skinned:
		_check(arrays[Mesh.ARRAY_WEIGHTS].size() == 4 * count, label + " lost skin weights")
	_check_edges(arrays, label)


func _check_edges(arrays: Array, label: String) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var edges := {}
	var smooth := 0
	var sharp := 0
	var steep := 0
	var gentle := 0
	for i in range(0, ids.size(), 3):
		var a := points[ids[i]]
		var face := (points[ids[i + 2]] - a).cross(points[ids[i + 1]] - a).normalized()
		for j in 3:
			var p := ids[i + j]
			var q := ids[i + (j + 1) % 3]
			var key := [points[q], points[p]]
			if edges.has(key):
				var other: Array = edges[key]
				var angle := rad_to_deg(face.angle_to(other[0]))
				var joined: bool = normals[p] == other[1] and normals[q] == other[2]
				if angle > 1.0 and angle < 29.0:
					gentle += 1
					if joined:
						smooth += 1
				elif angle > 31.0:
					steep += 1
					if not joined:
						sharp += 1
			edges[[points[p], points[q]]] = [face, normals[q], normals[p]]
	# Non-manifold edges can be split even on a fully smoothed model.
	# Check the majority of each group to catch stale import caches.
	_check(smooth * 2 > gentle and sharp * 2 > steep, label + " needs a 30 degree reimport or rebake")
	print("%s: %d smooth bends, %d sharp edges" % [label, smooth, sharp])
