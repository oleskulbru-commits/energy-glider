extends TextureButton

## First-launch prompt. Keep the keyboard and pad bindings visible together.
const UI := preload("res://scripts/ui/menu_style.gd")
const Pad := preload("res://scripts/input/controller_input.gd")
var _fade: Tween


func _ready() -> void:
	accessibility_name = "Press A or Space to begin"
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = -320
	offset_right = 320
	offset_top = -162
	offset_bottom = -72
	add_to_group(&"input_prompts")
	if not GameSettings.preferences.get("reduced", false):
		modulate.a = 0.0
		_fade = create_tween()
		_fade.tween_property(self, "modulate:a", 1.0, 0.42).set_delay(0.55)


func update_input_prompts() -> void:
	queue_redraw()


func _input(event: InputEvent) -> void:
	# Consume Accept even if the mouse has moved focus off the prompt.
	if event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		if not disabled:
			pressed.emit()


func dismiss() -> void:
	disabled = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _fade:
		_fade.kill()
	create_tween().tween_property(self, "modulate:a", 0.0, 0.16)


func _draw() -> void:
	var hot := is_hovered() and not disabled
	var gold := Color("ffedbc") if hot else UI.GOLD
	var edge := PackedVector2Array([Vector2(1,45), Vector2(45,1), Vector2(595,1),
			Vector2(639,45), Vector2(595,89), Vector2(45,89)])
	draw_colored_polygon(edge, Color("1b2738ee") if hot else Color("121928dc"))
	edge.append(edge[0])
	draw_polyline(edge, Color("25170eb0"), 5.0, true)
	draw_polyline(edge, gold, 2.5 if hot else 1.5, true)
	for x in [42, 598]:
		draw_circle(Vector2(x,45), 3, gold)
	var ink := Color("171d2a")
	var cream := Color("fff1d1")
	draw_string(UI.BOLD, Vector2(62,57), "PRESS", HORIZONTAL_ALIGNMENT_CENTER, 102, 36, cream)
	draw_circle(Vector2(205,45), 24, gold, true, -1, true)
	var confirm := "×" if Pad.button_name(JOY_BUTTON_A) == "Cross" else "A"
	draw_string(UI.BOLD, Vector2(181,57), confirm, HORIZONTAL_ALIGNMENT_CENTER, 48, 37, ink)
	draw_string(UI.BOLD, Vector2(240,55), "OR", HORIZONTAL_ALIGNMENT_CENTER, 54, 29, cream)
	draw_rect(Rect2(306,22,116,46), gold)
	draw_string(UI.BOLD, Vector2(306,56), "SPACE", HORIZONTAL_ALIGNMENT_CENTER, 116, 32, ink)
	draw_string(UI.BOLD, Vector2(436,57), "TO BEGIN", HORIZONTAL_ALIGNMENT_CENTER, 148, 36, cream)
