extends Node

## Stereo player sounds stay at the same level across chase-camera distances.
const LOOPS := {
	&"Hover": preload("res://assets/audio/hoverboard/loops/hover.wav"),
	&"Turbine": preload("res://assets/audio/hoverboard/loops/turbine.wav"),
	&"Wind": preload("res://assets/audio/hoverboard/loops/wind.wav"),
	&"TunnelRush": preload("res://assets/audio/hoverboard/loops/wind.wav"),
	&"Sand": preload("res://assets/audio/hoverboard/loops/sand_skim.wav"),
	&"Boost": preload("res://assets/audio/hoverboard/loops/boost.wav"),
	&"Brake": preload("res://assets/audio/hoverboard/loops/brake.wav"),
	&"MastSteer": preload("res://assets/audio/hoverboard/loops/mast_steer.wav"),
	&"SolarTension": preload("res://assets/audio/hoverboard/loops/solar_tension.wav"),
}
const BOOST_ON := preload("res://assets/audio/hoverboard/one_shots/boost_engage.wav")
const BOOST_OFF := preload("res://assets/audio/hoverboard/one_shots/boost_release.wav")
const SOFT_LANDINGS := [
	preload("res://assets/audio/hoverboard/one_shots/land_soft_1.wav"),
	preload("res://assets/audio/hoverboard/one_shots/land_soft_2.wav"),
]
const HEAVY_LANDINGS := [
	preload("res://assets/audio/hoverboard/one_shots/land_heavy_1.wav"),
	preload("res://assets/audio/hoverboard/one_shots/land_heavy_2.wav"),
]

@export_range(-24.0, 6.0, 0.5, "suffix:dB") var turbine_trim_db := 0.0

@onready var _glider := get_parent() as GliderPlayer
@onready var _body := $"../Visual/GliderSkin/GliderAnimController" as GliderAnimController
@onready var _sail := $"../Visual/GliderSkin/SailAnimController" as SailAnimController
@onready var _jump := _voice("Jump", preload("res://assets/audio/hoverboard/one_shots/jump.wav"))
# A single seek keeps the telescoping motors and solar film together on reversals.
@onready var _deploy := _voice("Deploy", preload("res://assets/audio/hoverboard/one_shots/sail_deploy_mix.tres"))
@onready var _retract := _voice("Retract", preload("res://assets/audio/hoverboard/one_shots/sail_retract_mix.tres"))
@onready var _boost_cue := _voice("BoostCue")
@onready var _landing := _voice("Landing")

var _loops: Dictionary[StringName, AudioStreamPlayer] = {}
var _running := false
var _boosting := false
var _boost_seconds := 0.0
var _sail_state := &"sail_down"
var _sail_fade: Tween
var _steering_pan: AudioEffectPanner
var _previous_pose := &""
var _previous_lean := 0.0
var _soft_take := 0
var _heavy_take := 0


func _ready() -> void:
	# GliderAnimController manually advances the shared body/sail tree at 100.
	process_priority = 101
	for key in LOOPS:
		_loops[key] = _voice(key, LOOPS[key])
	var steering_bus := AudioServer.get_bus_index(&"Steering")
	if steering_bus >= 0:
		_loops[&"MastSteer"].bus = &"Steering"
		_loops[&"SolarTension"].bus = &"Steering"
		if AudioServer.get_bus_effect_count(steering_bus) > 0:
			_steering_pan = AudioServer.get_bus_effect(steering_bus, 0) as AudioEffectPanner
	_glider.jumped.connect(_on_jump)
	_glider.landed.connect(_on_landing)
	_glider.run_ended.connect(_stop_all)


func _voice(label: String, stream: AudioStream = null) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = label
	player.bus = &"Hoverboard"
	player.stream = stream
	add_child(player)
	return player


func _process(delta: float) -> void:
	if not _glider.is_piloted() or _glider.is_run_ended():
		if _running:
			_stop_all()
		return
	if not _running:
		for player in _loops.values():
			player.volume_db = -80.0
			player.play()
		_running = true
	_update_boost(delta)
	_mix_movement(delta)
	_sync_sail()


func _stop_all() -> void:
	if _sail_fade != null:
		_sail_fade.kill()
	for player: AudioStreamPlayer in get_children():
		player.stop()
	_running = false
	_boosting = false
	_boost_seconds = 0.0
	_sail_state = &"sail_down"
	_previous_pose = &""
	if _steering_pan != null:
		_steering_pan.pan = 0.0


func _update_boost(delta: float) -> void:
	var active := _glider.is_boost_active()
	if active != _boosting:
		_boosting = active
		_boost_cue.stream = BOOST_ON if active else BOOST_OFF
		# A tap vents less pressure than a sustained burn.
		_boost_cue.volume_db = -2.0 if active else lerpf(-20.0, -8.0, smoothstep(0.0, 0.4, _boost_seconds))
		_boost_cue.play()
		_boost_seconds = 0.0
	if active:
		_boost_seconds += delta


