extends Node

## Stereo player sounds stay at the same level across chase-camera distances.
const LOOPS := {
	&"Hover": preload("res://assets/audio/hoverboard/loops/hover.wav"),
	&"Turbine": preload("res://assets/audio/hoverboard/loops/turbine.wav"),
	&"Wind": preload("res://assets/audio/hoverboard/loops/wind.wav"),
	&"Sand": preload("res://assets/audio/hoverboard/loops/sand_skim.wav"),
	&"Boost": preload("res://assets/audio/hoverboard/loops/boost.wav"),
	&"Brake": preload("res://assets/audio/hoverboard/loops/brake.wav"),
	&"MastSteer": preload("res://assets/audio/hoverboard/loops/mast_steer.wav"),
	&"SolarTension": preload("res://assets/audio/hoverboard/loops/solar_tension.wav"),
}
# These layers only need a mixer voice while their movement is audible.
const MOTION_LOOPS := {
	&"Thruster": preload("res://assets/audio/hoverboard/loops/thruster.wav"),
	&"EngineLoad": preload("res://assets/audio/hoverboard/loops/engine_load.wav"),
	&"Carve": preload("res://assets/audio/hoverboard/loops/carve.wav"),
	&"Glide": preload("res://assets/audio/hoverboard/loops/glide.wav"),
	&"Scrape": preload("res://assets/audio/hoverboard/loops/ground_scrape.wav"),
}
const BOOST_ON := preload("res://assets/audio/hoverboard/one_shots/boost_engage.wav")
const BOOST_OFF := preload("res://assets/audio/hoverboard/one_shots/boost_release.wav")
const POWER_LOSS := preload("res://assets/audio/hoverboard/one_shots/power_loss.wav")
const SHUTDOWN := preload("res://assets/audio/hoverboard/one_shots/shutdown.wav")
const RESTART := preload("res://assets/audio/hoverboard/one_shots/restart.wav")
const LIGHT_ON := preload("res://assets/audio/hoverboard/one_shots/light_on.wav")
const LIGHT_OFF := preload("res://assets/audio/hoverboard/one_shots/light_off.wav")
# At the standard boost drain, the warning has 0.9 s to play before cutoff.
const LOW_CHARGE := 0.18
const WARNING_REARM := 0.26
const SOFT_LANDINGS := [
	preload("res://assets/audio/hoverboard/one_shots/land_soft_3.wav"),
	preload("res://assets/audio/hoverboard/one_shots/land_soft_1.wav"),
	preload("res://assets/audio/hoverboard/one_shots/land_soft_4.wav"),
	preload("res://assets/audio/hoverboard/one_shots/land_soft_2.wav"),
]
const HEAVY_LANDINGS := [
	preload("res://assets/audio/hoverboard/one_shots/land_heavy_3.wav"),
	preload("res://assets/audio/hoverboard/one_shots/land_heavy_1.wav"),
	preload("res://assets/audio/hoverboard/one_shots/land_heavy_4.wav"),
	preload("res://assets/audio/hoverboard/one_shots/land_heavy_2.wav"),
]

@export_range(-24.0, 6.0, 0.5, "suffix:dB") var turbine_trim_db := 0.0

@onready var _glider := get_parent() as GliderPlayer
@onready var _body := $"../Visual/GliderSkin/GliderAnimController" as GliderAnimController
@onready var _sail := $"../Visual/GliderSkin/SailAnimController" as SailAnimController
@onready var _lights := $"../Visual/GliderSkin/Model/GliderRoot/GliderBoard/Glider_Headlights" as GliderHeadlights
@onready var _jump := _voice("Jump", preload("res://assets/audio/hoverboard/one_shots/jump.wav"))
# A single seek keeps the telescoping motors and solar film together on reversals.
@onready var _deploy := _voice("Deploy", preload("res://assets/audio/hoverboard/one_shots/sail_deploy_mix.tres"))
@onready var _retract := _voice("Retract", preload("res://assets/audio/hoverboard/one_shots/sail_retract_mix.tres"))
@onready var _boost_cue := _voice("BoostCue")
@onready var _landing := _voice("Landing")
@onready var _recovery := _voice("HoverRecovery", preload("res://assets/audio/hoverboard/one_shots/hover_recovery.wav"))
@onready var _brake_bite := _voice("BrakeBite", preload("res://assets/audio/hoverboard/one_shots/brake_bite.wav"))
@onready var _power := _voice("Power")
@onready var _relay := _voice("Headlights")
@onready var _destruction := _voice("Destruction", preload("res://assets/audio/hoverboard/one_shots/destruction.wav"))

