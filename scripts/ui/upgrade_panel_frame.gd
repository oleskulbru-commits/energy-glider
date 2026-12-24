extends Control

const GOLD := Color("e1a85e")
const EDGE := Color("ffe6a2")
const INK := Color("091122")


var elapsed := 0.0


func animate(seconds: float) -> void:
	if GameSettings.preferences.get("reduced",false):
		if elapsed == 4.0:
			return
		seconds = 4.0
	elapsed = seconds
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


# The stepped crown and all four corners are part of one closed contour.
func _outline(inset: float) -> PackedVector2Array:
	var x := size.x * 0.5 - 40.0 - inset
	var y := 52.0 + inset
	var bottom := size.y - 44.0 - inset
	var middle := (y + bottom) * 0.5
	var half := PackedVector2Array([
		Vector2(0, y - 18), Vector2(350, y - 18), Vector2(368, y),
		Vector2(x - 52, y), Vector2(x, y + 52), Vector2(x, middle - 72),
		Vector2(x + 16, middle - 56), Vector2(x + 16, middle + 56),
		Vector2(x, middle + 72), Vector2(x, bottom - 52), Vector2(x - 52, bottom),
		Vector2(256, bottom), Vector2(240, bottom + 16), Vector2(0, bottom + 16)
	])
	var loop := half.duplicate()
	for i in range(half.size() - 2, -1, -1):
		loop.append(Vector2(-half[i].x, half[i].y))
	return loop


func _diamond(center: Vector2, radius: float) -> void:
	var points := PackedVector2Array()
	for direction in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
		points.append(center + direction * radius)
	draw_colored_polygon(points.slice(0, 4), INK)
	draw_polyline(points, GOLD, 2.0, true)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2.UP * radius * 0.5, center + Vector2.RIGHT * radius * 0.5,
		center + Vector2.DOWN * radius * 0.5, center + Vector2.LEFT * radius * 0.5]), EDGE)


func _draw() -> void:
	if size.x < 900 or size.y < 300:
		return
	draw_set_transform(Vector2(size.x * 0.5, 0))
	var rim := _outline(0)
	draw_colored_polygon(rim.slice(0, -1), Color("081022ef"))
	draw_polyline(rim, Color("26190f"), 9, true)
	_trace_rim(rim)
	draw_polyline(_outline(8), Color("af814c"), 1.5, true)
	var center := Vector2(0, 34)
	for radius in [133, 142]:
		draw_arc(center, radius, PI, TAU, 96, EDGE, 1.6, true)
	for i in range(1, 36):
		var axis := Vector2.LEFT.rotated(PI * i / 36)
		draw_line(center + axis * 142, center + axis * (155 if i % 3 == 0 else 148), GOLD, 2, true)
	for side in [-1, 1]:
		var x := size.x * 0.5 - 40
		draw_set_transform(Vector2(size.x * 0.5, 0), 0, Vector2(side, 1))
		var spire := PackedVector2Array([Vector2(0,-119), Vector2(10,-83), Vector2(10,-14),
			Vector2(26,2), Vector2(26,14), Vector2(56,34), Vector2(0,34)])
		draw_colored_polygon(spire, INK)
		draw_polyline(spire, EDGE, 2, true)
		draw_line(Vector2(3,-72),Vector2(3,18),GOLD,2,true)
		for corner in [0, 1]:
			var y := 52.0 if corner == 0 else size.y - 44
			var dy := 1 if corner == 0 else -1
			draw_polyline(PackedVector2Array([Vector2(x-140,y), Vector2(x-52,y),
				Vector2(x,y+dy*52),Vector2(x,y+dy*140)]), EDGE, 5, true)
			_diamond(Vector2(x-32,y+dy*32), 10)
		_diamond(Vector2(x+12,size.y*0.5+4), 22 + 2 * sin(elapsed * 2))
		draw_line(Vector2(395,165),Vector2(650,165),Color("92653c"),1.5,true)
		_diamond(Vector2(395,165),8)
		_diamond(Vector2(142,34),9)
	draw_set_transform(Vector2(size.x * 0.5, 0))
	_diamond(center, 19)
	_diamond(Vector2(0,size.y-28), 12)

	var pulse := fmod(elapsed, 4.0)
	if pulse < 1.5:
		draw_circle(Vector2(0, 28 - pulse * 90), 4, Color(EDGE, sin(pulse * PI / 1.5)))
	# Windblown grains stay behind the controls.
	for i in 64:
		var phase := fmod(elapsed * (0.07 + 0.008 * (i % 7)) + i * 0.618, 1.0)
		var pos := Vector2(fmod(i * 379.0 + phase * 320, size.x) - size.x / 2, size.y * (1.0 - phase))
		var dust := Color(EDGE, 0.55 * sin(phase * PI))
		var grain := Vector2.ONE * (2 + i % 3)
		draw_rect(Rect2((pos - grain * 0.5).round(), grain), dust)


func _trace_rim(rim: PackedVector2Array) -> void:
	# Mirror a single path from the spire down to the bottom jewel.
	var path := rim.slice(0, (rim.size() + 1) >> 1)
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i].distance_to(path[i - 1])
	var reveal := total * smoothstep(0.1, 0.55, elapsed)
	var head := reveal if elapsed < 0.55 else total * fmod(elapsed - 0.55, 8.0) / 3.0
	var start := 0.0
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var length_px := a.distance_to(b)
		var direction := a.direction_to(b)
		for side in [-1, 1]:
			var mirror := Vector2(side, 1)
			if reveal > start:
				var end := a + direction * minf(length_px, reveal - start)
				draw_line(a * mirror, end * mirror, GOLD, 3, true)
			for j in 5:
				var left := maxf(0, head - start - 24 * (j + 1))
				var right := minf(length_px, head - start - 24 * j)
				if right > left:
					draw_line((a + direction * left) * mirror, (a + direction * right) * mirror,
						Color(EDGE, 1.0 - j * 0.2), 5, true)
		start += length_px
