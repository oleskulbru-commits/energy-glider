class_name CompassBar
extends Control

const Style := preload("res://scripts/ui/flight_hud_style.gd")
const VISIBLE_DEGREES := 120.0
const TICK_STEP_DEG := 15.0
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
	for tick_deg in range(0, 360, 5):
		var delta := wrapf(center_deg - float(tick_deg), -180.0, 180.0)
		if absf(delta) > VISIBLE_DEGREES * 0.5:
			continue
		var x := center + delta * px_per_deg
		var major := tick_deg % 45 == 0
		var alpha := 1.0 - smoothstep(37.0, 60.0, absf(delta))
		var tick_h := 14.0 if tick_deg % int(TICK_STEP_DEG) == 0 else 7.0
		var tick_color := Color(white, alpha * 0.75)
		draw_line(Vector2(x, 5 * unit), Vector2(x, (5 + tick_h) * unit), tick_color, 1.15 * unit, true)
		var half_step := px_per_deg * 2.5
		draw_line(Vector2(x - half_step, 5 * unit), Vector2(x + half_step, 5 * unit), tick_color, 1.0 * unit)
		if major:
			var label: String = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][tick_deg / 45]
			var selected := absf(delta) < 12.0
			var px := roundi((22 if selected else 16) * unit)
			draw_string(Style.FONT, Vector2(x - 40 * unit, 37 * unit), label,
				HORIZONTAL_ALIGNMENT_CENTER, 80 * unit, px, Color(gold if selected else white, alpha),
				TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)

	draw_colored_polygon(PackedVector2Array([Vector2(center - 7 * unit, -3 * unit),
		Vector2(center + 7 * unit, -3 * unit), Vector2(center, 7 * unit)]), gold)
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
	var p := Vector2(x, 5 * unit)
	draw_polyline(PackedVector2Array([p + Vector2.UP * 7 * unit, p + Vector2.RIGHT * 7 * unit,
		p + Vector2.DOWN * 7 * unit, p + Vector2.LEFT * 7 * unit, p + Vector2.UP * 7 * unit]), color, 1.45 * unit, true)
