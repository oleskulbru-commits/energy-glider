extends RefCounted

## A remnant of resistant sandstone in the combat course. Coordinates are in
## metres along/across the bed. Workers share the placement, never the noise.
enum Shape { TABLE, SPLIT_BENCH }
const Plan := preload("res://scripts/test/procedural_badlands_plan.gd")

var center: Vector2
var bounds: Rect2
var scale: float
var _shape: Shape
var _side: float


func _init(at: Vector2, shape: Shape, size: float) -> void:
	center = at
	_shape = shape
	scale = size
	_side = signf(at.y)
	# Include the apron, outlying blocks, and the shear of the split bench.
	var extent := Vector2(240, 172) if shape == Shape.SPLIT_BENCH else Vector2(264, 264)
	bounds = Rect2(center - extent * size, 2.0 * extent * size)


func _local(p: Vector2) -> Vector2:
	var west := (center.x - p.x) / scale
	var across := (p.y - center.y) * _side / scale
	if _shape == Shape.SPLIT_BENCH:
		return Vector2(west, -across - 0.18 * west)
	return Vector2(0.93 * west + 0.368 * across, 0.93 * across - 0.368 * west)


func on_crown(p: Vector2) -> bool:
	var d := _local(p).abs()
	if _shape == Shape.SPLIT_BENCH:
		return d.x < 195.0 and d.y < 110.0
	return d.x < 131.0 and d.y < 174.0


func clears_ramps(mesas: Array[Plan.Mesa], replaced: Plan.Spur = null) -> bool:
	# Include the landing runouts. A long split bench can be next to a ramp
	# provided the ramp runs parallel to the face, well beyond its apron.
	var buffer := Vector2(270, 170) if _shape == Shape.SPLIT_BENCH else Vector2(250, 250)
	for m in mesas:
		var a := _local(m.start) / buffer
		var b := _local(m.finish) / buffer
		if Geometry2D.get_closest_point_to_segment(Vector2.ZERO, a, b).length_squared() < 1.0:
			return false
		# Removing a spur under a ramp can change its outlet grade even
		# when the new cliff is clear. Leave those banks entirely alone.
		if replaced != null:
			if m.clearance(center) < 250.0:
				return false
			var pair := Geometry2D.get_closest_points_between_segments(m.start, m.finish, replaced.tip, replaced.root)
			if pair[0].distance_to(pair[1]) < replaced.width + 76.0:
				return false
	return true


func shape_relief(p: Vector2, beds: Vector4, shelf: FastNoiseLite, erosion: FastNoiseLite) -> float:
	if not bounds.has_point(p):
		return beds.x
	var d := _local(p)
	if _shape == Shape.SPLIT_BENCH:
		return _bench(d.x, d.y, beds, shelf, erosion)
	var rise := _table(d, beds.y, beds.z, shelf, erosion)
	return maxf(beds.x, rise * scale)


