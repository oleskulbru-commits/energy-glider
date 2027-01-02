extends RefCounted

## Project pretraced sky occlusion into a regular terrain lattice once,
## on its worker. Each channel fades with one group of formation LODs.
const SIDE := 33
var points: PackedVector3Array
var contacts := PackedByteArray()
var lanes := PackedVector2Array()
var grade := PackedVector2Array()
var last: int
var origin: Vector3
var scale: float


func _init(vertices: PackedVector3Array) -> void:
	points = vertices
	last = roundi(sqrt(points.size())) - 1
	origin = points[0]
	scale = last / (points[last].x - origin.x)
	contacts.resize(4 * points.size())


# A moving receiver needs a continuous lighting value between ground
# vertices. Nearby formations use the strongest of the three LOD channels.
static func sample_cover(grid: PackedByteArray, side: int, cell: Vector2) -> float:
	var col := clampi(floori(cell.x), 0, side - 2)
	var row := clampi(floori(cell.y), 0, side - 2)
	var a := 4 * (row * side + col)
	var b := a + 4 * side
	var u := cell.x - col
	var top := lerpf(_cover(grid, a), _cover(grid, a + 4), u)
	var bottom := lerpf(_cover(grid, b), _cover(grid, b + 4), u)
	return lerpf(top, bottom, cell.y - row) / 255.0


static func _cover(grid: PackedByteArray, i: int) -> int:
	return maxi(grid[i], maxi(grid[i + 1], grid[i + 2]))


func stamp(placements: Array, box: AABB, cover_grid: PackedByteArray, channel: int,
		max_height := INF, flags := PackedByteArray(), folded := PackedByteArray()) -> void:
	var dx := (SIDE - 1) / box.size.x
	var dz := (SIDE - 1) / box.size.z
	var top := box.end.y
	for index in placements.size():
		var pose: Transform3D = placements[index]
		if pose.origin.y > max_height:
			# The contact limit is relative to the local wash. Its lift is
			# constant down each column, including on an elevated approach.
			var column := clampi(roundi((pose.origin.x - origin.x) * scale), 0, last)
			if grade.is_empty() or pose.origin.y > max_height + grade[column].x:
				continue
		var profile := flags[index] if not flags.is_empty() else 0
		var footprint := pose * box
		var bottom := footprint.position.y
		var inv := pose.affine_inverse()
		var lo := (footprint.position - origin) * scale
		var hi := (footprint.end - origin) * scale
		var col0 := maxi(1, ceili(lo.x))
		var col1 := mini(last, ceili(hi.x))
		for row in range(maxi(1, ceili(lo.z)), mini(last, ceili(hi.z))):
			for col in range(col0, col1):
				var i := row * (last + 1) + col
				var point := points[i]
				var p := inv * point
				if p.y >= 0.74 * top or point.y <= bottom - 2.5:
					continue
				var u := (p.x - box.position.x) * dx
				var v := (p.z - box.position.z) * dz
				if u < 0.0 or v < 0.0 or u >= SIDE - 1 or v >= SIDE - 1:
					continue
				var grid := folded if profile & (1 if p.x < 0.0 else 2) else cover_grid
				var j := int(v) * SIDE + int(u)
				var a := lerpf(grid[j], grid[j + 1], u - int(u))
				var b := lerpf(grid[j + SIDE], grid[j + SIDE + 1], u - int(u))
				var cover := lerpf(a, b, v - int(v)) / 255.0
				# Skip open ground and any existing contact we cannot deepen.
				var slot := i * 4 + channel
				if cover <= 0.08 or contacts[slot] >= 255.0 * cover:
					continue
				var fit := 1.0 - smoothstep(0.08, 0.74, p.y / top)
				fit *= smoothstep(-2.5, 0.0, point.y - bottom)
				# Only this tile owns the fit. Ease both sides of a seam
				# into the continuous ground shade, including LOD joins.
				var margin := mini(mini(col, last - col), mini(row, last - row))
				fit *= smoothstep(0.0, 2.0, margin)
				fit *= smoothstep(0.0, 4.0, minf(minf(u, v), SIDE - 1 - maxf(u, v)))
				# Grazing rays from far across the wash belong to the
				# broad bank shade. Keep contact local to the rock.
				fit *= smoothstep(0.08, 0.38, cover)
				if not lanes.is_empty():
					var across := (lanes[i] - Vector2.ONE * point.z).abs()
					fit *= smoothstep(6.0, 12.0, minf(across.x, across.y))
				contacts[slot] = maxi(contacts[slot], roundi(255.0 * fit * cover))
