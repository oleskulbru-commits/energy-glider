extends Control

## Vector diagrams use the same color groups as the binding columns.
const UI := preload("res://scripts/ui/menu_style.gd")
const Pad := preload("res://scripts/input/controller_input.gd")
const LINE := Color("58708c")
const BASE := Color("142339")
const DARK := Color("081221")
const MENU := Color("d8e4f5")
var _controller := false
var _buttons := {}
var _keys := {}
var _mouse := {}


func set_layout(controller: bool) -> void:
	_controller = controller
	_buttons.clear()
	_keys.clear()
	_mouse.clear()
	for action in GameSettings.ACTIONS:
		var color := UI.GOLD
		if action in ["aim", "cycle_camera"]:
			color = UI.ICE
		elif action in ["pause_game", "show_controls"]:
			color = MENU
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				_keys[event.physical_keycode] = color
			elif event is InputEventMouseButton:
				_mouse[event.button_index] = color
			elif event is InputEventJoypadButton:
				_buttons[event.button_index] = color
	queue_redraw()


func _draw() -> void:
	var fit := minf(size.x / 600.0, size.y / 440.0)
	draw_set_transform((size - Vector2(600, 440) * fit) * 0.5, 0, Vector2.ONE * fit)
	if _controller:
		_gamepad()
	else:
		_keyboard_mouse()


func _box(bounds: Rect2, fill: Color, edge: Color, radius: int) -> void:
	var style := UI.box(fill, edge)
	style.set_corner_radius_all(radius)
	draw_style_box(style, bounds)


func _text(center: Vector2, label: String, color: Color, px := 23) -> void:
	var at := center + Vector2(-70, (UI.BOLD.get_ascent(px) - UI.BOLD.get_descent(px)) * 0.5)
	draw_string(UI.BOLD, at, label, HORIZONTAL_ALIGNMENT_CENTER, 140, px, color)


func _cap(bounds: Rect2, label: String, color: Color) -> void:
	_box(bounds, DARK, DARK, 8)
	bounds.size.y -= 4
	_box(bounds, BASE.lerp(color, 0.14), color, 8)
	_text(bounds.get_center(), label, color)


func _keyboard_mouse() -> void:
	_box(Rect2(8, 68, 402, 304), BASE, LINE, 22)
	var rows := [
		[KEY_ESCAPE, KEY_F1, KEY_F2, KEY_F3, KEY_F4],
		[KEY_Q, KEY_W, KEY_E, KEY_R, KEY_T],
		[KEY_A, KEY_S, KEY_D, KEY_F, KEY_G],
		[KEY_SHIFT, KEY_Z, KEY_X, KEY_C, KEY_V],
	]
	for i in rows.size():
		var x: float = [28, 46, 60, 28][i]
		for code in rows[i]:
			var width := 95 if code == KEY_SHIFT else 60
			var label := "Esc" if code == KEY_ESCAPE else OS.get_keycode_string(code)
			_cap(Rect2(x, 84 + i * 56, width, 49), label, _keys.get(code, LINE))
			x += width + 8
			if code == KEY_ESCAPE:
				x += 26
	_cap(Rect2(123, 308, 263, 49), "Space", _keys.get(KEY_SPACE, LINE))

	# Mouse look and scroll zoom are always available, even when Aim is rebound.
	_box(Rect2(442, 99, 148, 242), BASE, UI.ICE, 72)
	var right := _mouse.get(MOUSE_BUTTON_RIGHT, LINE) as Color
	var left := _mouse.get(MOUSE_BUTTON_LEFT, LINE) as Color
	for side in [-1, 1]:
		var color := right if side == 1 else left
		var cap := UI.box(BASE.lerp(color, 0.15), color)
		cap.set_corner_radius_all(5)
		if side == 1:
			cap.corner_radius_top_right = 62
		else:
			cap.corner_radius_top_left = 62
		draw_style_box(cap, Rect2(516 + side * 35 - 32, 106, 64, 105))
	_box(Rect2(502, 135, 28, 60), DARK, DARK, 14)
	_box(Rect2(509, 143, 14, 44), UI.ICE, UI.ICE, 7)
	for y in range(154, 182, 7):
		draw_line(Vector2(511, y), Vector2(521, y), BASE, 2)
	draw_line(Vector2(516, 228), Vector2(516, 264), LINE, 2)
	draw_circle(Vector2(516, 289), 6, UI.ICE)