var _loops: Dictionary[StringName, AudioStreamPlayer] = {}
var _running := false
var _boosting := false
var _boost_seconds := 0.0
var _powered := true
var _warned := false
var _lights_on := false
var _light_change_sec := 0.0
var _braking := false
var _last_speed := 0.0
var _scrape := 0.0
var _wall_scrape := 0.0
var _impact := 0.0
var _contact_cooldown := 0.0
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
	for key in MOTION_LOOPS:
		_loops[key] = _voice(key, MOTION_LOOPS[key])
	var steering_bus := AudioServer.get_bus_index(&"Steering")
	if steering_bus >= 0:
		_loops[&"MastSteer"].bus = &"Steering"
		_loops[&"SolarTension"].bus = &"Steering"
		_loops[&"Carve"].bus = &"Steering"
		if AudioServer.get_bus_effect_count(steering_bus) > 0:
			_steering_pan = AudioServer.get_bus_effect(steering_bus, 0) as AudioEffectPanner
	_glider.jumped.connect(_on_jump)
	_glider.landed.connect(_on_landing)
	_glider.ground_contact.connect(_on_ground_contact)
	_glider.wall_contact.connect(_on_wall_contact)
	_glider.run_ended.connect(_on_run_ended)


func _voice(label: String, stream: AudioStream = null) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = label
	player.bus = &"Hoverboard"
	player.stream = stream
	add_child(player)
	return player


func _process(delta: float) -> void:
	if not _glider.is_piloted():
		if _running or _destruction.playing:
			_stop_all()
		return
	if _glider.is_run_ended():
		return
	if not _running:
		_destruction.stop()
		_powered = _glider.has_propulsion()
		_warned = _glider.get_charge_ratio() <= LOW_CHARGE
		_lights_on = _lights.get_emission_energy() > 0.0
		_last_speed = _glider.get_horizontal_speed()
		for key in LOOPS:
			var player := _loops[key]
			player.volume_db = -80.0
			player.play()
		_running = true
	_update_systems(delta)
	_update_boost(delta)
	_mix_movement(delta)
	_sync_sail()


func _on_run_ended() -> void:
	var destroyed := _running and _glider.is_piloted() and _glider.get_end_reason() == "death"
	_stop_all()
	if destroyed:
		_destruction.volume_db = -3.0
		_destruction.play()


func _stop_all() -> void:
	if _sail_fade != null:
		_sail_fade.kill()
	for player: AudioStreamPlayer in get_children():
		player.stop()
	_running = false
	_boosting = false
	_boost_seconds = 0.0
	_braking = false
	_scrape = 0.0
	_wall_scrape = 0.0
	_impact = 0.0
	_contact_cooldown = 0.0
	_light_change_sec = 0.0
	_sail_state = &"sail_down"
	_previous_pose = &""
	if _steering_pan != null:
		_steering_pan.pan = 0.0


func _update_systems(delta: float) -> void:
	var powered := _glider.has_propulsion()
	var charge := _glider.get_charge_ratio()
	if powered != _powered:
		_powered = powered
		_power.stream = RESTART if powered else SHUTDOWN
		_power.volume_db = -5.0
		_power.play()
		_warned = true
	elif charge > WARNING_REARM:
		_warned = false
	elif powered and not _warned and charge <= LOW_CHARGE and _glider.is_boost_active():
		_warned = true
		_power.stream = POWER_LOSS
		_power.volume_db = -3.0
		_power.play()

	# Follow the actual lamps, including local darkness. Ignore brief boundary flicker.
	var lights_on := _lights.get_emission_energy() > 0.0
	_light_change_sec = _light_change_sec + delta if lights_on != _lights_on else 0.0
	if _light_change_sec >= 0.08:
		_lights_on = lights_on
		_light_change_sec = 0.0
		_relay.stream = LIGHT_ON if lights_on else LIGHT_OFF
		_relay.volume_db = -8.5
		_relay.play()


