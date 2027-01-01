extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/input/verify_controller.gd
## Send real input events through the window, including while menus pause the tree.
const Pad := preload("res://scripts/input/controller_input.gd")
const DEVICE := 7
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = DEVICE
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	await process_frame


func _press(button: JoyButton, action := &"") -> void:
	for down in [true, false]:
		await _button(button, down)
		if action != &"":
			_check(Input.is_action_pressed(action) == down, "Bad button mapping for " + action)
	await process_frame


func _button(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = DEVICE
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	await process_frame


func _run() -> void:
	var original := GameSettings.save_path
	GameSettings.save_path = OS.get_temp_dir().path_join("eg_controller_%s.cfg" % OS.get_process_id())
	GameSettings.load_preferences()
	for action in GameSettings.ACTIONS:
		GameSettings.bind(action, [])
	GameSettings.preferences.reduced = true
	call_group(&"preferences_listener", &"apply_preferences")
	await _check_ride()
	await _check_menus()
	await _check_tower()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(root.get_node("MenuAudio"))
	_check(await audio.wait_for_release(self), "Menu audio did not finish")
	DirAccess.remove_absolute(GameSettings.save_path)
	GameSettings.save_path = original
	if not _failed:
		print("Controller verification passed.")
	quit(int(_failed))


func _check_ride() -> void:
	var controls := GliderInput.new()
	root.add_child(controls)
	await _axis(JOY_AXIS_LEFT_X, 0.1)
	await _axis(JOY_AXIS_RIGHT_Y, 0.08)
	_check(Pad.device < 0 and controls.get_steer() == 0 and Pad.look().is_zero_approx(), "Stick drift")
	await _axis(JOY_AXIS_RIGHT_Y, 0.0)
	await _axis(JOY_AXIS_LEFT_X, 0.6)
	_check(controls.get_steer() > 0 and controls.get_steer() < 0.5, "Missing steering curve")
	await _axis(JOY_AXIS_LEFT_Y, -0.8)
	_check(not controls.is_forward_held(), "Left stick should not accelerate")
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 0.8)
	_check(controls.throttle() > 0.7 and controls.throttle() < 0.85, "Throttle should use the full trigger range")
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	for direction in [-1.0, 1.0]:
		await _axis(JOY_AXIS_LEFT_X, 0.8 * direction)
		await _axis(JOY_AXIS_LEFT_Y, -0.6)
		_check(not controls.is_brake_held() and controls.throttle() == 1.0, "Diagonal steering slowed the glider")
		await _axis(JOY_AXIS_LEFT_Y, 0.6)
		_check(not controls.is_brake_held() and controls.throttle() == 1.0, "Pulling down in a turn applied the brake")
		await _button(JOY_BUTTON_B, true)
		_check(controls.brake_pressure() == 1.0 and controls.get_steer() * direction > 0.0,
				"B should brake while steering with RT held")
		await _button(JOY_BUTTON_B, false)
		_check(not controls.is_brake_held() and controls.throttle() == 1.0, "Releasing brake lost RT throttle")
		await _axis(JOY_AXIS_LEFT_Y, 0.0)
		await _axis(JOY_AXIS_LEFT_X, direction)
		_check(controls.get_steer() == direction and controls.throttle() == 1.0, "Lost throttle at full lock")
	_check(not controls.is_boost_held() and Pad.prompt(&"move_forward") == "RT", "RT should only accelerate")
	await _button(JOY_BUTTON_X, true)
	_check(controls.is_boost_held() and controls.throttle() == 1.0, "Hold X to boost while steering")
	await _button(JOY_BUTTON_X, false)
	_check(not controls.is_boost_held() and controls.throttle() == 1.0, "Release boost back to full cruise")
	await _axis(JOY_AXIS_LEFT_X, 0.0)
	await _axis(JOY_AXIS_RIGHT_X, 1.0)
	_check(Pad.look().is_equal_approx(Vector2.RIGHT), "Right stick look")
	await _axis(JOY_AXIS_RIGHT_X, 0.0)
	await _axis(JOY_AXIS_TRIGGER_LEFT, 0.8)
	_check(Input.is_action_pressed(&"aim") and controls.throttle() == 1.0, "LT should aim independently")
	_check_aim()
	await _axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _axis(JOY_AXIS_LEFT_Y, 1.0)
	_check(controls.brake_pressure() == 0.0 and not controls.is_forward_held(), "Stick down changed speed")
	await _axis(JOY_AXIS_LEFT_Y, 0.0)
	_check(Pad.prompt(&"brake") == "B", "Wrong controller brake prompt")
	await _press(JOY_BUTTON_B, &"brake")
	await _press(JOY_BUTTON_Y, &"cycle_camera")
	for action in ["strafe_left", "strafe_right"]:
		_check(not InputMap.has_action(action) and not GameSettings.ACTIONS.has(action),
				"Retired movement binding still available in Controls: " + action)
	for shoulder in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		await _button(shoulder, true)
		for action in GameSettings.ACTIONS:
			_check(not Input.is_action_pressed(action), "Shoulder button unexpectedly triggered " + action)
		await _button(shoulder, false)
	GameSettings.bind("jump", [["key", KEY_J]])
	await _press(JOY_BUTTON_A, &"jump")
	GameSettings.bind("jump", [["pad", JOY_BUTTON_RIGHT_STICK]])
	await _press(JOY_BUTTON_RIGHT_STICK, &"jump")
	var space := InputEventKey.new()
	space.physical_keycode = KEY_SPACE
	_check(space.is_action(&"jump"), "Controller rebinding removed the keyboard default")
	GameSettings.bind("jump", [])
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_RIGHT
	mouse.pressed = true
	Input.parse_input_event(mouse)
	await process_frame
	_check(Pad.device == -1 and Input.is_action_pressed(&"aim") and Pad.prompt(&"aim") == "Right-click", "Mouse takeover")
	mouse = mouse.duplicate()
	mouse.pressed = false
	Input.parse_input_event(mouse)
	await process_frame
	var forward := InputEventKey.new()
	forward.physical_keycode = KEY_W
	forward.pressed = true
	Input.parse_input_event(forward)
	await process_frame
	_check(controls.throttle() == 1.0 and not Input.is_action_pressed(&"aim"), "Keyboard should still give full cruise")
	forward = forward.duplicate()
	forward.pressed = false
	Input.parse_input_event(forward)
	await process_frame
	controls.free()


