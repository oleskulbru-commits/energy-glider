extends RefCounted

## Cut parallel sections through the actual chipped plate outlines. The three
## sections through a vault must all see the same two walls, with room for
## the foundations on both banks. No ray casts against partly loaded neighbours.
const Plates := preload("res://scripts/test/procedural_fractured_plates.gd")
const HALF_WIDTH := 4.5
const STEPS := 41
const DEPTH := 5.0

var score := INF
var frame: Transform3D
var anchors := PackedVector3Array()


func survey(plates: Plates, target: Vector2) -> void:
	# A natural arch can cover the entire cut even when the lips are
	# well separated. Leave both the arch and its rideable surface intact.
	var rocks: Plates.Outcrops.Formations = plates.details.get(Plates.Outcrops.FORMATIONS)
	var span := rocks.span if rocks else PackedVector3Array()
	var heights: Dictionary[Vector2, float] = {}
	for p: Vector3 in plates.light_rims:
		heights[Vector2(p.x, p.z)] = p.y
	var bounds: Rect2 = plates.plume_bounds.grow(-22.0)
	for angle in 4:
		var axis := Vector2.from_angle(angle * PI * 0.25)
		var across := Vector2(-axis.y, axis.x)
		var rows: Array[Array] = []
		for n in 2 * STEPS + 1:
			rows.append([])
		for id in plates._footprints.size():
			var poly: PackedVector2Array = plates._footprints[id]
			var a := poly[-1]
			for b in poly:
				var u := a.dot(across) - target.dot(across)
				var v := b.dot(across) - target.dot(across)
				var first := maxi(-STEPS, ceili(minf(u, v) / HALF_WIDTH))
				var end := mini(STEPS + 1, ceili(maxf(u, v) / HALF_WIDTH))
				for j in range(first, end):
					var t := (j * HALF_WIDTH - u) / (v - u)
					var x := a.lerp(b, t).dot(axis)
					var h := lerpf(heights.get(a, NAN), heights.get(b, NAN), t)
					rows[j + STEPS].append(Vector3(x, h, id))
				a = b
		for row in rows:
			row.sort_custom(_by_x)
		for i in range(1, rows.size() - 1):
			var hits := rows[i]
			# Closed polygons give alternating solid / open intervals.
			for j in range(1, hits.size() - 1, 2):
				var a: Vector3 = hits[j]
				var b: Vector3 = hits[j + 1]
				var width := b.x - a.x
				if width < 15.0 or width > 30.0 or a.z == b.z or not a.is_finite() or not b.is_finite():
					continue
				var mid := axis * ((a.x + b.x) * 0.5) + across * (target.dot(across) + (i - STEPS) * HALF_WIDTH)
				var rank := mid.distance_to(target) + 3.0 * absf(width - 20.0) + 4.0 * absf(a.y - b.y)
				if rank >= score or not bounds.has_point(mid) or absf(a.y - b.y) > 6.0:
					continue
				var y := Vector2(a.y, b.y)
				for offset in [-1, 0, 1]:
					var pair := _both_banks(rows[i + offset], a, b)
					if not pair.is_finite():
						y = Vector2.INF
						break
					y = y.min(pair)
				if not y.is_finite():
					continue
				if not span.is_empty():
					var arch := Geometry2D.get_closest_point_to_segment(mid,
							Vector2(span[0].x, span[0].z), Vector2(span[1].x, span[1].z))
					if mid.distance_to(arch) < 0.5 * width + 10.0:
						continue
				var w: float = plates._field.badlands_weight(mid.x, mid.y)
				if plates._field.excavation(Vector3(mid.x, 0, mid.y), w) <= 0:
					continue
				# Embed the service boxes under both lips. Seat each independently
				# so the cables can hang between differently tilted plates.
				var height := (y.x + y.y) * 0.5
				frame = Transform3D(Basis(Vector3.UP, -axis.angle()), Vector3(mid.x, height, mid.y))
				anchors = PackedVector3Array([Vector3(-width * 0.5, y.x - height - DEPTH, 0),
						Vector3(width * 0.5, y.y - height - DEPTH, 0)])
				score = rank


static func _by_x(a: Vector3, b: Vector3) -> bool:
	return a.x < b.x


static func _both_banks(row: Array, a: Vector3, b: Vector3) -> Vector2:
	for i in range(1, row.size() - 2, 2):
		var left: Vector3 = row[i]
		var right: Vector3 = row[i + 1]
		if left.z != a.z or right.z != b.z or absf(left.x - a.x) > 3.4 or absf(right.x - b.x) > 3.4:
			continue
		if left.x - row[i - 1].x >= 7.0 and row[i + 2].x - right.x >= 7.0:
			return Vector2(left.y, right.y)
	return Vector2.INF
