extends RefCounted

const GOLD := Color("ffcf80")
const ICE := Color("86dfff")
const WHITE := Color("fff6e2")
const RED := Color("ff997c")
const BOLD := preload("res://assets/fonts/Rajdhani-Bold.ttf")


static func plate(accent: Color, x := 16, y := 9) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("091426e8")
	box.border_color = Color(accent, 0.55)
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
	label.add_theme_font_override("font", BOLD)
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)


static func draw_rule(label: Label) -> void:
	var accent := label.get_theme_color("font_color")
	var font := label.get_theme_font("font")
	var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
	var end := Vector2(label.size.x - 6, label.size.y * 0.5)
	if end.x < width + 26:
		return
	label.draw_line(Vector2(width + 12, end.y), end, Color(accent, 0.65), 1.5, true)
	label.draw_polyline(PackedVector2Array([end + Vector2.LEFT * 5, end + Vector2.UP * 5,
		end + Vector2.RIGHT * 5, end + Vector2.DOWN * 5, end + Vector2.LEFT * 5]), accent, 2, true)


static func apply(hud: CanvasLayer) -> void:
	hud.get_node("%SpeedPanel").add_theme_stylebox_override("panel", plate(ICE, 10, 2))
	var accents := {
		"ObjectivePanel": GOLD, "IntegrityPanel": ICE, "PowerPanel": ICE,
		"EonTracker": GOLD, "OutpostBoard": GOLD, "RifleDebugPanel": ICE,
		"NightWarningPanel": RED, "BonusRadarPanel": ICE, "DaySummaryPanel": GOLD,
		"BossHealthPanel": RED, "StopChip": GOLD, "SailChip": ICE,
		"SafeChip": Color("8bf2ad"), "BoostChip": GOLD
	}
	for panel in hud.find_children("*", "PanelContainer", true, false):
		if not accents.has(String(panel.name)):
			continue
		var accent: Color = accents[String(panel.name)]
		var box := plate(accent)
		if panel.name == &"BoostChip":
			box = plate(accent, 8, 0)
			box.bg_color = Color("45331c")
		else:
			box.border_width_left = 3
		panel.add_theme_stylebox_override("panel", box)

	for label in hud.find_children("*", "Label", true, false):
		if hud.get_node("StoppedOverlay").is_ancestor_of(label):
			continue
		match String(label.name):
			"PermanentTitle", "TemporaryTitle":
				lettering(label, 15, ICE if label.name == &"PermanentTitle" else GOLD)
				label.draw.connect(draw_rule.bind(label))
			"ObjectiveTitle", "OutpostTitle":
				lettering(label, 18, GOLD)
				label.draw.connect(draw_rule.bind(label))
			"ChargingLabel":
				lettering(label, 18, Color("80fba5"))
			"BoostLabel", "Level", "RunBonusLabel":
				lettering(label, 16, GOLD)
			"BonusObjectiveTitle", "AimLabel", "PowerPercent", "SailLabel":
				lettering(label, 18, ICE)
			"ObjectiveLabel", "EonTrackerLabel", "StopLabel", "BossHealthLabel":
				lettering(label, 21, WHITE)
			"SpeedLabel", "WindSpeedLabel":
				lettering(label, 23, Color("65f58a") if label.name == &"WindSpeedLabel" else ICE)
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			"Name", "DayLabel":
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

	var kill: Button = hud.get_node("%KillTestButton")
	kill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	kill.add_theme_font_override("font", BOLD)
	kill.add_theme_font_size_override("font_size", 14)
	kill.add_theme_color_override("font_color", Color("ffc0a9"))
	for state in ["normal", "hover", "pressed"]:
		var style := plate(RED, 14, 4)
		if state != "normal":
			style.bg_color = Color("702e28")
		kill.add_theme_stylebox_override(state, style)

	hud.get_node("TopLeft").offset_right = 344
	hud.get_node("BottomLeft").offset_right = 344
	var tray: HBoxContainer = hud.get_node("%WeaponTray")
	tray.add_theme_constant_override("separation", 8)
	for slot in tray.get_children():
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.get_node("Frame").custom_minimum_size = Vector2(66, 60)
		slot.get_node("Frame").add_theme_stylebox_override("panel", plate(ICE, 3, 3))
		for key in ["Name", "Level"]:
			var caption: Label = slot.get_node(key)
			caption.add_theme_color_override("font_outline_color", Color("071022"))
			caption.add_theme_constant_override("outline_size", 5)

	var board: Control = hud.get_node("%OutpostBoard")
	var stats: Control = hud.get_node("%RifleDebugPanel")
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