func _check_aim() -> void:
	var rig := PlayerRig.new()
	root.add_child(rig)
	var camera := GliderCamera.new()
	rig.add_child(camera)
	rig._camera = camera
	rig._look_input_enabled = true
	var hud := preload("res://scenes/ui/glider_hud.tscn").instantiate() as GliderHUD
	rig.add_child(hud)
	hud._camera = camera
	var enemy := SwarmPill.new()
	root.add_child(enemy)
	enemy.position = Vector3.FORWARD * 12.0
	hud._bracket_for(enemy, true).tracked = true
	hud._update_aim_lock_reticles(true, true, 0.2)
	_check(rig.stick_aim_scale < 1.0 and rig.stick_aim_scale > 0.6, "Center lock should gently slow the stick")
	hud._update_aim_lock_reticles(false, false, 0.2)
	_check(rig.stick_aim_scale == 1.0, "Slowdown persisted after releasing aim")
	_check_feedback(rig)
	enemy.free()
	rig.free()


func _check_feedback(rig: PlayerRig) -> void:
	CameraImpactShake.request(self, Vector3.LEFT * 50, 0.9, 30.0, true)
	_check(Pad._pulse_strength == 0.0, "Distant blasts should not rumble")
	CameraImpactShake.request(self, Vector3.LEFT * 10, 0.9, 30.0, true)
	_check(Pad._pulse_strength > 0.0, "Nearby blast feedback")
	Pad.stop_vibration()
	rig._boost_feedback()
	var boost := Pad._pulse_strength
	Pad.pulse(0.1, 0.1, 0.05)
	_check(boost > 0.0 and Pad._pulse_strength == boost, "A weaker pulse interrupted boost")
	rig._landing_feedback(14.0)
	_check(Pad._pulse_strength > boost, "Hard landing feedback")
	Pad.stop_vibration()
	rig._damage_feedback(10)
	_check(Pad._pulse_strength > 0.0, "Damage feedback")
	rig.release_look_mouse()
	_check(Pad._pulse_strength == 0.0, "Feedback must stop in menus")


