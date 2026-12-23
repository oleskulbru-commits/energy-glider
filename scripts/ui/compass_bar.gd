class_name CompassBar
extends Control

const FONT := preload("res://scripts/ui/flight_hud_style.gd").FONT
const VISIBLE_DEGREES := 120.0
const TICK_STEP_DEG := 15
const RULE_Y := 5.0
const DIRECTIONS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
const CARDINALS := {
	0: "N",
	90: "E",
	180: "S",
	270: "W",
}

var yaw_rad := 0.0
var poi_bearing_rad := NAN
var eon_bearing_rad := NAN
var outpost_bearings: Array = []


func set_yaw(radians: float) -> void:
	yaw_rad = radians
	queue_redraw()


func set_poi_bearing(radians: float) -> void:
	poi_bearing_rad = radians
	queue_redraw()


func set_eon_bearing(radians: float) -> void:
	eon_bearing_rad = radians
	queue_redraw()


func set_outpost_bearings(bearings: Array) -> void:
	outpost_bearings = bearings
	queue_redraw()


static func yaw_to_cardinal_index(yaw: float) -> String:
	var deg := int(roundf(rad_to_deg(wrapf(yaw, 0.0, TAU)))) % 360
	return CARDINALS.get(deg, str(deg))


static func angle_diff(from_yaw: float, to_yaw: float) -> float:
	return MathUtil.angle_diff(from_yaw, to_yaw)


func _draw() -> void:
	var center := size.x * 0.5
	var px_per_deg := size.x / VISIBLE_DEGREES
	var center_deg := rad_to_deg(yaw_rad)
	var gold := Color("ffdb91")
	var white := Color("fff9e9")
	var unit := size.y / 48.0
	var stroke := clampf(unit * 0.7, 0.9, 1.2)
	var y := RULE_Y * unit
	var edge := size.x * 0.18
	var rule := Color(white, 0.45)
	var clear := Color(white, 0.0)
	draw_polyline_colors(PackedVector2Array([
		Vector2(0, y), Vector2(edge, y), Vector2(size.x - edge, y), Vector2(size.x, y)
	]), PackedColorArray([clear, rule, rule, clear]), stroke, true)
	for tick_deg in range(0, 360, 5):
		var delta := wrapf(center_deg - float(tick_deg), -180.0, 180.0)
		if absf(delta) > VISIBLE_DEGREES * 0.5:
			continue
		var x := center + delta * px_per_deg
		var major := tick_deg % 45 == 0
		var alpha := 1.0 - smoothstep(37.0, 60.0, absf(delta))
		var long_tick := tick_deg % TICK_STEP_DEG == 0
		var tick_h := 8.0 if long_tick else 4.0
		var tick_color := Color(white, alpha * (0.85 if long_tick else 0.58))
		draw_line(Vector2(x, y), Vector2(x, y + tick_h * unit), tick_color, stroke, true)
		if major:
			var label: String = DIRECTIONS[tick_deg / 45]
			var selected := absf(delta) < 12.0
			var px := roundi((18 if selected else 15) * unit)
			var at := Vector2(x - 40 * unit, 29 * unit)
			draw_string_outline(FONT, at, label, HORIZONTAL_ALIGNMENT_CENTER, 80 * unit, px, 1,
				Color(0.03, 0.07, 0.13, 0.32 * alpha), TextServer.JUSTIFICATION_NONE,
				TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)
			draw_string(FONT, at, label,
				HORIZONTAL_ALIGNMENT_CENTER, 80 * unit, px, Color(gold if selected else white, alpha),
				TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)

	# Keep the heading pointer clear of a destination directly ahead.
	draw_polyline(PackedVector2Array([Vector2(center - 5 * unit, -7 * unit),
		Vector2(center, -2.5 * unit), Vector2(center + 5 * unit, -7 * unit)]), gold, 1.5 * unit, true)
	for bearing in outpost_bearings:
		if typeof(bearing) == TYPE_FLOAT or typeof(bearing) == TYPE_INT:
			_marker(float(bearing), Color("88ebff"), unit)
	if not is_nan(poi_bearing_rad):
		_marker(poi_bearing_rad, gold, unit)
	if not is_nan(eon_bearing_rad):
		_marker(eon_bearing_rad, Color("f5a6ff"), unit)


func _marker(bearing: float, color: Color, unit: float) -> void:
	var offset := -rad_to_deg(angle_diff(yaw_rad, bearing))
	if absf(offset) > VISIBLE_DEGREES * 0.5:
		return
	var x := size.x * (0.5 + offset / VISIBLE_DEGREES)
	var p := Vector2(x, RULE_Y * unit)
	var radius := 5.0 * unit
	var diamond := PackedVector2Array([p + Vector2.UP * radius, p + Vector2.RIGHT * radius,
		p + Vector2.DOWN * radius, p + Vector2.LEFT * radius])
	draw_colored_polygon(diamond, Color("0a1426a6"))
	diamond.append(diamond[0])
	draw_polyline(diamond, color, maxf(1.1, unit), true)
