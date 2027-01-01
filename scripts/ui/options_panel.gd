extends CenterContainer

signal dismissed
const UI := preload("res://scripts/ui/menu_style.gd")
const Settings := preload("res://scripts/game/game_settings.gd")
const Pad := preload("res://scripts/input/controller_input.gd")
const TABS := ["Gameplay", "Controls", "Audio", "Graphics", "Accessibility"]
const RESOLUTIONS := [Vector2i(1280,720), Vector2i(1600,900), Vector2i(1920,1080), Vector2i(2560,1440), Vector2i(3840,2160)]
var _page: VBoxContainer
var _tabs: VBoxContainer
var _capture := ""
var _capture_button: Button
var _hint: Label
var _scroll: ScrollContainer
var _adjust_timer := Timer.new()
var _dragging := false
var _preview_bus: StringName
var _current_tab := ""

@onready var _menu_audio := $"/root/MenuAudio" as MenuAudioPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_adjust_timer.one_shot = true
	_adjust_timer.timeout.connect(_play_adjustment)
	add_child(_adjust_timer)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := UI.panel(self, Vector2(1420, 820))
	var body := UI.row(panel, 54)
	_tabs = UI.stack(body, 18)
	_tabs.custom_minimum_size.x = 332
	var title := UI.label(_tabs, "OPTIONS", 43, UI.GOLD)
	title.add_theme_font_override("font", UI.TITLE)
	for tab in TABS:
		_menu_audio.watch(UI.button(_tabs, tab, show_tab.bind(tab)), &"select")
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.add_child(spacer)
	_menu_audio.watch(UI.button(_tabs, "BACK", dismiss))
	var right := UI.stack(body)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_scroll)
	_page = UI.stack(_scroll, 14)
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint = UI.label(right, "", 23, UI.ICE)
	add_to_group(&"input_prompts")
	hide()


func open(archive := false) -> void:
	_menu_audio.play(&"open")
	show()
	if archive:
		_archive()
	else:
		show_tab("Gameplay")
		_tabs.get_child(1).grab_focus()


func dismiss() -> void:
	_adjust_timer.stop()
	_menu_audio.play(&"close")
	_capture = ""
	hide()
	dismissed.emit()


func _clear(title: String) -> void:
	_current_tab = title
	_adjust_timer.stop()
	_dragging = false
	while _tabs.get_child_count() > TABS.size() + 3:
		var extra := _tabs.get_child(-1)
		_tabs.remove_child(extra)
		extra.queue_free()
	_capture = ""
	for child in _page.get_children():
		_page.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	_hint.text = "Changes are saved automatically."
	UI.label(_page, title.to_upper(), 36, UI.GOLD)
	_tabs.get_child(0).text = "OPTIONS"
	for i in TABS.size():
		var tab := _tabs.get_child(i + 1) as Button
		tab.show()
		UI.style(tab, TABS[i] == title)


