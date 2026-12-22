extends RefCounted

const GOLD := Color("ffcf80")
const ICE := Color("86dfff")
const WHITE := Color("fff6e2")
const RED := Color("ff997c")
const FONT := preload("res://assets/fonts/Rajdhani-Medium.ttf")


## Instrument text is drawn in 720p design units, then scaled with the HUD.
## Oversample the glyphs so fractional scale and steering don't blur fine strokes.
static func instrument(canvas: CanvasItem, at: Vector2, value: String, px: int, color: Color,
		right_width := -1.0) -> void:
	var align := HORIZONTAL_ALIGNMENT_RIGHT if right_width > 0 else HORIZONTAL_ALIGNMENT_LEFT
	canvas.draw_string(FONT, at, value, align, right_width, px, color,
			TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)


static func plate(accent: Color, x := 16, y := 9) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("09142698")
	box.border_color = Color(accent, 0.38)
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	box.corner_radius_top_right = 12
	box.corner_radius_bottom_left = 12
	box.content_margin_left = x
	box.content_margin_right = x
	box.content_margin_top = y
	box.content_margin_bottom = y
	return box


static func lettering(label: Label, px: int, color: Color) -> void:
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)


static func draw_rule(label: Label) -> void:
	var accent := label.get_theme_color("font_color")
	var font := label.get_theme_font("font")
	var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
	var end := Vector2(label.size.x - 6, label.size.y * 0.5)
	if end.x < width + 26:
		return
	label.draw_line(Vector2(width + 12, end.y), end, Color(accent, 0.65), 1.0, true)
	label.draw_polyline(PackedVector2Array([end + Vector2.LEFT * 5, end + Vector2.UP * 5,
		end + Vector2.RIGHT * 5, end + Vector2.DOWN * 5, end + Vector2.LEFT * 5]), accent, 1.2, true)


static func apply(hud: CanvasLayer) -> void:
	var accents := {
		"EonTracker": GOLD, "OutpostBoard": GOLD, "TemporaryPanel": ICE,
		"NightWarningPanel": RED, "DaySummaryPanel": GOLD,
		"BossHealthPanel": RED, "SailChip": ICE,
		"SafeChip": Color("8bf2ad")
	}
	for panel in hud.find_children("*", "PanelContainer", true, false):
		if not accents.has(String(panel.name)):
			continue
		var accent: Color = accents[String(panel.name)]
		var box := plate(accent)
		box.border_width_left = 1
		panel.add_theme_stylebox_override("panel", box)

	for label in hud.find_children("*", "Label", true, false):
		if hud.get_node("StoppedOverlay").is_ancestor_of(label):
			continue
		match String(label.name):
			"TemporaryTitle":
				lettering(label, 15, GOLD)
				label.draw.connect(draw_rule.bind(label))
			"OutpostTitle":
				lettering(label, 18, GOLD)
				label.draw.connect(draw_rule.bind(label))
			"AimLabel", "SailLabel":
				lettering(label, 18, ICE)
			"EonTrackerLabel", "BossHealthLabel":
				lettering(label, 21, WHITE)
			"DayLabel":
				lettering(label, 15, WHITE)
			_:
				lettering(label, 18, WHITE)

	for bar in hud.find_children("*", "ProgressBar", true, false):
		if hud.get_node("StoppedOverlay").is_ancestor_of(bar):
			continue
		for part in ["background", "fill"]:
			var strip := StyleBoxFlat.new()
			strip.set_corner_radius_all(3)
			strip.bg_color = RED if bar.name == &"BossHealthBar" else ICE
			if part == "background":
				strip.bg_color = Color("30435a")
			bar.add_theme_stylebox_override(part, strip)

	hud.get_node("BottomLeft").offset_right = 270
	var board: Control = hud.get_node("%OutpostBoard")
	var stats: Control = hud.get_node("%TemporaryPanel")
	board.offset_top = 104
	board.offset_bottom = 104
	var right_margin := stats.offset_right
	var position_stats := func():
		var top := board.offset_bottom + 10 if board.visible else 104.0
		# Keep the right anchor fixed when a longer bonus row appears or expires.
		var content := stats.get_combined_minimum_size()
		stats.offset_left = right_margin - content.x
		stats.offset_right = right_margin
		stats.offset_top = top
		stats.offset_bottom = top + content.y
	stats.minimum_size_changed.connect(position_stats)
	stats.visibility_changed.connect(position_stats)
	board.resized.connect(position_stats)
	board.visibility_changed.connect(position_stats)
	position_stats.call()
