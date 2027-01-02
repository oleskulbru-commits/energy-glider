extends RefCounted

## The V component of the UVs of the combat terrain describes wind scour across
## the climb, the broken lip and the far shelf. Only paint the original grid.
const Field := preload("res://scripts/test/badlands_combat_height.gd")
const SIZE := ChunkBuilder.CHUNK_SIZE


static func paint(cell: Field.Cell, key: Vector2i, masks: PackedVector2Array,
		stones: Array[Transform3D]) -> void:
	if not cell or (cell.mesas.is_empty() and cell.arches.is_empty()):
		return
	var origin := Vector2(key) * SIZE
	var stride := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var step := SIZE / (stride - 1)
	for m in cell.mesas:
		_sweep(origin, stride, step, masks, m.lip, m.direction, m.foot, m.gap)
	# The existing wind arches span surveyed branches. Keep the stone
	# overhead there and leave the entire jump arc open to the sky.
	for arch in cell.arches:
		_sweep(origin, stride, step, masks, arch, Vector2.LEFT, 116.0, -1.0)
	# Leave little stones on the shoulders and out of the cleanest sand.
	for i in range(stones.size() - 1, -1, -1):
		var p := stones[i].origin
		var at := Vector2i(((Vector2(p.x, p.z) - origin) / step).round())
		if at.x >= 0 and at.y >= 0 and at.x < stride and at.y < stride:
			if masks[at.y * stride + at.x].y > 0.62:
				stones.remove_at(i)


static func _sweep(origin: Vector2, stride: int, step: float, masks: PackedVector2Array,
		lip: Vector2, direction: Vector2, foot: float, gap: float) -> void:
	# Work in the same world-space coordinates as the mesa generator, even
	# at a streaming boundary. A negative gap denotes an unbroken arch run.
	var reach := gap + 156.0 if gap > 0.0 else (94.0 if gap < 0.0 else 12.0)
	var bounds := Rect2(lip - direction * (foot + 36.0), Vector2.ZERO)
	bounds = bounds.expand(lip + direction * reach).grow(36.0)
	var first := Vector2i(((bounds.position - origin) / step).ceil()).max(Vector2i.ZERO)
	var end := Vector2i(((bounds.end - origin) / step).floor()).min(Vector2i.ONE * (stride - 1))
	var phase := lip.dot(Vector2(0.53, 0.17))
	for z in range(first.y, end.y + 1):
		var offset := origin + Vector2(0, z * step) - lip
		for x in range(first.x, end.x + 1):
			var local := offset + Vector2(x * step, 0)
			var across := local.cross(direction)
			if absf(across) > 36.0:
				continue
			var s := local.dot(direction)
			if s < -foot - 36.0 or s > reach:
				continue
			# A broad spill on the landing, narrower tongues near takeoff.
			var sway := sin(s * 0.048 + phase)
			var curl := sin(s * 0.097 - phase)
			var axis := across + 3.9 * sway + 1.5 * curl
			var width := 17.5 + 3.9 * curl + 2.2 * sin(s * 0.18)
			var fade := smoothstep(-foot - 36.0, -foot + 48.0, s)
			if gap < 0.0:
				width *= 0.78
				fade *= 0.81 * (1.0 - smoothstep(24.0, reach, s))
			elif gap > 0.0 and s > gap * 0.5:
				width += 6.0 + 2.0 * sway
				fade = 1.0 - smoothstep(gap + 55.0, reach, s)
			var core := 1.0 - smoothstep(0.19, 1.0, absf(axis) / width)
			var streak := 1.0 - smoothstep(0.0, 5.5, absf(axis - 0.95 * width + 2.7 * sway))
			var broken := 0.84 + 0.09 * sway + 0.11 * sin(s * 0.16 + axis * 0.31 + phase)
			var w := fade * (broken * core + 0.46 * streak)
			if gap >= 0.0:
				var edge := minf(s, gap - s) if gap > 0.0 else s
				if edge > 0.0:
					# Negative values expose a band on the cut, never a
					# light path across the floor of a missed jump.
					var contact := 1.0 - smoothstep(17.0, 32.0, absf(across))
					w = lerpf(w, -contact, smoothstep(0.0, 3.2, edge))
					w *= 1.0 - smoothstep(8.0, 12.0, edge)
			var i := z * stride + x
			if absf(w) > absf(masks[i].y):
				masks[i].y = w
