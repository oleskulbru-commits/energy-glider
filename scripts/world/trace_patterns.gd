extends RefCounted

enum Pattern { LOTUS, COMPASS, LABYRINTH, SUNBURST, KNOT, CROWN, PINWHEEL, BLOSSOM }


static func pick(seed_value: int) -> Array[PackedVector2Array]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pattern := rng.randi_range(0, Pattern.size() - 1)
	var variant := rng.randf() < 0.5
	return [draw(pattern, variant), draw(pattern, not variant)]


# Each drawing is a single closed stroke of 40 segments for golden_trace.gdshader.
# Repeat one sector around the centre, joining it to the next sector's first point.
static func draw(pattern: int, variant: bool) -> PackedVector2Array:
	if pattern == Pattern.LOTUS:
		return _lotus(variant)
	var sector := PackedVector2Array()
	match pattern:
		Pattern.COMPASS:
			var shoulder := -0.18 if variant else 0.18
			sector = PackedVector2Array([
				Vector2(-0.25,-0.25), Vector2(-shoulder,-0.54), Vector2(0,-0.89),
				Vector2(shoulder,-0.54), Vector2(0.25,-0.25), Vector2(0.57,-0.57),
				Vector2(0.51,-0.32), Vector2(0.36,-0.16), Vector2(0.14,-0.14), Vector2(0,-0.32)])
		Pattern.LABYRINTH:
			var corner := Vector2(-0.08,-0.62) if variant else Vector2(0.14,-0.31)
			sector = PackedVector2Array([
				Vector2(-0.59,-0.59), Vector2(-0.17,-0.59), Vector2(-0.17,-0.79),
				Vector2(0.36,-0.79), Vector2(0.36,-0.31), corner,
				Vector2(corner.x,-0.48), Vector2(-0.37,-0.48), Vector2(-0.37,-0.15), Vector2(0.59,-0.15)])
		Pattern.SUNBURST:
			var tip := -0.57 if variant else -0.88
			sector = PackedVector2Array([
				Vector2(-0.12,-0.39), Vector2(-0.16,-0.74), Vector2(0,tip), Vector2(0.16,-0.74)])
		Pattern.KNOT:
			var crossing := 0.28 if variant else -0.28
			sector = PackedVector2Array([
				Vector2(-0.49,-0.49), Vector2(-0.49,-0.18), Vector2(0.18,-0.18),
				Vector2(0.18,-0.68), Vector2(0,-0.86), Vector2(-0.18,-0.68),
				Vector2(-0.18,-0.34), Vector2(crossing,0.14), Vector2(0.49,-0.34), Vector2(0.32,-0.52)])
		Pattern.CROWN:
			var inner := -0.30 if variant else -0.63
			sector = PackedVector2Array([
				Vector2(-0.27,-0.37), Vector2(-0.36,-0.70), Vector2(-0.13,-0.54),
				Vector2(0,-0.86), Vector2(0.13,-0.54), Vector2(0.36,-0.70),
				Vector2(0,inner), Vector2(0,-0.21)])
		Pattern.PINWHEEL:
			var elbow := 0.09 if variant else 0.36
			sector = PackedVector2Array([
				Vector2(-0.08,-0.18), Vector2(-0.12,-0.58), Vector2(0.24,-0.83),
				Vector2(elbow,-0.52), Vector2(0.14,-0.34)])
		Pattern.BLOSSOM:
			var notch := -0.55 if variant else -0.83
			sector = PackedVector2Array([
				Vector2(-0.21,-0.29), Vector2(-0.34,-0.46), Vector2(-0.32,-0.7),
				Vector2(-0.16,-0.82), Vector2(0,notch), Vector2(0.16,-0.82),
				Vector2(0.32,-0.7), Vector2(0.34,-0.46)])
	var points := PackedVector2Array()
	for start in range(0, 40, sector.size()):
		var angle := TAU * start / 40.0
		for point in sector:
			points.append(point.rotated(angle))
	points.append(points[0])
	return points


static func _lotus(crossed: bool) -> PackedVector2Array:
	var points := PackedVector2Array()
	var step := TAU / 8.0
	var start := -PI / 2.0 - step / 2.0
	var shoulder := step * (-0.36 if crossed else 0.36)
	for i in 8:
		var angle := start + i * step
		var axis := angle + step / 2.0
		points.append(Vector2.from_angle(angle) * 0.36)
		points.append(Vector2.from_angle(axis - shoulder) * 0.58)
		points.append(Vector2.from_angle(axis) * 0.84)
		points.append(Vector2.from_angle(axis + shoulder) * 0.58)
	for i in 9:
		points.append(points[(i * 3 % 8) * 4])
	return points