func show_tab(tab: String) -> void:
	_clear(tab)
	match tab:
		"Gameplay":
			_slider("Mouse sensitivity", 20, 250, Settings.preferences.get("sensitivity", 100), "%", _save_option.bind("sensitivity"))
			_slider("Camera field of view", 60, 105, Settings.preferences.get("fov", 78), "°", _save_option.bind("fov"))
			_toggle("Invert vertical look", "inverted", false)
			var camera := _switch("Always aim with camera", Settings.preferences.get("camera_aim", false))
			UI.label(_page, "When off, hold Aim to direct weapons with the camera.", 23, UI.ICE)
			var reticle := _switch("Always show player reticle", Settings.always_show_reticle())
			reticle.toggled.connect(_save_option.bind("always_show_reticle"))
			camera.toggled.connect(func(active: bool):
				if not Settings.preferences.has("always_show_reticle") and not active:
					_save_option(reticle.button_pressed, "always_show_reticle")
				_save_option(active, "camera_aim")
				if active:
					reticle.button_pressed = true
			)
			UI.label(_page, "Show target markers even when Aim is released.", 23, UI.ICE)
		"Controls":
			for action in Settings.ACTIONS:
				var row := _line(String(action).capitalize())
				var b := UI.button(row, _binding_text(action), _capture_next.bind(action))
				_menu_audio.watch(b, &"select")
				b.custom_minimum_size = Vector2(502,52)
				b.clip_text = true
				b.add_theme_font_size_override("font_size", 23)
			UI.label(_page, "CONTROLLER", 32, UI.GOLD)
			UI.label(_page, "Right trigger for throttle. The left stick only steers.", 23, UI.ICE)
			_pad_slider("Steering sensitivity", "pad_steering", 50, 150)
			_pad_slider("Look sensitivity", "pad_look", 25, 250)
			_pad_slider("Left stick deadzone", "pad_left_deadzone", 0, 40)
			_pad_slider("Right stick deadzone", "pad_right_deadzone", 0, 40)
			_toggle("Aim slowdown near targets", "pad_assist", Pad.DEFAULTS.pad_assist)
			_pad_slider("Vibration", "pad_vibration", 0, 100)
			_menu_audio.watch(UI.button(_page, "Restore controls", _reset_controls), &"confirm")
		"Audio":
			for bus in ["Master", "Music", "SFX", "UI"]:
				_slider(bus + " volume", 0, 100, roundi(Settings.volume(bus)*100), "%", _volume.bind(bus), StringName(bus))
			var mute := _switch("Mute all", Settings.is_muted())
			mute.toggled.connect(Settings.set_muted)
			_menu_audio.watch(UI.button(_page, "Restore audio defaults", _reset_audio), &"confirm")
		"Graphics":
			_toggle("Fullscreen", "fullscreen", DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)
			var sizes := RESOLUTIONS.duplicate()
			var current: Vector2i = Settings.preferences.get("resolution", DisplayServer.window_get_size())
			if not sizes.has(current):
				sizes.append(current)
			var labels := []
			for size_px in sizes:
				labels.append("%d × %d" % [size_px.x, size_px.y])
			var resolution := _pick("Window size", labels, sizes.find(current))
			resolution.item_selected.connect(func(i: int): _save_option(sizes[i], "resolution"))
			resolution.disabled = Settings.preferences.get("fullscreen", DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)
			_toggle("V-Sync", "vsync", DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED)
			var fps := [0, 30, 60, 90, 120, 144, 165, 240]
			var limit := _pick("Frame limit", ["Unlimited","30","60","90","120","144","165","240"], maxi(0,fps.find(Engine.max_fps)))
			limit.item_selected.connect(func(i: int): _save_option(fps[i], "fps"))
			var quality := _pick("3D render quality", [
				"Performance · 60%", "Balanced · 80%", "Standard · 100%",
				"Native · Unfiltered", "Native · TAA"
			], Settings.render_quality())
			quality.item_selected.connect(_save_option.bind("quality"))
			UI.label(_page, "Native uses the full window resolution. TAA reduces shimmer in motion.", 23, UI.ICE)
			var sharpen := _switch("Light sharpening", Settings.preferences.get("taa_sharpen", true))
			sharpen.toggled.connect(_save_option.bind("taa_sharpen"))
			sharpen.get_parent().visible = quality.selected == Settings.NATIVE_TAA
			quality.item_selected.connect(func(index: int):
				sharpen.get_parent().visible = index == Settings.NATIVE_TAA)
			var reduced: bool = Settings.preferences.get("reduced", false)
			var blur := _switch("Motion blur", not reduced and Settings.preferences.get("motion_blur", false))
			blur.disabled = reduced
			blur.toggled.connect(_save_option.bind("motion_blur"))
			if reduced:
				UI.label(_page, "Turn off Reduce motion in Accessibility to use motion blur.", 23, UI.ICE)
			var styles := [Settings.SkyStyle.FAILED_TERRAFORMING, Settings.SkyStyle.MARS_V2,
					Settings.SkyStyle.MARS, Settings.SkyStyle.CLASSIC]
			var sky := _pick("Sky style", ["Failed Terraforming", "Mars V2", "Mars V1", "Classic"],
					styles.find(Settings.sky_style()))
			sky.item_selected.connect(func(index: int): _save_option(styles[index], "sky_style"))
			var lens := _pick("Lens effects", ["Off", "Subtle", "Cinematic"], Settings.lens_effects())
			lens.item_selected.connect(_save_option.bind("lens_effects"))
		"Accessibility":
			_toggle("Camera shake", "shake", true)
			_toggle("Reduce motion", "reduced", false)
			var filter := _pick("Color assistance", ["Off","Red weakness","Green weakness","Blue weakness"], Settings.preferences.get("filter",0))
			filter.item_selected.connect(_save_option.bind("filter"))
			_slider("HUD text size", 90, 140, Settings.preferences.get("hud_size",100), "%", _save_option.bind("hud_size"))
	update_input_prompts()
	if Pad.device >= 0:
		var first := _page.get_child(1).get_child(1) as Control
		first.focus_neighbor_top = first.get_path_to(_tabs.get_child(TABS.find(tab) + 1))
		first.grab_focus()


