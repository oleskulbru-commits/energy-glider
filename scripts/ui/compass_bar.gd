class_name CompassBar
extends Control

const TOWER_COLOR := Color("88ebff")
const EON_COLOR := Color("f5a6ff")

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
var tracker_signal := 1.0
var _clock := 0.0
var _inside_time := 0.0
var _lost := false
var _error_deg := 0.0
var _static := 0.0
var _hide_markers := false
var _reduced := false


func update_signal(delta: float, noise: float, exposure: float, reduced: bool) -> void:
	_reduced = reduced
	_clock = _clock + delta if noise > 0.0 else 0.0
	# Hysteresis keeps the impact from repeating along the wall's edge.
	if not _lost and exposure >= 0.5:
		_lost = true
		_inside_time = 0.0
	elif exposure < 0.12:
		_lost = false
	if _lost:
		_inside_time += delta
	else:
		_inside_time = 0.0
	var t := _inside_time
	var burst := smoothstep(0.6, 0.98, sin(_clock * 4.3) * sin(_clock * 7.1))
	var spin := 1.0 - smoothstep(0.0, 0.86, t) if _lost else 0.0
	var correction := smoothstep(0.82, 1.0, sin(t * 1.85 - 1.0))
	var drift := 54.0 * sin(t * 1.21) + 27.0 * sin(t * 2.39)
	var jitter := noise * (0.35 + 1.6 * burst) * sin(_clock * 34.0)
	_error_deg = jitter + drift * exposure * (1.0 - correction)
	if _lost:
		_error_deg -= 360.0 * spin
	_static = minf(1.0, noise * (0.06 + 0.24 * burst) + exposure * 0.36 + spin * 0.55)
	_hide_markers = spin > 0.0 or (exposure > 0.3 and sin(t * 3.2) > 0.25)
	self_modulate.a = 1.0 - noise * burst * 0.24 - exposure * 0.16
	# The separate rescue beacon only loses signal briefly. Never falsify its bearing.
	var dropout := absf(fposmod(t, 7.4) - 3.6)
	tracker_signal = smoothstep(0.62, 0.83, dropout) if _lost else 1.0
	if reduced:
		_error_deg = 0.0
		_static = 0.4 * exposure
		_hide_markers = _lost
		self_modulate.a = 1.0 - 0.35 * exposure
	queue_redraw()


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
	var center_deg := rad_to_deg(yaw_rad) + _error_deg
	var gold := Color("ffdb91")
	var white := Color("fff9e9")
	if _static > 0.0:
		white = white.lerp(Color("ff925c"), minf(1.0, _static * 1.8))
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
		if major and not (_reduced and _lost):
			if _static > 0.34 and sin(_clock * 13.0 + tick_deg) > 0.64:
				continue
			var label: String = DIRECTIONS[tick_deg / 45]
			var selected := absf(delta) < 12.0
			var px := roundi((18 if selected else 15) * unit)
			var shift := 0.0 if _reduced else 9.0 * _static * sin(_clock * 17.0 + tick_deg)
			var at := Vector2(x + (shift - 40) * unit, 29 * unit)
			draw_string_outline(FONT, at, label, HORIZONTAL_ALIGNMENT_CENTER, 80 * unit, px, 1,
				Color(0.03, 0.07, 0.13, 0.32 * alpha), TextServer.JUSTIFICATION_NONE,
				TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)
			draw_string(FONT, at, label,
				HORIZONTAL_ALIGNMENT_CENTER, 80 * unit, px, Color(gold if selected else white, alpha),
				TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)

	# Keep the heading pointer clear of a destination directly ahead.
	draw_polyline(PackedVector2Array([Vector2(center - 5 * unit, -7 * unit),
		Vector2(center, -2.5 * unit), Vector2(center + 5 * unit, -7 * unit)]), gold, 1.5 * unit, true)
	if _static > 0.01:
		var frame := 0.0 if _reduced else floorf(_clock * 15.0)
		for i in 32:
			var seed := float(i) * 71.17 + frame
			var x := size.x * (0.06 + 0.76 * fposmod(sin(seed) * 91.7, 1.0))
			var row := unit * (3.0 + 28.0 * fposmod(cos(seed) * 27.3, 1.0))
			var width := size.x * (0.012 + 0.09 * absf(sin(seed * 3.7)))
			draw_line(Vector2(x, row), Vector2(x + width, row), Color(white, _static * 0.62), stroke)
	if _hide_markers:
		return
	for bearing in outpost_bearings:
		if typeof(bearing) == TYPE_FLOAT or typeof(bearing) == TYPE_INT:
			_marker(float(bearing), TOWER_COLOR, unit)
	if not is_nan(poi_bearing_rad):
		_marker(poi_bearing_rad, gold, unit)
	if not is_nan(eon_bearing_rad):
		_marker(eon_bearing_rad, EON_COLOR, unit)


func _marker(bearing: float, color: Color, unit: float) -> void:
	var offset := -rad_to_deg(angle_diff(yaw_rad + deg_to_rad(_error_deg), bearing))
	if absf(offset) > VISIBLE_DEGREES * 0.5:
		return
	var x := size.x * (0.5 + offset / VISIBLE_DEGREES)
	var p := Vector2(x, RULE_Y * unit)
	draw_marker(self, p, color, unit)


static func draw_marker(canvas: CanvasItem, p: Vector2, color: Color, unit: float, direction := Vector2.ZERO) -> void:
	var radius := 5.0 * unit
	var diamond := PackedVector2Array([p + Vector2.UP * radius, p + Vector2.RIGHT * radius,
		p + Vector2.DOWN * radius, p + Vector2.LEFT * radius])
	canvas.draw_colored_polygon(diamond, Color("0a1426a6"))
	diamond.append(diamond[0])
	canvas.draw_polyline(diamond, color, maxf(1.1, unit), true)
	if direction != Vector2.ZERO:
		var side := direction.orthogonal() * 5.0
		var base := p + direction * (radius + 4.0)
		var arrow := PackedVector2Array([base + side, base + direction * 6.0, base - side])
		canvas.draw_polyline(arrow, Color("10151ed9"), 4.0, true)
		canvas.draw_polyline(arrow, color, 2.0, true)
