extends RefCounted

## Wind-scoured fragments at the foot of the mesas. One mesh per course,
## one batch per occupied chunk. Larger formations have their own collision.
const Builder := preload("res://scripts/test/badlands_rock_mesh.gd")
const SIDES := 9


static func build_sandstone(material: Material, transfer := PackedByteArray()) -> ArrayMesh:
	# A worn shoulder and a tilted, chipped crown catch the light even
	# when the board is low over the sand. Use the cliffs' distant LOD too.
	var model := Builder.new(971)
	model.rock(Vector3.ZERO, Vector3.ONE, [-0.64, 0.9, 0.22, 1.0, 0.63, 0.83,
			0.84, 0.73, 1.0, 0.38], 10, -0.25, 0.21)
	model.prepare_surface(0.06)
	if not transfer.is_empty():
		model._surface[Mesh.ARRAY_CUSTOM0] = transfer
	return model.upload(material)


# Fragments of the fractured plates use the crust shader's vertex colors.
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
	var arrays := surface.commit_to_arrays()
	preload("res://scripts/materials/smooth_normals.gd").smooth_surface(arrays, {})
	var stone := ArrayMesh.new()
	stone.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	stone.surface_set_material(0, material)
	return stone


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
			var normal := (b - a).cross(c - a).normalized()
			if normal.y < 0.0:
				normal = -normal
			var up := normal.y
			if up < 0.78:
				continue
			var u := rng.randf()
			var pos := a + (b - a) * u + (c - a) * rng.randf() * (1.0 - u)
			var r := scale * (1.0 if j == 0 else rng.randf_range(0.1, 0.7))
			r *= smoothstep(6.0, 25.0, absf(pos.z))
			# Decorative stones have no collision. Keep them below the board
			# on the climbs, takeoffs and landings, with scree at the cliff foot.
			var scree := 1.0 - smoothstep(0.86, 0.97, up)
			r *= lerpf(0.32, 1.0, scree)
			if r < 0.12:
				continue
			var height := minf(r * rng.randf_range(0.57, 0.94), lerpf(0.39, 1.65, scree))
			var size := Vector3(r * 0.82, height, r * rng.randf_range(0.47, 1.21))
			var basis := Basis(Quaternion(Vector3.UP, normal)) * Basis(Vector3.UP, rng.randf() * TAU)
			# Tip each stone into the slope without reseeding the scatter.
			basis *= Basis(Vector3.RIGHT, lerpf(-0.26, 0.26, u))
			stones.append(Transform3D(basis * Basis.from_scale(size), pos))
	return stones


static func instances(mesh: ArrayMesh, transforms: Array[Transform3D],
		probes := PackedColorArray()) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = not probes.is_empty()
	batch.mesh = mesh
	batch.instance_count = transforms.size()
	for i in transforms.size():
		batch.set_instance_transform(i, transforms[i])
	for i in probes.size():
		batch.set_instance_custom_data(i, probes[i])
	var node := MultiMeshInstance3D.new()
	node.name = "Talus"
	node.multimesh = batch
	node.visibility_range_end = 328.0
	node.visibility_range_end_margin = 16.0
	return node