func update_input_prompts() -> void:
	if not visible or not _capture.is_empty() or not TABS.has(_current_tab):
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is HSlider and _page.is_ancestor_of(focus):
		_highlight_slider(focus, true)
	if _current_tab == "Controls":
		for i in Settings.ACTIONS.size():
			_page.get_child(i + 1).get_child(1).text = _binding_text(Settings.ACTIONS[i])
	if Pad.device >= 0:
		_hint.text = "%s / %s   Switch tab       %s   Select       %s   Back" % [
			Pad.button_name(JOY_BUTTON_LEFT_SHOULDER), Pad.button_name(JOY_BUTTON_RIGHT_SHOULDER),
			Pad.button_name(JOY_BUTTON_A), Pad.button_name(JOY_BUTTON_B)]
		if not focus:
			_tabs.get_child(TABS.find(_current_tab) + 1).grab_focus()
	elif _current_tab == "Controls":
		_hint.text = "Select a binding, then press a key, mouse or controller button. Esc cancels."
	else:
		_hint.text = "Changes are saved automatically."


func _line(caption: String) -> HBoxContainer:
	var row := UI.row(_page)
	row.custom_minimum_size.y = 62
	var label := UI.label(row, caption, 28)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return row


func _pad_slider(caption: String, key: String, low: int, high: int) -> void:
	_slider(caption, low, high, Settings.preferences.get(key, Pad.DEFAULTS[key]), "%", _save_option.bind(key))


func _highlight_slider(slider: HSlider, focused: bool) -> void:
	var caption := slider.get_parent().get_child(0) as Label
	caption.add_theme_color_override("font_color", UI.GOLD if focused and Pad.device >= 0 else Color.WHITE)


func _slider(caption: String, low: int, high: int, current: int, unit: String, changed: Callable, preview_bus: StringName = &"") -> void:
	var row := _line(caption)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.value = current
	slider.custom_minimum_size.x = 412
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.add_theme_stylebox_override("slider", UI.box(Color("203653"), Color("354b63"), 6))
	for key in ["grabber_area","grabber_area_highlight"]:
		slider.add_theme_stylebox_override(key, UI.box(UI.GOLD,UI.GOLD,6))
	row.add_child(slider)
	slider.focus_entered.connect(_highlight_slider.bind(slider, true))
	slider.focus_exited.connect(_highlight_slider.bind(slider, false))
	var value := UI.label(row, str(current) + unit, 28, UI.GOLD)
	value.custom_minimum_size.x = 86
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider.drag_started.connect(func():
		_adjust_timer.stop()
		_dragging = true)
	slider.drag_ended.connect(func(moved: bool):
		_dragging = false
		if moved:
			_preview_bus = preview_bus
			_play_adjustment())
	slider.value_changed.connect(func(v: float):
		value.text = str(int(v)) + unit
		changed.call(int(v))
		# Coalesce key repeats, controller adjustments and wheel ticks.
		if not _dragging:
			_preview_bus = preview_bus
			_adjust_timer.start(0.15))


func _play_adjustment() -> void:
	if not is_visible_in_tree():
		return
	if _preview_bus == &"":
		_menu_audio.play(&"toggle")
	else:
		_menu_audio.preview_volume(_preview_bus)


func _switch(caption: String, on: bool) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = on
	b.text = "ON" if on else "OFF"
	b.custom_minimum_size.x = 184
	UI.style(b)
	b.toggled.connect(func(active: bool): b.text = "ON" if active else "OFF")
	_line(caption).add_child(b)
	_menu_audio.watch(b, &"toggle")
	return b


func _toggle(caption: String, key: String, fallback: bool) -> void:
	_switch(caption, Settings.preferences.get(key, fallback)).toggled.connect(_save_option.bind(key))


func _pick(caption: String, names: Array, index: int) -> OptionButton:
	var picker := OptionButton.new()
	for item in names:
		picker.add_item(item)
	picker.select(index)
	picker.custom_minimum_size.x = 360
	UI.style(picker)
	picker.get_popup().add_theme_font_size_override("font_size", 22)
	_line(caption).add_child(picker)
	_menu_audio.watch(picker)
	picker.item_selected.connect(func(_index: int): _menu_audio.play(&"select"))
	return picker


