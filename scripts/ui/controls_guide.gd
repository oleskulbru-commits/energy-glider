extends Control

signal dismissed

const UI := preload("res://scripts/ui/menu_style.gd")
const Pad := preload("res://scripts/input/controller_input.gd")
const Diagram := preload("res://scripts/ui/controls_diagram.gd")
const EXTENT := Vector2(1620, 796)
const MENU_COLOR := Color("d8e4f5")
const MOVEMENT := {
	&"move_forward": "Throttle", &"brake": "Brake",
	&"steer_left": "Steer left", &"steer_right": "Steer right",
	&"boost": "Boost", &"jump": "Jump",
}

@onready var _audio := $"/root/MenuAudio" as MenuAudioPlayer
var _frame: PanelContainer
var _desktop_tab: Button
var _pad_tab: Button
var _movement: VBoxContainer
var _other: VBoxContainer
var _diagram := Diagram.new()
var _hint: Label
var _back: Button
var controller := false
var _sony := false


func _ready() -> void:
	hide()
	add_to_group(&"input_prompts")
	_frame = UI.panel(self, EXTENT)
	var content := UI.stack(_frame, 22)
	var header := UI.row(content, 12)
	var title := UI.label(header, "CONTROLS", 46, UI.GOLD)
	title.add_theme_font_override("font", UI.TITLE)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	_desktop_tab = UI.button(header, "KEYBOARD & MOUSE", _select.bind(false))
	_pad_tab = UI.button(header, "CONTROLLER", _select.bind(true))
	for tab in [_desktop_tab, _pad_tab]:
		tab.custom_minimum_size.x = 302
		tab.focus_mode = FOCUS_NONE
		_audio.watch(tab)
	_rule(content)
	var body := UI.row(content, 36)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	_movement = UI.stack(body, 0)
	_diagram.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_child(_diagram)
	_other = UI.stack(body, 0)
	for column in [_movement, _other]:
		column.custom_minimum_size.x = 428
	_rule(content)
	var footer := UI.row(content)
	_hint = UI.label(footer, "", 26, UI.ICE)
	_hint.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.label(footer, "Change bindings in Options / Controls", 25, MENU_COLOR)
	_back = UI.button(footer, "", dismissed.emit)
	_back.custom_minimum_size.x = 232
	_audio.watch(_back)
	get_viewport().size_changed.connect(_fit)
	_fit()


func _fit() -> void:
	var screen := get_viewport().get_visible_rect().size
	var fit := minf(1.0, minf(screen.x / 1750.0, screen.y / 1030.0))
	custom_minimum_size = EXTENT * fit
	_frame.scale = Vector2.ONE * fit


func open(use_controller: bool) -> void:
	controller = use_controller
	show()
	_build_layout()
	update_input_prompts()
	_back.grab_focus()


func _select(use_controller: bool) -> void:
	if controller == use_controller:
		return
	_audio.play(&"select")
	controller = use_controller
	_build_layout()


func handle_navigation(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion or not event.is_pressed() or event.is_echo():
		return false
	if (event is InputEventKey and event.keycode == KEY_TAB) or (event is InputEventJoypadButton
			and event.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]):
		_select(not controller)
	elif event.is_action_pressed(&"ui_left"):
		_select(false)
	elif event.is_action_pressed(&"ui_right"):
		_select(true)
	else:
		return false
	return true


func update_input_prompts() -> void:
	if not visible:
		return
	# Moving the mouse changes the navigation hints, not the selected tab.
	if controller and _sony != Pad.sony:
		_build_layout()
	if Pad.device >= 0:
		_hint.text = "%s / %s    Switch layout" % [Pad.button_name(JOY_BUTTON_LEFT_SHOULDER), Pad.button_name(JOY_BUTTON_RIGHT_SHOULDER)]
		_back.text = Pad.button_name(JOY_BUTTON_B).to_upper() + "    BACK"
	else:
		_hint.text = "TAB    Switch layout"
		_back.text = "ESC    BACK"


func _build_layout() -> void:
	_sony = Pad.sony
	UI.style(_desktop_tab, not controller)
	UI.style(_pad_tab, controller)
	for column in [_movement, _other]:
		for item in column.get_children():
			item.free()
	_section(_movement, "MOVEMENT", UI.GOLD)
	for action in MOVEMENT:
		_binding(_movement, MOVEMENT[action], UI.GOLD, action)
	_section(_other, "CAMERA", UI.ICE)
	_binding(_other, "Look around", UI.ICE, &"", "Right stick" if controller else "Mouse")
	_binding(_other, "Aim" if GameSettings.preferences.get("camera_aim", false) else "Hold to aim", UI.ICE, &"aim")
	_binding(_other, "Cycle view", UI.ICE, &"cycle_camera")
	if not controller:
		_binding(_other, "Zoom", UI.ICE, &"", "Scroll wheel")
	_section(_other, "MENUS", MENU_COLOR)
	_binding(_other, "Pause", MENU_COLOR, &"pause_game")
	_binding(_other, "Controls", MENU_COLOR, &"show_controls")
	_diagram.set_layout(controller)


func _rule(parent: Container) -> void:
	var line := ColorRect.new()
	line.color = Color("31465e")
	line.custom_minimum_size.y = 2.0
	parent.add_child(line)


func _section(parent: Container, title: String, color: Color) -> void:
	var label := UI.label(parent, title, 30, color)
	label.custom_minimum_size.y = 50
	_rule(parent)


func _binding(parent: Container, caption: String, color: Color, action: StringName, fixed := "") -> void:
	var row := UI.row(parent, 8)
	row.name = action if action != &"" else StringName(caption)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	var title := UI.label(row, caption, 28, Color("edf3ff"))
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	var keys := PackedStringArray()
	if not fixed.is_empty():
		keys.append(fixed)
	else:
		for event in InputMap.action_get_events(action):
			if (event is InputEventJoypadButton or event is InputEventJoypadMotion) == controller:
				keys.append(Pad.binding_name(event))
	for key in keys:
		var cap := UI.label(row, key, 25, color)
		cap.add_theme_font_override("font", UI.BOLD)
		cap.custom_minimum_size = Vector2(46, 39)
		cap.size_flags_vertical = SIZE_SHRINK_CENTER
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var box := UI.box(Color(color, 0.09), Color(color, 0.42))
		box.set_corner_radius_all(6)
		box.content_margin_left = 12
		box.content_margin_right = 12
		cap.add_theme_stylebox_override("normal", box)
