extends SceneTree

## Rebuild after exporting a new solar_panel.res. Keep the original for the
## accordion fold, where adjacent joints use very different horizontal scales.
const SOURCE := preload("res://resources/meshes/glider_skin/solar_panel.res")
const OUT := "res://resources/meshes/glider_skin/solar_panel_open.res"
const DIVISIONS := 8


func _initialize() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(SOURCE.surface_get_material(0))
	var data := SOURCE.surface_get_arrays(0)
	var faces: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	for f in range(0, faces.size(), 3):
		var triangle := faces.slice(f, f + 3)
		for row in DIVISIONS:
			for col in DIVISIONS - row:
				_vertex(surface, data, triangle, col, row)
				_vertex(surface, data, triangle, col + 1, row)
				_vertex(surface, data, triangle, col, row + 1)
				if col + row < DIVISIONS - 1:
					_vertex(surface, data, triangle, col + 1, row)
					_vertex(surface, data, triangle, col + 1, row + 1)
					_vertex(surface, data, triangle, col, row + 1)
	surface.index()
	surface.generate_tangents()
	var mesh := surface.commit()
	var err := ResourceSaver.save(mesh, OUT, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Cannot save open sail: " + error_string(err))
	else:
		print("Open sail: ", mesh.surface_get_array_len(0), " vertices, ",
				mesh.surface_get_array_index_len(0) / 3, " triangles")
	quit(err)


func _vertex(surface: SurfaceTool, data: Array, triangle: PackedInt32Array, x: int, y: int) -> void:
	var bary := Vector3(DIVISIONS - x - y, x, y) / DIVISIONS
	var p := Vector3.ZERO
	var n := Vector3.ZERO
	var uv := Vector2.ZERO
	var influences: Dictionary[int, float] = {}
	for i in 3:
		if bary[i] == 0.0:
			continue
		var index := triangle[i]
		p += data[Mesh.ARRAY_VERTEX][index] * bary[i]
		n += data[Mesh.ARRAY_NORMAL][index] * bary[i]
		uv += data[Mesh.ARRAY_TEX_UV][index] * bary[i]
		for j in range(index * 4, index * 4 + 4):
			var weight: float = data[Mesh.ARRAY_WEIGHTS][j] * bary[i]
			if weight > 0.0:
				var bone: int = data[Mesh.ARRAY_BONES][j]
				influences[bone] = influences.get(bone, 0.0) + weight
	assert(influences.size() <= 4)
	var bones := PackedInt32Array(influences.keys())
	var weights := PackedFloat32Array(influences.values())
	bones.resize(4)
	weights.resize(4)
	surface.set_bones(bones)
	surface.set_weights(weights)
	surface.set_normal(n.normalized())
	surface.set_uv(uv)
	# Rest coordinates in metres keep the wind and anchors stable when skinned.
	surface.set_uv2(Vector2(0.014 - p.x, p.y))
	surface.add_vertex(p)