func _update_boost(delta: float) -> void:
	if not _powered:
		if _boosting:
			_boost_cue.stop()
		_boosting = false
		_boost_seconds = 0.0
		return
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
	var horizontal := _glider.get_horizontal_speed()
	var top := GliderPhysics.hard_speed_cap(_glider.get_speed_bonus())
	var speed := clampf(horizontal / top, 0.0, 1.0)
	var airspeed := clampf(_glider.velocity.length() / top, 0.0, 1.0)
	var moving := smoothstep(0.35, 7.0, horizontal)
	var turn := clampf(absf(_glider.get_yaw_velocity()) / GliderPlayer.SAIL_TURN_RATE, 0.0, 1.0)
	var carve := turn * moving
	var brake := moving if _glider.is_braking() and _powered and not _boosting else 0.0
	var boost := 1.0 if _boosting else 0.0
	var glide := _glider.is_gliding()
	var lift := 0.76 if glide else 1.0
	var near_sand := 1.0 - smoothstep(
		GliderPhysics.GLIDE_ENTER_HEIGHT, GliderPhysics.HOVER_ZONE, _glider.get_smoothed_clearance()
	)
	var sand := (0.105 * speed + 0.04 * carve + 0.08 * brake) * near_sand
	var wind := 0.105 * pow(airspeed, 1.58) + (0.048 * moving if glide else 0.0)
	# The coil remains audible under the jet, even at full boost.
	var motor := (0.35 + 0.13 * speed + 0.04 * carve) * lift + 0.13 * boost
	var turbine := (0.05 + 0.12 * speed + 0.028 * carve + 0.05 * brake) * lift + 0.105 * boost
	var pitch := 0.69 + 0.42 * speed + 0.045 * carve + 0.51 * boost
	if glide and not _boosting:
		pitch -= 0.15

	# Measure load against a short speed average so render frames between physics
	# ticks don't repeatedly cut the motor in and out.
	var load_delta := horizontal - _last_speed
	_last_speed = lerpf(_last_speed, horizontal, 1.0 - exp(-7.0 * delta))
	var drive := smoothstep(0.1, 1.5, load_delta) * moving * lift
	var power := 0.0
	if _powered:
		power = lerpf(0.56, 1.0, smoothstep(0.0, LOW_CHARGE, _glider.get_charge_ratio()))
		# Let the sputter cut through even when the player holds full boost.
		if _power.playing and _power.stream == POWER_LOSS:
			power *= 0.66
	if brake > 0.1 and not _braking and not _brake_bite.playing:
		_brake_bite.volume_db = lerpf(-14.0, -8.0, speed)
		_brake_bite.play()
	_braking = brake > 0.1

	# Exhaust follows nozzle firing even at a steady speed or while climbing.
	var thrust := 0.0
	if _boosting:
		thrust = 0.46
	elif _glider.is_forward_held() and not _glider.is_braking():
		thrust = 0.31 + 0.07 * speed + 0.06 * drive
	# Shift the fundamental and the upper harmonics together as power changes.
	var coil_pitch := 0.91 + 0.19 * speed + 0.02 * carve + 0.11 * thrust + 0.12 * boost
	if _recovery.playing:
		if glide or not _powered:
			_recovery.stop()
		else:
			# Follow the recorded suspension stroke. The coil dips under load,
			# then briefly overshoots as the pressure valve closes at 0.6 s.
			var t := _recovery.get_playback_position()
			var compression := smoothstep(0.0, 0.20, t) * (1.0 - smoothstep(0.28, 0.49, t))
			var rebound := smoothstep(0.33, 0.52, t) * (1.0 - smoothstep(0.54, 0.77, t))
			coil_pitch *= 1.0 + _recovery.volume_linear * (0.12 * rebound - 0.27 * compression)
			motor += 0.15 * compression * _recovery.volume_linear
	_mix_loop(&"Hover", motor * power, coil_pitch, delta)
	_mix_loop(&"Turbine", turbine * power * db_to_linear(turbine_trim_db), pitch, delta, 3.5)
	_mix_loop(&"Thruster", thrust * power, coil_pitch, delta, 18.0)
	_mix_loop(&"EngineLoad", 0.19 * drive * power * (1.0 - boost), 0.80 + speed * 0.47, delta, 8.0)
	_mix_loop(&"Wind", wind, 0.84 + 0.23 * airspeed, delta)
	_mix_loop(&"Glide", 0.16 * airspeed if glide else 0.0, 0.78 + 0.29 * airspeed, delta, 6.0)
	_mix_loop(&"Sand", 0.0 if glide else sand, 0.81 + 0.33 * speed, delta)
	_mix_loop(&"Carve", 0.0 if glide else 0.14 * carve * near_sand, 0.76 + 0.38 * speed, delta)
	_mix_loop(&"Boost", 0.52 * boost * power, coil_pitch, delta)
	_mix_loop(&"Brake", 0.43 * brake, 0.69 + 0.51 * speed, delta)
	_mix_contact(delta, speed)
	_mix_steering(delta, airspeed)


