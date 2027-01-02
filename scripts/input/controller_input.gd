extends Node

## One local rider. The most recent deliberate input owns prompts and vibration.
const LEFT_ACTIONS := [&"steer_left", &"steer_right"]
const DEFAULTS := {
	"pad_steering": 100, "pad_look": 100, "pad_left_deadzone": 18, "pad_right_deadzone": 14,
	"pad_assist": true, "pad_vibration": 75,
}
const XBOX := ["A", "B", "X", "Y", "View", "Guide", "Start", "LS click", "RS click", "LB", "RB"]
const SONY := ["Cross", "Circle", "Square", "Triangle", "Share", "PS", "Options", "L3", "R3", "L1", "R1"]
static var device := -1
static var sony := false
static var steer_gain := 1.0
static var look_gain := 1.0
static var left_deadzone := 0.18
static var right_deadzone := 0.14
static var assist := true
static var vibration := 0.75
static var _next_pulse_ms := 0
static var _pulse_strength := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Keep the engine's keyboard bindings for Accept and its native D-pad navigation.
	var accept := InputEventJoypadButton.new()
	accept.device = -1
	accept.button_index = JOY_BUTTON_A
	if not InputMap.action_has_event(&"ui_accept", accept):
		InputMap.action_add_event(&"ui_accept", accept)
	add_to_group(&"preferences_listener")
	apply_preferences()
	# Window input also sees events consumed by a modal or forwarded into the game viewport.
	get_window().window_input.connect(_on_input)
	Input.joy_connection_changed.connect(_connection_changed)
	_update_button_family()


func apply_preferences() -> void:
	var prefs := GameSettings.preferences
	steer_gain = clampf(prefs.get("pad_steering", DEFAULTS.pad_steering) * 0.01, 0.5, 1.5)
	look_gain = clampf(prefs.get("pad_look", DEFAULTS.pad_look) * 0.01, 0.25, 2.5)
	left_deadzone = clampf(prefs.get("pad_left_deadzone", DEFAULTS.pad_left_deadzone) * 0.01, 0.0, 0.4)
	right_deadzone = clampf(prefs.get("pad_right_deadzone", DEFAULTS.pad_right_deadzone) * 0.01, 0.0, 0.4)
	assist = prefs.get("pad_assist", DEFAULTS.pad_assist)
	vibration = clampf(prefs.get("pad_vibration", DEFAULTS.pad_vibration) * 0.01, 0.0, 1.0)
	for action in LEFT_ACTIONS:
		InputMap.action_set_deadzone(action, left_deadzone)
	if vibration == 0.0:
		stop_vibration()


func _on_input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		if event.device == device:
			return
		var threshold := 0.2
		if event.axis <= JOY_AXIS_LEFT_Y:
			threshold = left_deadzone
		elif event.axis <= JOY_AXIS_RIGHT_Y:
			threshold = right_deadzone
		elif event.axis == JOY_AXIS_TRIGGER_RIGHT:
			threshold = InputMap.action_get_deadzone(&"move_forward")
		if absf(event.axis_value) > maxf(threshold, 0.06):
			_select(event.device)
	elif event is InputEventJoypadButton and event.pressed:
		_select(event.device)
	elif device >= 0:
		if event is InputEventMouseMotion and event.relative.length_squared() >= 1.0:
			_select(-1)
		elif (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed():
			_select(-1)


func _select(id: int) -> void:
	if device == id:
		return
	stop_vibration()
	device = id
	_update_button_family()
	get_tree().call_group(&"input_prompts", &"update_input_prompts")


func _update_button_family() -> void:
	# The controller tab and bindings remain visible when navigating with a mouse.
	var id := device
	var connected := Input.get_connected_joypads()
	if id < 0 and not connected.is_empty():
		id = connected[0]
	var label := Input.get_joy_name(id).to_lower() if id >= 0 else ""
	sony = "playstation" in label or "dualshock" in label or "dualsense" in label or "ps4" in label or "ps5" in label


func _connection_changed(id: int, connected: bool) -> void:
	if not connected and device == id:
		_select(-1)
	elif device < 0:
		_update_button_family()
		get_tree().call_group(&"input_prompts", &"update_input_prompts")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		stop_vibration()


static func curve_steer(value: float) -> float:
	# Keep full lock and the digital endpoints at every sensitivity.
	var amount := absf(value)
	return value * lerpf(0.55 * steer_gain, 1.0, amount)


static func look() -> Vector2:
	var stick := Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down", right_deadzone)
	return stick * lerpf(0.32, 1.0, stick.length_squared()) * look_gain


static func stop_vibration() -> void:
	if device >= 0 and _next_pulse_ms > 0:
		Input.stop_joy_vibration(device)
	_next_pulse_ms = 0
	_pulse_strength = 0.0


static func pulse(light: float, heavy: float, duration: float) -> void:
	if device < 0 or vibration <= 0.0:
		return
	var now := Time.get_ticks_msec()
	var power := maxf(light, heavy)
	# Chain explosions share one short pulse. A stronger hit can interrupt it.
	if now < _next_pulse_ms and power <= _pulse_strength:
		return
	_next_pulse_ms = now + roundi(duration * 1000.0)
	_pulse_strength = power
	Input.start_joy_vibration(device, light * vibration, heavy * vibration, duration)


static func button_name(index: int) -> String:
	if index >= 0 and index < XBOX.size():
		return SONY[index] if sony else XBOX[index]
	if index >= JOY_BUTTON_DPAD_UP and index <= JOY_BUTTON_DPAD_RIGHT:
		return "D-pad " + ["up", "down", "left", "right"][index - JOY_BUTTON_DPAD_UP]
	return "Button %d" % index


static func binding_name(event: InputEvent) -> String:
	if event is InputEventJoypadButton:
		return button_name(event.button_index)
	if event is InputEventJoypadMotion:
		match event.axis:
			JOY_AXIS_TRIGGER_LEFT: return "L2" if sony else "LT"
			JOY_AXIS_TRIGGER_RIGHT: return "R2" if sony else "RT"
			JOY_AXIS_LEFT_X: return "LS left" if event.axis_value < 0 else "LS right"
			JOY_AXIS_LEFT_Y: return "LS up" if event.axis_value < 0 else "LS down"
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		return "Right-click"
	return event.as_text().replace(" - Physical", "").replace(" (Physical)", "").get_slice(" (", 0)


static func prompt(action: StringName, for_controller := device >= 0) -> String:
	var axis: InputEventJoypadMotion
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadMotion:
			axis = event
		elif (event is InputEventJoypadButton) == for_controller:
			return binding_name(event)
	if for_controller and axis:
		return binding_name(axis)
	return String(action).capitalize()
