class_name GameSettings
extends RefCounted

## Player options kept after the game closes.
## Pause and music fades change a bus for a moment and must not write this file.

const SAVE_PATH := "user://settings.cfg"
const DEFAULT_VOLUME := 1.0
const SILENT_DB := -80.0
const NATIVE_UNFILTERED := 3
const NATIVE_TAA := 4
# Append only. IDs are stored in player settings independently of the picker order.
enum SkyStyle { MARS, CLASSIC, MARS_V2, FAILED_TERRAFORMING }
enum LensEffects { OFF, SUBTLE, CINEMATIC }

static var save_path := SAVE_PATH


static func apply() -> void:
	var cfg := _load()
	for bus_name in ["Master", "Music", "SFX", "UI"]:
		_apply_volume(bus_name, volume_from(cfg, bus_name))
	_apply_mute(bool(cfg.get_value("audio", "mute_all", false)))


static func volume(bus_name: String) -> float:
	return volume_from(_load(), bus_name)


static func set_volume(bus_name: String, value: float) -> void:
	var linear := clampf(value, 0.0, 1.0)
	var cfg := _load()
	cfg.set_value("audio", bus_name, linear)
	cfg.save(save_path)
	_apply_volume(bus_name, linear)


static func is_muted() -> bool:
	return bool(_load().get_value("audio", "mute_all", false))


static func set_muted(muted: bool) -> void:
	var cfg := _load()
	cfg.set_value("audio", "mute_all", muted)
	cfg.save(save_path)
	_apply_mute(muted)


static func restore_audio_defaults() -> void:
	var cfg := _load()
	for bus_name in ["Master", "Music", "SFX", "UI"]:
		cfg.set_value("audio", bus_name, DEFAULT_VOLUME)
		_apply_volume(bus_name, DEFAULT_VOLUME)
	cfg.set_value("audio", "mute_all", false)
	cfg.save(save_path)
	_apply_mute(false)


static func volume_from(cfg: ConfigFile, bus_name: String) -> float:
	return clampf(float(cfg.get_value("audio", bus_name, DEFAULT_VOLUME)), 0.0, 1.0)


static func _apply_volume(bus_name: String, linear: float) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	if bus < 0:
		return
	if linear <= 0.0:
		AudioServer.set_bus_volume_db(bus, SILENT_DB)
	else:
		AudioServer.set_bus_volume_db(bus, linear_to_db(linear))


static func _apply_mute(muted: bool) -> void:
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		AudioServer.set_bus_mute(bus, muted)


static func _load() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(save_path)
	return cfg

# Runtime preferences are cached so input and camera updates never read disk.
static var preferences := {}
static var defaults := {}
const ACTIONS := ["move_forward", "steer_left", "steer_right",
		"boost", "jump", "brake", "cycle_camera", "aim", "pause_game", "show_controls"]


static func render_quality() -> int:
	return clampi(preferences.get("quality", NATIVE_TAA), 0, NATIVE_TAA)


static func lens_effects() -> LensEffects:
	match preferences.get("lens_effects"):
		LensEffects.OFF: return LensEffects.OFF
		LensEffects.CINEMATIC: return LensEffects.CINEMATIC
		_: return LensEffects.SUBTLE


static func sky_style() -> SkyStyle:
	match preferences.get("sky_style"):
		SkyStyle.MARS: return SkyStyle.MARS
		SkyStyle.CLASSIC: return SkyStyle.CLASSIC
		SkyStyle.MARS_V2: return SkyStyle.MARS_V2
		_: return SkyStyle.FAILED_TERRAFORMING


static func always_show_reticle() -> bool:
	# Existing camera-aim players previously saw the markers automatically.
	return preferences.get("always_show_reticle", preferences.get("camera_aim", false))


static func remember(key: String, value: Variant) -> void:
	preferences[key] = value
	var cfg := _load()
	cfg.set_value("preferences", key, value)
	cfg.save(save_path)


static func load_preferences() -> void:
	var cfg := _load()
	preferences.clear()
	if cfg.has_section("preferences"):
		for key in cfg.get_section_keys("preferences"):
			preferences[key] = cfg.get_value("preferences", key)
	for action in ACTIONS:
		if not defaults.has(action):
			defaults[action] = InputMap.action_get_events(action)
		var saved: Variant = preferences.get("bind_" + action)
		if saved is Array:
			bind(action, saved)
	if DisplayServer.get_name() != "headless":
		apply_video()


static func bind(action: String, binding: Array) -> void:
	InputMap.action_erase_events(action)
	# Older saves contain only keyboard/mouse overrides. Preserve the other
	# device's defaults when either input family is remapped independently.
	var has_pad := false
	var has_desktop := false
	for pair in binding:
		if pair[0] == "pad":
			has_pad = true
		else:
			has_desktop = true
	for original in defaults[action]:
		var replaced := has_pad if original is InputEventJoypadButton else has_desktop
		if original is InputEventJoypadMotion or not replaced:
			InputMap.action_add_event(action, original)
	for pair in binding:
		var event: InputEvent
		match pair[0]:
			"key":
				event = InputEventKey.new()
				event.physical_keycode = pair[1]
			"pad":
				event = InputEventJoypadButton.new()
				event.device = -1
				event.button_index = pair[1]
			"mouse":
				event = InputEventMouseButton.new()
				event.button_index = pair[1]
			_:
				continue
		InputMap.action_add_event(action, event)


static func apply_video() -> void:
	if preferences.has("fullscreen"):
		var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if preferences.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode:
			DisplayServer.window_set_mode(mode)
	if preferences.has("resolution") and not preferences.get("fullscreen", false):
		DisplayServer.window_set_size(preferences.resolution)
	if preferences.has("vsync"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if preferences.vsync else DisplayServer.VSYNC_DISABLED)
	if preferences.has("fps"):
		Engine.max_fps = preferences.fps
