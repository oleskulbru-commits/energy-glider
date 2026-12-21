extends RefCounted

## Wind-scoured fragments at the foot of the mesas. One shared angular mesh,
## one batch per occupied chunk. Larger formations belong to the height field.
const SIDES := 9


static func build_stone(material: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 971
	var rings := PackedVector3Array()
	for level in 3:
		var radius: float = [0.92, 1.0, 0.64][level]
		var height: float = [-0.58, 0.26, 0.69][level]
		for i in SIDES:
			var angle := TAU * i / SIDES + rng.randf_range(-0.12, 0.12)
			var r := radius * rng.randf_range(0.76, 1.19)
			rings.append(Vector3(cos(angle) * r, height + rng.randf_range(-0.13, 0.13), sin(angle) * r))
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	surface.set_color(Color(1.0, 1.0, 0.0))
	for i in SIDES:
		var next := (i + 1) % SIDES
		for band in 2:
			var a := i + SIDES * band
			var b := next + SIDES * band
			for index in [a, b, b + SIDES, a, b + SIDES, a + SIDES]:
				surface.add_vertex(rings[index])
		surface.add_vertex(rings[i + 2 * SIDES])
		surface.add_vertex(rings[next + 2 * SIDES])
		surface.add_vertex(Vector3(-0.14, 0.82, 0.18))
	surface.generate_normals()
	surface.set_material(material)
	return surface.commit()


static func scatter(
	seed_value: int, key: Vector2i, vertices: PackedVector3Array, colors: PackedColorArray
) -> Array[Transform3D]:
	var stones: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, seed_value, key.y))
	var stride := ChunkBuilder.verts_per_side_for_chunk(key.x)
	# Sample the rendered triangles directly so even small stones sit in the sand.
	for cluster in 135:
		var at := rng.randi_range(0, vertices.size() - 1)
		if rng.randf() >= colors[at].r:
			continue
		var center := vertices[at]
		if center.y > 48.0 or absf(center.z) < 10.0:
			continue
		var scale := rng.randf_range(0.6, 2.8) * smoothstep(6.0, 55.0, absf(center.z))
		for j in 8:
			var x := at % stride + rng.randi_range(-2, 2)
			var z := at / stride + rng.randi_range(-2, 2)
			if x < 0 or z < 0 or x >= stride - 1 or z >= stride - 1:
				continue
			var index := z * stride + x
			var a := vertices[index]
			var b := vertices[index + 1]
			var c := vertices[index + stride]
			if rng.randf() > 0.5:
				a = vertices[index + stride + 1]
			if absf((b - a).cross(c - a).normalized().y) < 0.83:
				continue
			var u := rng.randf()
			var pos := a + (b - a) * u + (c - a) * rng.randf() * (1.0 - u)
			var r := scale * (1.0 if j == 0 else rng.randf_range(0.1, 0.7))
			r *= smoothstep(6.0, 25.0, absf(pos.z))
			if r < 0.08:
				continue
			var size := Vector3(r, r * rng.randf_range(0.42, 0.92), r * rng.randf_range(0.55, 1.56))
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(size)
			stones.append(Transform3D(basis, pos - Vector3.UP * size.y * 0.12))
	return stones


static func instances(mesh: ArrayMesh, transforms: Array[Transform3D]) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = transforms.size()
	for i in transforms.size():
		batch.set_instance_transform(i, transforms[i])
	var node := MultiMeshInstance3D.new()
	node.name = "Talus"
	node.multimesh = batch
	node.visibility_range_end = 328.0
	node.visibility_range_end_margin = 16.0
	return node