func _on_ground_contact(inward: float, sliding: float) -> void:
	# Multiple physics steps can happen between two audio updates.
	if _running:
		_impact = maxf(_impact, inward)
		_scrape = maxf(_scrape, smoothstep(1.5, 18.0, sliding))


func _on_wall_contact(_point: Vector3, _normal: Vector3, _impact_speed: float, slide: Vector3, _steel: bool) -> void:
	if _running:
		_wall_scrape = maxf(_wall_scrape, smoothstep(2.0, 21.0, slide.length()))


func _mix_contact(delta: float, speed: float) -> void:
	_contact_cooldown = maxf(0.0, _contact_cooldown - delta)
	if not _glider.is_grounded():
		_scrape = 0.0
	elif _impact >= 3.0 and _contact_cooldown <= 0.0:
		# Subsequent hull knocks must not restart the hover recovery.
		_play_impact(_impact)
	_impact = 0.0
	# A missed jump can scrape a wall in mid-air. Share the voice without
	# triggering the touchdown cue or silencing the scrape until landing.
	var gain := maxf(0.41 * _scrape, 0.64 * _wall_scrape)
	_mix_loop(&"Scrape", gain, 0.73 + 0.42 * speed, delta, 28.0)
	_scrape = move_toward(_scrape, 0.0, delta * 5.0)
	_wall_scrape = move_toward(_wall_scrape, 0.0, delta * 7.0)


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
	if MOTION_LOOPS.has(key):
		if not player.playing:
			if gain < 0.001:
				return
			player.volume_db = -80.0
			player.pitch_scale = pitch
			player.play()
		elif gain < 0.001 and player.volume_linear < 0.001:
			player.stop()
			return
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
	incoming.volume_db = -10.0 if forward else -9.0
	incoming.play(_sail.get_motion_elapsed() if reversed else 0.0)


func _on_jump() -> void:
	if not _running:
		return
	_recovery.stop()
	_jump.volume_db = -5.0
	_jump.play()


func _on_landing(approach: float) -> void:
	if not _running:
		return
	_recovery.stop()
	if approach < 0.7:
		return
	_play_impact(approach)
	if approach >= GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT and _glider.has_propulsion():
		var weight := smoothstep(GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT, 14.0, approach)
		_recovery.volume_db = lerpf(-8.0, -1.5, weight)
		_recovery.play()


func _play_impact(approach: float) -> void:
	_contact_cooldown = 0.28
	if approach >= GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT:
		_landing.stream = HEAVY_LANDINGS[_heavy_take]
		_heavy_take = (_heavy_take + 1) % HEAVY_LANDINGS.size()
		_landing.volume_db = lerpf(-6.0, -2.0, smoothstep(GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT, 12.0, approach))
	else:
		_landing.stream = SOFT_LANDINGS[_soft_take]
		_soft_take = (_soft_take + 1) % SOFT_LANDINGS.size()
		_landing.volume_db = lerpf(-18.0, -7.0, smoothstep(0.7, 4.0, approach))
	_landing.play()
