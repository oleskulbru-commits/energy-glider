extends RefCounted

## Bake from bind-pose positions into the skin's unscaled UVs, including
## islands that wrap around the texture. Keep the stronger mark on overlaps.
static func paint(
	image: Image, mesh: ArrayMesh, sample: Callable, max_uv_edge: float = INF
) -> void:
	var size := image.get_width()
	var data := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if max_uv_edge < INF and (
				uv[a].distance_to(uv[b]) > max_uv_edge or uv[b].distance_to(uv[c]) > max_uv_edge
				or uv[c].distance_to(uv[a]) > max_uv_edge):
			continue
		var u := uv[a] * size
		var v := uv[b] * size
		var w := uv[c] * size
		var triangle := Transform2D(v - u, w - u, u)
		var normal := (points[c] - points[a]).cross(points[b] - points[a]).normalized()
		if normal.is_zero_approx() or absf(triangle.determinant()) < 0.0001:
			continue
		var frame := Basis.looking_at(-normal, Vector3.UP if absf(normal.y) < 0.99 else Vector3.RIGHT)
		var inverse := triangle.affine_inverse()
		var lo := Vector2i(u.min(v).min(w).floor())
		var hi := Vector2i(u.max(v).max(w).ceil())
		for y in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var t := inverse * Vector2(x + 0.5, y + 0.5)
				var s := 1.0 - t.x - t.y
				if minf(s, minf(t.x, t.y)) < 0.0:
					continue
				var p := points[a] * s + points[b] * t.x + points[c] * t.y
				var texel := Vector2(x + 0.5, y + 0.5) / size
				var value: Color = sample.call(p, frame, texel)
				var pixel := Vector2i(posmod(x, size), posmod(y, size))
				var previous := image.get_pixelv(pixel)
				if previous.a == 0.0 or value.r > previous.r:
					image.set_pixelv(pixel, value)