func _check_menus() -> void:
	var picker := preload("res://scenes/ui/weapon_select_menu.tscn").instantiate() as WeaponSelectMenu
	picker.staging = true
	root.add_child(picker)
	picker.open()
	await _press(JOY_BUTTON_X)
	_check(Pad.device == DEVICE and Pad.prompt(&"aim") == "LT", "Controller takeover")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_A)
	_check(picker._selected == UpgradeCatalog.FAMILY_LASER and picker._start_button.has_focus(), "Launch selection")
	await _press(JOY_BUTTON_DPAD_UP)
	_check(picker._laser_button.has_focus(), "Revisit the selected weapon")
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check(picker._start_button.has_focus(), "Return to Start Run")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check(picker._god_mode_button.has_focus(), "Loadout action row")
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_B)
	_check(picker._god_mode_button.has_focus() and paused, "Back from God Mode")
	picker.free()
	paused = false

	var rig := PlayerRig.new()
	var health := PlayerHealth.new()
	health.name = "PlayerHealth"
	rig.add_child(health)
	root.add_child(rig)
	var menu := preload("res://scenes/ui/pause_menu.tscn").instantiate() as PauseMenu
	root.add_child(menu)
	await _press(JOY_BUTTON_B)
	_check(not paused, "Cancel should not pause a run")
	await _press(JOY_BUTTON_START)
	_check(paused and menu._resume_button.has_focus(), "Start should pause")
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_RIGHT_SHOULDER)
	_check(menu._options.visible and menu._options._current_tab == "Controls", "Controls tab")
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_B)
	_check(menu._options.visible and menu._options._capture.is_empty(), "Cancel binding capture")
	for i in GameSettings.ACTIONS.size():
		await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check(Pad.steer_gain > 1.0, "D-pad should adjust steering")
	GameSettings.load_preferences()
	_check(GameSettings.preferences.get("pad_steering", 0) > 100, "Steering adjustment was not saved")
	await _press(JOY_BUTTON_B)
	_check(paused and menu._options_button.has_focus(), "Return to pause")
	await _press(JOY_BUTTON_B)
	_check(not paused and not menu.is_open(), "Return to the run")
	menu.free()
	rig.free()


func _check_marker(menu: UpgradeTowerMenu, target: Control) -> void:
	var marker := menu._pad_focus
	_check(marker.is_visible_in_tree() and marker.get_global_rect().is_equal_approx(target.get_global_rect()),
			"Controller marker should frame " + str(target.name))


func _check_tower() -> void:
	var menu := preload("res://scenes/ui/upgrade_tower_menu.tscn").instantiate() as UpgradeTowerMenu
	root.add_child(menu)
	var tower := UpgradeTower.new()
	tower.tower_index = 1
	var state := RunUpgradeState.new()
	root.add_child(state)
	state.grant_starter(UpgradeCatalog.FAMILY_RIFLE)
	state._offers[1] = PackedStringArray(["health_common", "damage_common", "steering_common"])
	state._reroll_tower = tower.tower_index
	state.rerolls_left = 1
	var audio := root.get_node("MenuAudio") as MenuAudioPlayer
	var ticks: Array[StringName] = []
	var listen := func(cue: StringName, bus: StringName):
		if cue == &"focus":
			ticks.append(bus)
	audio.cue_started.connect(listen)
	menu.open_for(tower, state, null)
	for i in 5:
		await process_frame
	_check_marker(menu, menu._card_frames[0])
	_check(ticks.is_empty(), "Opening the tower triggered a navigation tick")
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check(ticks.is_empty(), "A blocked move triggered a navigation tick")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check(ticks == [&"UI"] and audio._tick.playing and not audio._tick.stream_paused,
			"Moving to a card must play a UI tick during the visit pause")
	await _press(JOY_BUTTON_A)
	_check(ticks.size() == 1, "Selecting a card doubled the navigation tick")
	# The tower disables confirmation while its reward reels spin.
	for i in 180:
		if not menu._rolling_rewards:
			break
		await process_frame
	_check(menu._selected_slots == [1] and not menu._keep_button.disabled, "Upgrade selection")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check_marker(menu, menu._card_frames[2])
	_check(menu._glows[1].visible and not menu._glows[2].visible, "D-pad focus moved the gold selection")
	await _press(JOY_BUTTON_DPAD_UP)
	_check_marker(menu, menu._reroll)
	_check(ticks.size() == 3, "Missing card or reroll navigation tick")
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check(menu._keep_button.has_focus(), "Keep must be reachable")
	_check_marker(menu, menu._keep_button)
	await _press(JOY_BUTTON_DPAD_LEFT)
	_check(menu._wait_button.has_focus(), "Wait until dawn must be reachable")
	_check_marker(menu, menu._wait_button)
	_check(ticks.size() == 6, "Expected one tick per move through the tower actions")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check(menu._reward_slots[0].has_focus(), "Reward details must be reachable")
	_check_marker(menu, menu._reward_slots[0])
	_check(ticks.size() == 8, "Moving onto a reward must play one tick")
	audio.cue_started.disconnect(listen)
	root.get_node("ControllerInput")._connection_changed(DEVICE, false)
	_check(Pad.device == -1, "Disconnect should restore desktop prompts")
	_check(not menu._pad_focus.visible, "Disconnect should hide the controller marker")
	menu.free()
	state.free()
	tower.free()
	paused = false
