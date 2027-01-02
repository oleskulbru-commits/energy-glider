extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/ui/verify_controls_guide.gd
const Pad := preload("res://scripts/input/controller_input.gd")
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _press(event: InputEvent) -> void:
	for down in [true, false]:
		var input := event.duplicate() as InputEvent
		input.pressed = down
		Input.parse_input_event(input)
		await process_frame
	await process_frame


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	await _press(event)


func _button(index: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 7
	event.button_index = index
	await _press(event)


func _click(button: Button) -> void:
	var event := InputEventMouseButton.new()
	event.position = root.get_final_transform() * button.get_global_rect().get_center()
	event.global_position = event.position
	event.button_index = MOUSE_BUTTON_LEFT
	await _press(event)


func _check_weapon_layout(hud: GliderHUD) -> void:
	var single := RunUpgradeState.new()
	single.grant_weapon(UpgradeCatalog.FAMILY_RIFLE)
	var full := RunUpgradeState.new()
	for family in [UpgradeCatalog.FAMILY_RIFLE, UpgradeCatalog.FAMILY_LASER,
			UpgradeCatalog.FAMILY_TESLA, UpgradeCatalog.FAMILY_ROCKET]:
		full.grant_weapon(family)
	var screen := root.get_visible_rect().size
	var unit := minf(screen.x / 1280.0, screen.y / 720.0)
	var inset := GliderHUD.Readouts.INSET * unit
	hud._aim_chip.show()
	for percent in [90, 100, 140]:
		GameSettings.preferences.hud_size = percent
		hud.apply_preferences()
		var scale_factor: float = unit * percent / 100.0
		for loadout in [single, full]:
			hud._readouts.set_loadout(loadout)
			await process_frame
			var bounds := hud._controls_shortcut.get_global_rect()
			_check(root.get_visible_rect().encloses(bounds), "Controls shortcut outside viewport")
			_check(is_equal_approx(bounds.position.x, inset.x), "Controls should align with weapon icons")
			var aim := hud._aim_chip.get_global_rect()
			_check(root.get_visible_rect().encloses(aim), "Aim hint outside viewport")
			_check(is_equal_approx(aim.position.x, bounds.position.x)
					and is_equal_approx(aim.size.y, bounds.size.y), "Align Aim and Controls at every HUD size")
			_check(aim.end.y <= bounds.position.y, "Aim overlaps Controls")
			var top := screen.y - inset.y + GliderHUD.Readouts.WeaponReadout.ICON_RECT.position.y * scale_factor
			var slot := GliderHUD.Readouts.WeaponReadout.SLOT * scale_factor
			if loadout == full and inset.x + 4 * slot.x > hud._safe_chip.position.x:
				top -= slot.y
			var gap := top - bounds.end.y
			_check(gap > 0.0 and gap < 16.0 * scale_factor, "Controls should sit just above the top weapon row")
	single.free()
	full.free()
	GameSettings.preferences.hud_size = 100
	hud.apply_preferences()


func _run() -> void:
	GameSettings.load_preferences()
	for action in GameSettings.ACTIONS:
		GameSettings.bind(action, [])
	var rig := PlayerRig.new()
	var health := PlayerHealth.new()
	health.name = "PlayerHealth"
	rig.add_child(health)
	root.add_child(rig)
	var hud := preload("res://scenes/ui/glider_hud.tscn").instantiate() as GliderHUD
	rig.add_child(hud)
	var menu := preload("res://scenes/ui/pause_menu.tscn").instantiate() as PauseMenu
	root.add_child(menu)
	var guide := menu._guide
	var shortcut := hud._controls_shortcut
	await process_frame
	_check(shortcut.is_visible_in_tree() and not guide.visible, "HUD shortcut missing before pause")
	_check(hud._controls_keys[0] == "F1", "Show F1 on the flight HUD from the start")
	_check(hud._aim_keys[0] == "RMB" and "Right-click" in hud._aim_chip.accessibility_name,
			"Use a compact mouse keycap and a readable accessibility label")
	await _key(KEY_F1)
	_check(paused and guide.is_visible_in_tree() and not guide.controller, "F1 should open keyboard layout")
	_check(guide._movement.get_node("move_forward").get_child_count() == 3, "Missing alternate throttle key")
	_check(not guide._diagram._keys.has(KEY_Q) and not guide._diagram._keys.has(KEY_E),
			"Keyboard diagram should leave Q and E unassigned by default")
	_check(guide._other.has_node("Zoom"), "Mouse zoom missing")
	await _key(KEY_TAB)
	_check(guide.controller and not guide._other.has_node("Zoom"), "Tab should show controller layout")
	_check(guide._movement.get_node("brake").get_child(1).text == "B", "Controller brake should be B")
	_check(guide._movement.get_node("move_forward").get_child(1).text == "RT", "Throttle should be RT")
	_check(not guide._diagram._buttons.has(JOY_BUTTON_LEFT_SHOULDER)
			and not guide._diagram._buttons.has(JOY_BUTTON_RIGHT_SHOULDER),
			"Shoulder buttons are menu shortcuts, not flight controls")
	await _key(KEY_LEFT)
	_check(not guide.controller, "Left should show keyboard layout")
	await _click(guide._pad_tab)
	_check(guide.controller, "Mouse tab selection failed")
	await _click(guide._back)
	_check(not paused and not menu.is_open(), "Direct entry should return to gameplay")

	await _button(JOY_BUTTON_BACK)
	_check(paused and guide.visible and guide.controller, "View should open controller layout")
	_check("View" in shortcut.accessibility_name, "HUD should show pad shortcut")
	_check(hud._aim_keys == PackedStringArray(["RMB", "LT"]), "Show mouse and controller Aim inputs")
	await _button(JOY_BUTTON_LEFT_SHOULDER)
	_check(not guide.controller, "LB should switch tabs")
	await _button(JOY_BUTTON_DPAD_RIGHT)
	_check(guide.controller, "D-pad should switch tabs")
	Pad.sony = true
	hud.update_input_prompts()
	_check(hud._aim_keys[1] == "L2", "PlayStation Aim trigger")
	guide.update_input_prompts()
	_check(guide._movement.get_node("brake").get_child(1).text == "Circle", "PlayStation face labels")
	_check(guide._other.get_node("show_controls").get_child(1).text == "Share", "PlayStation shortcut")
	Pad.sony = false
	hud.update_input_prompts()
	guide.update_input_prompts()
	await _button(JOY_BUTTON_B)
	_check(not paused and not menu.is_open(), "B should return to gameplay")
	_check(shortcut.is_visible_in_tree() and hud._controls_keys == PackedStringArray(["F1", "View"]),
			"Controller input should keep F1 visible beside View in flight")
	await _check_weapon_layout(hud)
	await _button(JOY_BUTTON_START)
	await _button(JOY_BUTTON_DPAD_DOWN)
	await _button(JOY_BUTTON_DPAD_DOWN)
	await _button(JOY_BUTTON_A)
	_check(guide.visible and not menu._layout.visible, "Pause / Controls should open guide")
	await _button(JOY_BUTTON_B)
	_check(paused and menu._controls_button.has_focus(), "Closing nested guide must restore pause focus")
	menu._open_options()
	await _key(KEY_F1)
	_check(menu._options.visible and not guide.visible, "Shortcut must not interrupt Options")
	menu._options.dismiss()
	await _key(KEY_ESCAPE)
	menu._process(1.0)

	GameSettings.bind("show_controls", [["key", KEY_F2]])
	GameSettings.bind("aim", [["key", KEY_J]])
	GameSettings.bind("jump", [["key", KEY_Z]])
	call_group(&"input_prompts", &"update_input_prompts")
	_check("F2" in shortcut.accessibility_name, "HUD did not pick up remap")
	_check(hud._aim_keys[0] == "J", "Aim hint should follow remapped inputs")
	await _key(KEY_F1)
	_check(not paused, "Old shortcut still opens guide")
	await _key(KEY_F2)
	_check(guide.visible and guide._movement.get_node("jump").get_child(1).text == "Z", "Stale jump binding")
	_check(guide._diagram._keys.has(KEY_Z) and not guide._diagram._keys.has(KEY_SPACE), "Stale diagram")
	await _key(KEY_F2)
	_check(not paused and not menu.is_open(), "Remapped shortcut should toggle guide")
	menu._process(1.0)
	paused = true
	await _key(KEY_F2)
	_check(paused and not menu.is_open(), "Shortcut must not take over a different pause")
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _click(shortcut)
	_check(guide.is_visible_in_tree(), "HUD button should open guide with free cursor")
	await _key(KEY_ESCAPE)
	_check(not paused, "Esc should resume direct entry")
	GameSettings.bind("show_controls", [["mouse", MOUSE_BUTTON_LEFT], ["pad", JOY_BUTTON_LEFT_STICK]])
	await _button(JOY_BUTTON_LEFT_STICK)
	_check(guide.visible and guide.controller, "Remapped pad shortcut should open controller layout")
	_check(hud._controls_keys == PackedStringArray([Pad.prompt(&"show_controls", false), "LS click"]),
			"Controller input should preserve the remapped desktop button")
	await _click(guide._desktop_tab)
	_check(guide.visible and not guide.controller, "Click remap should not block tab buttons")
	await _click(guide._back)
	_check(not paused, "Click remap should not block Back")
	menu.free()
	rig.free()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(root.get_node("MenuAudio"))
	_check(await audio.wait_for_release(self), "Menu audio did not finish")
	if not _failed:
		print("Controls guide verification passed.")
	quit(1 if _failed else 0)