func _mix_movement(delta: float) -> void:
	if _glider.is_underground():
		for key in _loops:
			_mix_loop(key, 0.0, _loops[key].pitch_scale, delta)
		return
	var horizontal := _glider.get_horizontal_speed()
	var top := GliderPhysics.hard_speed_cap(_glider.get_speed_bonus())
	var speed := clampf(horizontal / top, 0.0, 1.0)
	var airspeed := clampf(_glider.velocity.length() / top, 0.0, 1.0)
	var moving := smoothstep(0.35, 7.0, horizontal)
	var turn := clampf(absf(_glider.get_yaw_velocity()) / GliderPlayer.SAIL_TURN_RATE, 0.0, 1.0)
	var carve := maxf(turn, absf(_glider.get_strafe_axis())) * moving
	var brake := moving if _glider.is_braking() and not _boosting else 0.0
	var boost := 1.0 if _boosting else 0.0
	var glide := _glider.is_gliding()
	var lift := 0.43 if glide else 1.0
	var near_sand := 1.0 - smoothstep(
		GliderPhysics.GLIDE_ENTER_HEIGHT, GliderPhysics.HOVER_ZONE, _glider.get_smoothed_clearance()
	)
	var sand := (0.235 * speed + 0.11 * carve + 0.135 * brake) * near_sand
	var wind := 0.236 * pow(airspeed, 1.58) + (0.11 * moving if glide else 0.0)
	var motor := (0.33 + 0.115 * speed + 0.075 * carve) * lift * (1.0 - 0.35 * boost)
	var turbine := (0.057 + 0.176 * speed + 0.039 * carve + 0.073 * brake) * lift + 0.169 * boost
	var pitch := 0.69 + 0.42 * speed + 0.045 * carve + 0.51 * boost
	if glide and not _boosting:
		pitch -= 0.15

	_mix_loop(&"Hover", motor, 0.91 + 0.29 * speed + 0.035 * carve, delta)
	_mix_loop(&"Turbine", turbine * db_to_linear(turbine_trim_db), pitch, delta, 3.5)
	var rush := _glider.get_wind_rush()
	_mix_loop(&"Wind", wind + 0.12 * rush, 0.84 + 0.23 * airspeed + 0.15 * rush, delta)
	_mix_loop(&"TunnelRush", rush * (0.34 + 0.12 * airspeed), 0.65 + 0.13 * airspeed, delta)
	_mix_loop(&"Sand", 0.0 if glide else sand, 0.81 + 0.33 * speed, delta)
	_mix_loop(&"Boost", 0.52 * boost, 0.88 + 0.19 * speed, delta)
	_mix_loop(&"Brake", 0.48 * brake, 0.69 + 0.51 * speed, delta)
	_mix_steering(delta, airspeed)


func _mix_steering(delta: float, airspeed: float) -> void:
	# Read the same smoothed lean as the rider. Raw input misses the return
	# to centre, and sampling the model's rotation would pick up idle sway.
	var pose := _body.get_body_root_state()
	var lean := 0.0
	if pose == &"locomotion":
		lean = _body.get_blendspace_position().x
	elif pose == &"glide":
		lean = _body.get_glide_blend_position()
	var rate := 0.0
	if pose == _previous_pose and delta > 0.0:
		rate = absf(lean - _previous_lean) / delta
	_previous_pose = pose
	_previous_lean = lean

	# A normal turn peaks around 2 units/s. Let quick reversals push harder.
	var motion := clampf((rate - 0.06) / 2.0, 0.0, 1.25)
	var extension := smoothstep(0.1, 0.9, _sail.get_extension())
	var motor := 0.29 * pow(motion, 0.7) * lerpf(0.48, 1.0, extension)
	var tension := (0.075 + 0.145 * airspeed) * absf(lean) * extension
	_mix_loop(&"MastSteer", motor, 0.71 + 0.51 * motion + 0.11 * absf(lean), delta, 19.0)
	_mix_loop(&"SolarTension", tension, 0.78 + 0.22 * airspeed + 0.16 * absf(lean), delta)
	if _steering_pan != null:
		_steering_pan.pan = 0.32 * lean


func _mix_loop(key: StringName, gain: float, pitch: float, delta: float, rate := 14.0) -> void:
	var player := _loops[key]
	var weight := 1.0 - exp(-rate * delta)
	player.volume_linear = lerpf(player.volume_linear, gain, weight)
	player.pitch_scale = lerpf(player.pitch_scale, pitch, weight)


func _sync_sail() -> void:
	var state := _sail.get_sail_state()
	if state == _sail_state:
		return
	var previous := _sail_state
	_sail_state = state
	if state != &"deploy_forward" and state != &"deploy_reverse":
		return # Let both layers decay naturally at the end of a full stroke.

	var forward := state == &"deploy_forward"
	var incoming := _deploy if forward else _retract
	var outgoing := _retract if forward else _deploy
	if _sail_fade != null:
		_sail_fade.kill()
	if outgoing.playing:
		_sail_fade = create_tween()
		_sail_fade.tween_property(outgoing, "volume_linear", 0.0, 0.02)
		_sail_fade.tween_callback(outgoing.stop)

	# On reversal, join the opposite recording at the current mast position.
	var reversed := previous in [&"deploy_forward", &"deploy_reverse"]
	incoming.volume_db = -7.0 if forward else -6.0
	incoming.play(_sail.get_motion_elapsed() if reversed else 0.0)


func _on_jump() -> void:
	_jump.volume_db = -5.0
	_jump.play()


func _on_landing(approach: float) -> void:
	if _glider.get_landing_feedback().label == "PERFECT":
		_landing.stream = SOFT_LANDINGS[0]
		_landing.pitch_scale = 1.28
		_landing.volume_db = -5.0
		_landing.play()
		return
	_landing.pitch_scale = 1.0
	if approach < 0.7:
		return
	if approach >= GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT:
		_landing.stream = HEAVY_LANDINGS[_heavy_take]
		_heavy_take = 1 - _heavy_take
		_landing.volume_db = lerpf(-6.0, -2.0, smoothstep(6.0, 12.0, approach))
	else:
		_landing.stream = SOFT_LANDINGS[_soft_take]
		_soft_take = 1 - _soft_take
		_landing.volume_db = lerpf(-18.0, -7.0, smoothstep(0.7, 4.0, approach))
	_landing.play()
