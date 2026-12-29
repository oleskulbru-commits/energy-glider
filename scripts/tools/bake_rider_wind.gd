extends SceneTree

## Run after a mesh re-export with --headless --script res://scripts/tools/bake_rider_wind.gd
## Bake in Eve's bind pose. Cloth shares texture pixels with rigid gear and the
## posed vertices move every frame, so address the weights by vertex index.
const BODY := preload("res://resources/meshes/glider_skin/body.res")
const HEAD := preload("res://resources/meshes/glider_skin/head.res")
const WIDTH := 128
const OUTPUT := "res://assets/materials/rider_wind/"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for mesh: ArrayMesh in [BODY, HEAD]:
		var image := weights(mesh)
		var path := OUTPUT + mesh.resource_path.get_file()
		var texture := ImageTexture.create_from_image(image)
		var err := ResourceSaver.save(texture, path, ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_error("Cannot save %s (%s)" % [path, error_string(err)])
			quit(1)
			return
		print("Saved ", path)
	var err := ResourceSaver.save(_wisps(), OUTPUT + "wisps.res", ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Could not save the loose hair mesh")
	quit(err)


static func _wisps() -> ArrayMesh:
	# Group the loose strands in tapered locks, with roots inside the bun.
	const RINGS := 16
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for strand in 5:
		var side := [-1.0, -0.90, 0.92, 0.81, -0.63][strand] as float
		var phase := [0.0, 0.54, 2.9, 3.4, 4.6][strand] as float
		var length := [0.115, 0.092, 0.102, 0.085, 0.078][strand] as float
		var radius := 0.0058 if strand in [0, 2] else 0.0032
		for step in RINGS:
			var t := float(step) / (RINGS - 1)
			var spread := 0.017 + 0.061 * sin(t * 1.85)
			var center := Vector3(side * spread + 0.008 * t * sin(6.0 * t + phase),
					1.848 - 0.006 * strand - 0.099 * t * t + 0.010 * t * cos(5.0 * t + phase),
					-0.322 - length * t)
			for corner in 4:
				var a := corner * PI * 0.5 + t * 1.7
				var normal := Vector3(cos(a), sin(a), 0.0)
				st.set_normal(normal)
				st.set_uv(Vector2(t, phase))
				st.add_vertex(center + normal * lerpf(radius, 0.00035, t))
				if step > 0:
					var i := (strand * RINGS + step) * 4 + corner
					var j := (strand * RINGS + step) * 4 + (corner + 1) % 4
					for index in [i - 4, j - 4, i, i, j - 4, j]:
						st.add_index(index)
	return st.commit()


static func weights(mesh: ArrayMesh) -> Image:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var material := mesh.surface_get_material(0) as StandardMaterial3D
	var atlas := material.albedo_texture.get_image()
	if atlas.is_compressed():
		atlas.decompress()
	# Weld UV and hard-normal splits so the silhouette never opens at a seam.
	var lightness: Dictionary[Vector3, float] = {}
	for i in vertices.size():
		var pixel := Vector2i(uv[i].posmod(1.0) * Vector2(atlas.get_size()))
		var value := atlas.get_pixelv(pixel).g
		lightness[vertices[i]] = maxf(value, lightness.get(vertices[i], 0.0))
	var result := Image.create(WIDTH, ceili(float(vertices.size()) / WIDTH), false, Image.FORMAT_RGBA8)
	for i in vertices.size():
		var p := vertices[i]
		var flex := _hair(p) if mesh == HEAD else _jacket(p, lightness[p])
		if flex != Vector2.ZERO:
			# Stagger the ripples around the garment, independent of the riding pose.
			var phase := Vector2(0.5 + p.x * 0.62 + (p.z + 0.31) * 1.25, (p.y - 1.2) * 1.4)
			result.set_pixel(i % WIDTH, i / WIDTH, Color(flex.x, flex.y, phase.x, phase.y))
	return result


static func _hair(p: Vector3) -> Vector2:
	# Pin the crown, roots, brow and headband. The two locks in front of
	# the ears are part of the head mesh, just above the jacket collar.
	var bun := smoothstep(1.788, 1.854, p.y) * (1.0 - smoothstep(-0.285, -0.237, p.z))
	var lock := 0.0
	if p.y > 1.618 and absf(p.x) > 0.050 and p.z > -0.301 and p.z < -0.275:
		lock = 1.0 - smoothstep(1.622, 1.677, p.y)
	return Vector2(bun, lock)


static func _jacket(p: Vector3, lightness: float) -> Vector2:
	if p.y < 1.245 or p.y > 1.68:
		return Vector2.ZERO
	var x := absf(p.x)
	var cloth := smoothstep(0.21, 0.41, lightness)
	# The harness cinches the waist just above the two flared corners.
	var hem := (1.0 - smoothstep(1.27, 1.35, p.y)) * smoothstep(0.091, 0.141, x)
	hem *= (1.0 - smoothstep(0.17, 0.19, x)) * smoothstep(0.16, 0.31, lightness)
	var hood := smoothstep(0.38, 0.439, -p.z) * smoothstep(1.542, 1.59, p.y)
	hood *= 1.0 - smoothstep(0.087, 0.111, x)
	var collar := smoothstep(1.54, 1.622, p.y) * smoothstep(-0.27, -0.21, p.z)
	var lapel := smoothstep(0.056, 0.096, x) * (1.0 - smoothstep(0.13, 0.17, x))
	lapel *= smoothstep(-0.24, -0.18, p.z) * smoothstep(1.34, 1.4, p.y)
	lapel *= 1.0 - smoothstep(1.43, 1.49, p.y)
	var fold := maxf(hood * 0.61, maxf(collar * 0.42, lapel * 0.24)) * cloth
	var sleeve := smoothstep(0.15, 0.209, x) * (1.0 - smoothstep(0.37, 0.414, x))
	sleeve *= smoothstep(1.37, 1.437, p.y) * (1.0 - smoothstep(1.56, 1.6, p.y))
	return Vector2(maxf(hem, fold), sleeve * cloth)
