extends RefCounted

const BOLD := preload("res://assets/fonts/Rajdhani-Bold.ttf")
const BODY := preload("res://assets/fonts/Rajdhani-Medium.ttf")
const TITLE := preload("res://assets/fonts/bungee/Bungee-Regular.ttf")
const GOLD := Color("ffd185")
const ICE := Color("96dafa")


static func box(fill: Color, edge: Color, margin := 0) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.border_color = edge
	b.set_border_width_all(2)
	b.set_corner_radius_all(10)
	b.set_content_margin_all(margin)
	return b


static func tooltip_box() -> StyleBoxFlat:
	var panel := box(Color(0.07, 0.05, 0.03, 0.96), Color(0.86, 0.68, 0.28), 28)
	panel.set_border_width_all(3)
	panel.set_corner_radius_all(4)
	return panel


static func style(button: Button, primary := false) -> void:
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", BOLD)
	button.add_theme_font_size_override("font_size", 27)
	for key in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var active: bool = key in ["hover", "pressed", "hover_pressed"]
		var fill := Color("21435b") if active else Color("122237")
		var border := ICE if active else Color("435973")
		if primary and key != "disabled":
			fill = Color("ffdf9f") if active else GOLD
			border = Color("ffedbf")
		button.add_theme_stylebox_override(key, box(fill, border, 9))
	button.add_theme_stylebox_override("focus", box(Color.TRANSPARENT, GOLD))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key, Color("121729") if primary else Color("e8f4ff"))
	button.add_theme_color_override("font_disabled_color", Color("8391a2"))


static func button(parent: Node, caption: String, action: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size.y = 62
	style(b, primary)
	b.pressed.connect(action)
	parent.add_child(b)
	return b


static func label(parent: Node, caption: String, points := 26, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = caption
	l.add_theme_font_override("font", BOLD if points >= 28 else BODY)
	l.add_theme_font_size_override("font_size", points)
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


static func panel(parent: Node, extent: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = extent
	p.add_theme_stylebox_override("panel", box(Color("091426fa"), Color("c99a59"), 42))
	p.draw.connect(_trim.bind(p))
	parent.add_child(p)
	return p


static func _trim(p: PanelContainer) -> void:
	for x in [-1,1]:
		for y in [-1,1]:
			var corner := p.size * Vector2(1-x,1-y) * 0.5 + Vector2(x,y) * 12
			var points := PackedVector2Array([corner+Vector2(112*x,0),corner+Vector2(18*x,0),
				corner+Vector2(0,18*y),corner+Vector2(0,64*y)])
			p.draw_polyline(points,Color("bc945b"),1.6,true)
			p.draw_circle(corner+Vector2(10*x,10*y),3.5,GOLD)


static func stack(parent: Node, gap := 14) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	parent.add_child(v)
	return v


static func row(parent: Node, gap := 18) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	parent.add_child(h)
	return h