func _save_option(value: Variant, key: String) -> void:
	Settings.remember(key, value)
	if key in ["fullscreen","resolution","fps","vsync"]:
		Settings.apply_video()
		if key == "fullscreen":
			show_tab.call_deferred("Graphics")
	get_tree().call_group("preferences_listener", "apply_preferences")


func _volume(percent: int, bus: String) -> void:
	Settings.set_volume(bus, percent / 100.0)


func _reset_audio() -> void:
	Settings.restore_audio_defaults()
	show_tab("Audio")


func _binding_text(action: String) -> String:
	var names := PackedStringArray()
	for event in InputMap.action_get_events(action):
		names.append(Pad.binding_name(event))
	return "  /  ".join(names) if not names.is_empty() else "Unbound"


func _capture_next(action: String) -> void:
	_capture = action
	_capture_button = _page.get_child(1 + Settings.ACTIONS.find(action)).get_child(1)
	_capture_button.text = "Press a button…"
	_hint.text = "Press a key or button. %s cancels." % Pad.prompt(&"ui_cancel")


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed("ui_cancel") or (_capture.is_empty() and event.is_action_pressed("pause_game")):
		if _capture.is_empty():
			dismiss()
		else:
			_menu_audio.play(&"back")
			_capture_button.text = _binding_text(_capture)
			_capture = ""
			update_input_prompts()
		get_viewport().set_input_as_handled()
		return
	if _capture.is_empty():
		if event is InputEventJoypadButton and TABS.has(_current_tab) and event.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
			var step := 1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1
			show_tab(TABS[posmod(TABS.find(_current_tab) + step, TABS.size())])
			_menu_audio.play(&"select")
			get_viewport().set_input_as_handled()
		return
	var pair := []
	if event is InputEventKey:
		if event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
			return
		pair = ["key",event.physical_keycode]
	elif event is InputEventJoypadButton:
		pair = ["pad",event.button_index]
	elif event is InputEventMouseButton:
		pair = ["mouse",event.button_index]
	else:
		return
	get_viewport().set_input_as_handled()
	for other in Settings.ACTIONS + ["kill_player"]:
		if other != _capture and InputMap.event_is_action(event, other):
			_menu_audio.play(&"invalid")
			_hint.text = "Already used by %s. Choose another input or press %s." % [String(other).capitalize(), Pad.prompt(&"ui_cancel")]
			return
	var binding := [pair]
	for old in InputMap.action_get_events(_capture):
		if old is InputEventJoypadButton and pair[0] != "pad":
			binding.append(["pad",old.button_index])
		elif pair[0] == "pad":
			if old is InputEventKey:
				binding.append(["key",old.physical_keycode])
			elif old is InputEventMouseButton:
				binding.append(["mouse",old.button_index])
	Settings.bind(_capture, binding)
	Settings.remember("bind_" + _capture, binding)
	_menu_audio.play(&"confirm")
	_capture_button.text = _binding_text(_capture)
	_capture = ""
	get_tree().call_group(&"input_prompts", &"update_input_prompts")
	_hint.text = "Binding saved."


func _reset_controls() -> void:
	for action in Settings.ACTIONS:
		Settings.bind(action, [])
		Settings.remember("bind_" + action, [])
	for key in Pad.DEFAULTS:
		Settings.remember(key, Pad.DEFAULTS[key])
	get_tree().call_group(&"preferences_listener", &"apply_preferences")
	get_tree().call_group(&"input_prompts", &"update_input_prompts")
	show_tab("Controls")


func _archive() -> void:
	_clear("Weapon archive")
	_tabs.get_child(0).text = "UNLOCKS"
	for i in TABS.size():
		_tabs.get_child(i+1).hide()
	_tabs.get_child(-1).grab_focus()
	UI.label(_tabs, "Best distance west", 25, UI.ICE)
	UI.label(_tabs, MathUtil.format_distance_m(Settings.preferences.get("best_west",0.0)), 38, UI.GOLD)
	for family in UpgradeCatalog.god_mode_weapon_families():
		var row := UI.row(_page)
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.custom_minimum_size = Vector2(96,96)
		icon.texture = UpgradeCatalog.icon_for(UpgradeCatalog.unlock_id_for(family))
		row.add_child(icon)
		var caption := UI.label(row, UpgradeCatalog.display_name(UpgradeCatalog.unlock_id_for(family)), 30)
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var found: bool = Settings.preferences.get("seen_" + family, false)
		UI.label(row, "Discovered" if found else "Not used yet", 25, UI.GOLD if found else UI.ICE)
	_hint.text = "Discover weapons by equipping them. All five are available at the start."