func _table(d: Vector2, rock: float, wear: float, shelf: FastNoiseLite, erosion: FastNoiseLite) -> float:
	# Two offset fault lines cut a bay and an isolated block out of the east face.
	var u := d.x + 0.04 * d.y + 7.0 * rock
	var v := d.y - 0.03 * d.x + 6.0 * rock
	var notch := absf(v - 72.0 + 0.14 * u)
	var bay := 17.0 * smoothstep(51, 6, absf(v + 27.0)) + 34.0 * smoothstep(44, 9, notch)
	var east := 97.0 + u - 0.055 * v - 0.65 * bay + 12.0 * smoothstep(33, 10, absf(v + 91.0))
	var west := 97.0 - u - 0.02 * v - 22.0 * smoothstep(58, 7, absf(v - 44.0))
	var ends := minf(153.0 - v - 0.11 * u, 153.0 + v - 0.21 * u)
	var side := minf(east, west)
	var rim := minf(side, ends) - 0.56 * maxf(0.0, absf(u) + 0.85 * absf(v) - 156.0)
	var block := Vector2((u + 124.0 + 0.1 * v) * 1.23, (v - 26.0) * 0.76)
	var foot := block.length() - 4.0 * wear - 6.0 * rock
	var stub := 8.0 * smoothstep(47, 26, foot) + 19.0 * smoothstep(35, 24, foot) + 13.0 * smoothstep(20, 11, foot)
	var tooth := 51.0 * smoothstep(42, 12, Vector2(0.65 * u + 12.0, v - 114.0).length() + 3.0 * wear)
	if rim <= -91.0:
		return maxf(stub, tooth)

	# Follow the nearest edge around corners. Two tributaries join above
	# a fan of fallen debris, with shallower channels between them.
	var along := lerpf(u, v, smoothstep(-21, 21, ends - side))
	var slope := clampf((rim + 61.0) / 103.0, 0.0, 1.0)
	var cut := _gullies(along, slope, rock, wear, shelf, erosion)
	var channel := along + 0.11 * rim - 2.3 * wear
	var main := absf(channel + 22.0 - sin(rim * 0.035) * 8.0)
	var branch := absf(channel + 30.0 - 0.59 * rim)
	var drain := minf(main, branch * 1.35)
	cut += 32.0 * smoothstep(43.0 - 22.0 * slope, 0, drain) * smoothstep(-55, -10, rim) * smoothstep(46, 20, rim)
	cut += 21.0 * smoothstep(39.0 - 18.0 * slope, 0, absf(channel + 92.0)) * smoothstep(-62, -18, rim) * smoothstep(51, 31, rim)
	var top := 93.0 + 2.7 * rock - 0.032 * v + 0.91 * wear
	top -= 23.0 * smoothstep(61, 76, v + 0.12 * u) + 14.0 * smoothstep(-74, -93, v + 0.14 * u)
	var fan := 8.0 * smoothstep(59, 7, absf(along + 21.0)) * smoothstep(-91, -12, rim) * smoothstep(32, -9, rim)
	return maxf(maxf(stub, tooth), _steps(rim - cut - 4.0 * wear, top) + fan)


func _bench(u: float, v: float, beds: Vector4, shelf: FastNoiseLite, erosion: FastNoiseLite) -> float:
	# Cut through the old beds inside the clefts, fading back into them at the foot.
	var blend := maxf(smoothstep(194, 237, absf(u)), smoothstep(103, 128, absf(v)))
	if blend >= 1.0:
		return beds.x
	var rock := beds.y
	var wear := beds.z
	var neck := absf(u - 84.0 + 0.4 * v)
	var cleft := 57.0 * smoothstep(58, 6, neck) + 26.0 * smoothstep(37, 3, absf(u + 96.0 - 0.23 * v))
	var flank := 95.0 - absf(v + 13.0 * rock) - 0.18 * absf(u)
	var rim := minf(flank - cleft * smoothstep(-45, 25, v), 175.0 - absf(u) + 0.13 * v)
	var slope := clampf((rim + 35.0) / 102.0, 0.0, 1.0)
	var cut := _gullies(u, slope, rock, wear, shelf, erosion)
	var top := 109.0 + 0.03 * u + 3.2 * rock + wear
	top -= 28.0 * smoothstep(79, 119, u + 0.17 * v) + 21.0 * smoothstep(-7, -34, u - 0.22 * v)
	var bench := _steps(rim - cut - 6.0 * wear, top) * scale
	return lerpf(maxf(beds.x * smoothstep(25, -40, rim), bench), beds.x, blend)


static func _gullies(along: float, t: float, rock: float, wear: float, shelf: FastNoiseLite, erosion: FastNoiseLite) -> float:
	if t <= 0.0:
		return 0.0
	var y := along + 6.0 * rock + 3.0 * wear
	var waves := absf(shelf.get_noise_2d(y * 4.4, 51.0 * t + 397.0))
	var veins := absf(erosion.get_noise_2d(y * 0.97, 11.0 * t + 10.3))
	var cut := 16.0 * smoothstep(0.36 - 0.19 * t, 0, waves) + 6.5 * smoothstep(0.34, 0.04, veins)
	return cut * smoothstep(0, 0.34, t) * smoothstep(1.05, 0.77, t)


static func _steps(edge: float, top: float) -> float:
	# Shallow scree, exposed resistant bands, then a broad tilted crown.
	var rise := 27.0 * smoothstep(-52, -2, edge)
	rise += 9.0 * smoothstep(-30, -21, edge)
	rise += 18.0 * smoothstep(-12, -3, edge)
	rise += 7.0 * smoothstep(-3, 13, edge)
	rise += 24.0 * smoothstep(6, 14, edge)
	rise += 19.0 * smoothstep(20, 27, edge)
	return rise * top / 104.0
