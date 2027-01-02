extends Node

## The stereo loops are mastered at their daytime levels relative to the glider.
const WIND := preload("res://assets/audio/mars/wind.wav")
const SAND := preload("res://assets/audio/mars/sand.wav")
const BUS := &"Ambience"
const MENU_OPEN_DB := 12.0
const MENU_UNDER_MUSIC_DB := 5.0

@export var menu_mode := false

var _board: GliderPlayer
var _clock: DayNightCycle
var _terrain: TerrainManager
var _field: WindField
var _streaks: WindStreaks
var _wind: AudioStreamPlayer
var _sand: AudioStreamPlayer
var _panner: AudioEffectPanner
var _elapsed := 0.0


func _ready() -> void:
	# Start at the same points as the audition. Keep both loops running through fades.
	_wind = _loop("Wind", WIND, 2.25)
	_sand = _loop("Sand", SAND, 3.0)
	if menu_mode:
		set_process(false)
	else:
		bind_world()


func bind_world() -> void:
	menu_mode = false
	_board = $"../PlayerRig/Glider"
	_clock = $"../DayNightCycle"
	_terrain = $"../TerrainManager"
	_field = get_node_or_null("../WindField") as WindField
	_streaks = get_node_or_null("../WindStreaks") as WindStreaks
	var bus := AudioServer.get_bus_index(BUS)
	if bus >= 0 and AudioServer.get_bus_effect_count(bus) > 0:
		_panner = AudioServer.get_bus_effect(bus, 0) as AudioEffectPanner
	set_process(true)


func mix_under_theme(theme_gain: float) -> void:
	if not menu_mode:
		return
	var level := lerpf(MENU_OPEN_DB, MENU_UNDER_MUSIC_DB, theme_gain)
	_wind.volume_db = level
	_sand.volume_db = level


func _loop(label: String, clip: AudioStreamWAV, offset: float) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.name = label
	voice.stream = clip
	voice.bus = BUS
	# The menu is audible immediately, even while the 3D background is loading.
	voice.volume_db = MENU_OPEN_DB if menu_mode else -80.0
	add_child(voice)
	voice.play(offset)
	return voice


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < 0.05:
		return
	var weight := 1.0 - exp(-_elapsed * 8.0)
	_elapsed = 0.0
	if not is_instance_valid(_board) or not is_instance_valid(_clock) or not is_instance_valid(_terrain):
		_wind.stop()
		_sand.stop()
		set_process(false)
		return

	# Match WindStreaks. The standalone biome courses have no wind field.
	var point := _board.global_position
	var strength := 1.0
	var pan := 0.0
	if is_instance_valid(_field):
		var flow := _field.get_wind_at(point)
		strength = smoothstep(0.0, 8.0, flow.length())
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			pan = -0.1 * flow.normalized().dot(camera.global_basis.x)
	if _panner != null:
		_panner.pan = lerpf(_panner.pan, pan, weight)

	var air := strength * lerpf(1.0, 0.65, _clock.get_night_blend())
	var lift := smoothstep(GliderPhysics.GLIDE_ENTER_HEIGHT, GliderPhysics.JUMP_MAX_CLEARANCE,
		_board.get_smoothed_clearance())
	var surface := 1.0
	if _terrain.has_method("region_at"):
		surface -= _terrain.call("region_at", point)
	if is_instance_valid(_streaks) and (not _streaks.is_visible_in_tree() or _streaks.sand_opacity <= 0.0):
		surface = 0.0

	_wind.volume_linear = lerpf(_wind.volume_linear, air * (1.0 - 0.25 * lift), weight)
	_sand.volume_linear = lerpf(_sand.volume_linear, air * surface * (1.0 - 0.98 * lift), weight)


func _exit_tree() -> void:
	if _panner != null:
		_panner.pan = 0.0
