extends RefCounted

## Low-frequency light from the nearest exposed rim. Build once on the terrain
## worker, including the parts of each slab that overhang another chunk.
const STEP := 8.0
var _bounds: Rect2i
var _samples := PackedVector2Array()


func _init(lips: PackedVector3Array) -> void:
	var extent := Rect2(Vector2(lips[0].x, lips[0].z), Vector2.ZERO)
	for lip in lips:
		extent = extent.expand(Vector2(lip.x, lip.z))
	_bounds.position = Vector2i((extent.position / STEP).floor()) - Vector2i.ONE
	_bounds.end = Vector2i((extent.end / STEP).floor()) + 3 * Vector2i.ONE
	_samples.resize(_bounds.get_area())
	for lip in lips:
		var p := Vector2(lip.x, lip.z) / STEP - Vector2(_bounds.position)
		var cell := Vector2i(p)
		for z in range(cell.y, cell.y + 2):
			for x in range(cell.x, cell.x + 2):
				var weight := 1.0 - smoothstep(0.08, 1.0, p.distance_squared_to(Vector2(x, z)))
				var i := z * _bounds.size.x + x
				if weight > _samples[i].x:
					_samples[i] = Vector2(weight, lip.y)


func chunks() -> Rect2i:
	var scale := STEP / ChunkBuilder.CHUNK_SIZE
	var start := Vector2i((Vector2(_bounds.position) * scale).floor())
	var end := Vector2i((Vector2(_bounds.end) * scale).ceil())
	return Rect2i(start, end - start)


func _bank(i: int, height: float) -> Vector2:
	var rim := _samples[i]
	# Reject a much lower bank before interpolation. Opposite sides of a
	# narrow break can differ in elevation by the entire height of a ramp.
	var weight := rim.x * (1.0 - smoothstep(1.0, 16.0, height - rim.y))
	return Vector2(weight, weight * maxf(0.0, rim.y - height))


func sample(p: Vector2, height: float) -> Vector2:
	# Interpolate lighting only. The receiver still samples its original texels.
	var cell := p / STEP - Vector2(_bounds.position)
	if cell.x < 0.0 or cell.y < 0.0 or cell.x >= _bounds.size.x - 1 or cell.y >= _bounds.size.y - 1:
		return Vector2.ZERO
	var i := int(cell.y) * _bounds.size.x + int(cell.x)
	var j := i + _bounds.size.x
	var u := cell.x - int(cell.x)
	var top := _bank(i, height).lerp(_bank(i + 1, height), u)
	var bottom := _bank(j, height).lerp(_bank(j + 1, height), u)
	return top.lerp(bottom, cell.y - int(cell.y))
