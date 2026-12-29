extends Label

## Menu legend and focus recovery. Hidden for mouse/keyboard, with no idle polling.
const Pad := preload("res://scripts/input/controller_input.gd")
const UI := preload("res://scripts/ui/menu_style.gd")

var _panel: Control
var _initial: BaseButton
var _back := false
var _scroll: ScrollContainer
var _adjust := false


func mount(host: Node, panel: Control, initial: BaseButton, back := true,
		scroll: ScrollContainer = null, adjust := false) -> void:
	_panel = panel
	_initial = initial
	_back = back
	_scroll = scroll
	_adjust = adjust
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_theme_font_override("font", UI.BOLD)
	add_theme_font_size_override("font_size", 23)
	add_theme_color_override("font_color", Color("fff1cf"))
	add_theme_color_override("font_outline_color", Color("101728e0"))
	add_theme_constant_override("outline_size", 5)
	host.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	# The loadout and tower frames extend to 46 px above the bottom of the canvas.
	offset_top = -40
	offset_bottom = -2
	add_to_group(&"input_prompts")
	_panel.visibility_changed.connect(update_input_prompts)
	update_input_prompts()


func update_input_prompts() -> void:
	# The loadout briefly renders behind the title to warm up its shaders.
	# Never take focus away from Play during that hidden frame.
	var layer := _panel.get_canvas_layer_node()
	visible = Pad.device >= 0 and _panel.is_visible_in_tree() and (not layer or layer.layer >= 0)
	set_process(visible and _scroll != null)
	if not visible:
		return
	text = "D-PAD   NAVIGATE       %s   SELECT" % Pad.button_name(JOY_BUTTON_A).to_upper()
	if _scroll:
		text += "       RS   SCROLL"
	if _adjust:
		text += "       %s / %s   ADJUST" % [Pad.button_name(JOY_BUTTON_LEFT_SHOULDER), Pad.button_name(JOY_BUTTON_RIGHT_SHOULDER)]
	if _back:
		text += "       %s   BACK" % Pad.button_name(JOY_BUTTON_B).to_upper()
	restore_focus.call_deferred()


func restore_focus() -> void:
	if not is_visible_in_tree() or not _panel.is_visible_in_tree():
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus and _panel.is_ancestor_of(focus) and not (focus is BaseButton and focus.disabled):
		return
	if _initial and _initial.is_visible_in_tree() and not _initial.disabled:
		_initial.grab_focus()
		return
	for button: BaseButton in _panel.find_children("*", "BaseButton", true, false):
		if button.is_visible_in_tree() and not button.disabled and button.focus_mode == Control.FOCUS_ALL:
			button.grab_focus()
			return


func _process(delta: float) -> void:
	var axis := Pad.look().y
	if absf(axis) > 0.02:
		_scroll.scroll_vertical += roundi(axis * delta * 960.0)