func _gamepad() -> void:
	# Trace one grip and mirror it to keep the two sides symmetrical.
	var half := Curve2D.new()
	half.add_point(Vector2(300, 111))
	half.add_point(Vector2(134, 99), Vector2(55, 0), Vector2(-66, 0))
	half.add_point(Vector2(21, 349), Vector2(5, -94), Vector2(-5, 86))
	half.add_point(Vector2(121, 380), Vector2(-31, 39), Vector2(38, -51))
	half.add_point(Vector2(222, 316), Vector2(-58, 0))
	half.add_point(Vector2(300, 316))
	var outline := half.get_baked_points()
	for i in range(outline.size() - 2, -1, -1):
		outline.append(Vector2(600 - outline[i].x, outline[i].y))
	for side in [-1, 1]:
		var x: int = 300 + side * 154
		var bumper := JOY_BUTTON_LEFT_SHOULDER if side < 0 else JOY_BUTTON_RIGHT_SHOULDER
		var trigger := ("L2" if Pad.sony else "LT") if side < 0 else ("R2" if Pad.sony else "RT")
		_cap(Rect2(x - 42, 12, 84, 44), trigger, UI.ICE if side < 0 else UI.GOLD)
		_cap(Rect2(x - 56, 57, 112, 44), Pad.button_name(bumper), _buttons.get(bumper, LINE))
	draw_colored_polygon(outline, BASE)
	draw_polyline(outline, LINE, 3, true)
	var upper := Vector2(137, 191)
	var lower := Vector2(222, 262)
	_stick(lower if Pad.sony else upper, "LS", UI.GOLD)
	_stick(Vector2(378, 262), "RS", UI.ICE)
	var cross := upper if Pad.sony else lower
	for i in 4:
		var direction := [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT][i] as Vector2
		var color: Color = _buttons.get(JOY_BUTTON_DPAD_UP + i, LINE)
		draw_line(cross, cross + direction * 35, color, 18)
	for i in 4:
		var direction := [Vector2.DOWN, Vector2.RIGHT, Vector2.LEFT, Vector2.UP][i] as Vector2
		var at := Vector2(462, 200) + direction * 47
		var color: Color = _buttons.get(i, LINE)
		draw_circle(at, 22, DARK)
		draw_circle(at, 22, color, false, 2, true)
		if Pad.sony:
			_sony_symbol(i, at, color)
		else:
			_text(at, Pad.button_name(i), color, 26)
	for index in [JOY_BUTTON_BACK, JOY_BUTTON_START]:
		var x := 249 if index == JOY_BUTTON_BACK else 351
		_cap(Rect2(x - 45, 131, 90, 42), Pad.button_name(index), _buttons.get(index, LINE))


func _stick(at: Vector2, label: String, color: Color) -> void:
	draw_circle(at, 46, DARK)
	draw_circle(at, 38, color, false, 3, true)
	draw_circle(at, 32, BASE.lerp(color, 0.14))
	_text(at, label, color, 26)


func _sony_symbol(button: int, at: Vector2, color: Color) -> void:
	match button:
		JOY_BUTTON_A:
			for side in [-1, 1]:
				var corner := Vector2(9, 9 * side)
				draw_line(at - corner, at + corner, color, 3, true)
		JOY_BUTTON_B:
			draw_circle(at, 11, color, false, 3, true)
		JOY_BUTTON_X:
			draw_rect(Rect2(at - Vector2(9, 9), Vector2(18, 18)), color, false, 3)
		JOY_BUTTON_Y:
			var points := PackedVector2Array([at + Vector2(0, -12), at + Vector2(12, 9),
					at + Vector2(-12, 9), at + Vector2(0, -12)])
			draw_polyline(points, color, 3, true)
