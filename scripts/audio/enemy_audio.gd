class_name EnemyAudio
extends Node

signal cue_started(cue: StringName, at: Vector3)

const SwarmApproach := preload("res://scripts/audio/swarm_approach.gd")

## Positional audio for one player rig. One-shots outlive their emitters.
## Each cue has a close gain (dB), audible radius (m) and optional retrigger gap (s).
## INF marks a warning to the rider. Keep the direction but never fade it with range.
const CUES := {
	&"swarm_rush": [-6.0, SwarmApproach.RUSH_RANGE],
	&"swarm_detail": [-9.0, SwarmApproach.DETAIL_RANGE],
	&"crawler_call": [-11.0, 48.0, 0.85],
	&"crawler_spawn": [-12.0, 75.0, 0.18],
	&"crawler_scuttle": [-14.0, 34.0],
	&"crawler_bite": [-7.0, 42.0, 0.08],
	&"bug_hit": [-13.0, 60.0, 0.08],
	&"bug_death": [-9.0, 75.0, 0.083],
	&"charger_run": [-11.0, 53.0],
	&"charger_windup": [-5.5, 68.0, 0.24],
	&"charger_hurt": [-9.0, 75.0, 0.085],
	&"charger_death": [-7.5, 95.0, 0.11],
	&"charger_charge": [-5.0, 78.0, 0.18],
	&"charger_hit": [-4.0, 58.0, 0.12],
	&"leaper_spawn": [-8.0, 335.0, 0.42],
	&"leaper_run": [-13.0, 52.0],
	&"leaper_hurt": [-10.0, 90.0, 0.085],
	&"leaper_death": [-8.0, 110.0, 0.11],
	&"leaper_charge": [-5.0, 400.0, 0.2],
	&"leaper_jump": [-7.0, 385.0, 0.15],
	&"leaper_fly": [-6.0, 145.0],
	&"leaper_land": [-4.0, 107.0, 0.099],
	&"scarab_chatter": [-13.0, 47.0],
	&"drone_engine": [-13.0, 138.0],
	&"drone_pursuit": [-11.0, 192.0],
	&"drone_lock": [-8.5, 340.0, 0.28],
	&"drone_hit": [-10.0, 142.0, 0.088],
	&"drone_death": [-5.0, 225.0, 0.12],
	&"drone_fall": [-10.0, 90.0, 0.16],
	&"drone_debris_hit": [-12.0, 75.0, 0.11],
	&"laser_lock": [-4.5, INF, 0.4],
	&"laser_charge": [-11.0, 405.0],
	&"laser_warning": [-2.5, INF],
	&"laser_fire": [-4.5, 410.0, 0.055],
	&"laser_travel": [-4.0, 154.0],
	&"laser_impact": [-2.0, 150.0, 0.075],
	&"laser_cool": [-9.0, 220.0, 0.16],
	&"laser_abort": [-6.0, 265.0, 0.11],
	&"gun_spin": [-7.0, 245.0, 0.11],
	&"gun_burst": [-5.0, 224.0],
	&"gun_flyby": [-6.5, 8.0, 0.14],
	&"gun_sand": [-12.0, 45.0, 0.085],
	&"gun_pass": [-5.0, 116.0, 0.15],
	&"rocket_launch": [-10.0, 282.0, 0.15],
	&"rocket_incoming": [-8.0, 120.0],
	&"rocket_flyby": [-5.0, 46.0, 0.16],
	&"rocket_impact": [-6.0, 150.0, 0.14],
	&"boss_emerge": [-2.0, 850.0],
	&"boss_breath": [-9.0, 445.0],
	&"boss_night": [-5.0, 800.0],
	&"boss_sink": [-5.0, 740.0, 0.55],
	&"boss_death": [-1.0, 1150.0, 0.7],
	&"finger_slam": [-3.0, 310.0, 0.12],
	&"portal_open": [-5.0, 185.0, 0.23],
	&"portal_hum": [-11.0, 108.0],
	&"portal_warp": [-4.0, 225.0, 0.25],
	&"claw_warning": [-3.0, 245.0],
	&"claw_strike": [-3.0, 232.0, 0.12],
}

# Regular crawlers share cue names and limits with other insects, but have their own recordings.
const SWARM_DIR := "res://assets/audio/enemies/swarm/"
const SWARM_CLIPS := {
	&"crawler_spawn": [preload(SWARM_DIR + "spawn.wav")],
	&"crawler_scuttle": [preload(SWARM_DIR + "scuttle.wav")],
	&"crawler_bite": [preload(SWARM_DIR + "bite_1.wav"), preload(SWARM_DIR + "bite_2.wav")],
	&"bug_hit": [
		preload(SWARM_DIR + "hit_1.wav"), preload(SWARM_DIR + "hit_2.wav"), preload(SWARM_DIR + "hit_3.wav"),
	],
	&"bug_death": [
		preload(SWARM_DIR + "death_1.wav"), preload(SWARM_DIR + "death_2.wav"), preload(SWARM_DIR + "death_3.wav"),
	],
}

const INSECT_CLIPS := {
	&"crawler_call": [
		preload(SWARM_DIR + "crawler_call_1.wav"),
		preload(SWARM_DIR + "crawler_call_2.wav"),
		preload(SWARM_DIR + "crawler_call_3.wav"),
	],
	&"charger_windup": [preload(SWARM_DIR + "charger_windup.wav")],
	&"charger_hurt": [
		preload(SWARM_DIR + "charger_hurt_1.wav"),
		preload(SWARM_DIR + "charger_hurt_2.wav"),
		preload(SWARM_DIR + "charger_hurt_3.wav"),
	],
	&"charger_death": [
		preload(SWARM_DIR + "charger_death_1.wav"),
		preload(SWARM_DIR + "charger_death_2.wav"),
		preload(SWARM_DIR + "charger_death_3.wav"),
	],
	&"leaper_spawn": [preload(SWARM_DIR + "leaper_spawn.wav")],
	&"leaper_run": [preload(SWARM_DIR + "leaper_run.wav")],
	&"leaper_charge": [
		preload("res://assets/audio/enemies/leaper_charge.wav"),
		preload("res://assets/audio/enemies/leaper_charge_2.wav"),
		preload("res://assets/audio/enemies/leaper_charge_3.wav"),
	],
	&"leaper_jump": [
		preload("res://assets/audio/enemies/leaper_jump.wav"),
		preload("res://assets/audio/enemies/leaper_jump_2.wav"),
		preload("res://assets/audio/enemies/leaper_jump_3.wav"),
	],
	&"leaper_hurt": [
		preload(SWARM_DIR + "leaper_hurt_1.wav"),
		preload(SWARM_DIR + "leaper_hurt_2.wav"),
		preload(SWARM_DIR + "leaper_hurt_3.wav"),
	],
	&"leaper_death": [
		preload(SWARM_DIR + "leaper_death_1.wav"),
		preload(SWARM_DIR + "leaper_death_2.wav"),
		preload(SWARM_DIR + "leaper_death_3.wav"),
	],
	&"swarm_rush": [preload(SWARM_DIR + "swarm_rush.wav")],
	&"swarm_detail": [preload(SWARM_DIR + "swarm_detail.wav")],
}

const DRONE_DIR := "res://assets/audio/enemies/"
const DRONE_CLIPS := {
	&"gun_flyby": [
		preload(DRONE_DIR + "gun_flyby.wav"), preload(DRONE_DIR + "gun_flyby_2.wav"),
		preload(DRONE_DIR + "gun_flyby_3.wav"),
	],
	&"gun_sand": [preload(DRONE_DIR + "gun_sand.wav"), preload(DRONE_DIR + "gun_sand_2.wav")],
	&"drone_death": [
		preload(DRONE_DIR + "drone_death.wav"), preload(DRONE_DIR + "drone_death_2.wav"),
		preload(DRONE_DIR + "drone_death_3.wav"),
	],
	&"drone_fall": [preload(DRONE_DIR + "drone_fall.wav"), preload(DRONE_DIR + "drone_fall_2.wav")],
	&"drone_debris_hit": [
		preload(DRONE_DIR + "drone_debris_hit.wav"), preload(DRONE_DIR + "drone_debris_hit_2.wav"),
		preload(DRONE_DIR + "drone_debris_hit_3.wav"),
	],
}

# A crowd shares a few voices. Only the nearest members of each group get one.
const LOOP_CAPS := {
	&"crawler_scuttle": 3, &"charger_run": 2, &"leaper_run": 2, &"scarab_chatter": 2,
	&"swarm_rush": 1, &"swarm_detail": 1,
	&"leaper_fly": 2, &"drone_engine": 2, &"drone_pursuit": 2, &"gun_burst": 2,
	&"rocket_incoming": 2, &"boss_breath": 1, &"portal_hum": 1,
	&"laser_travel": 2,
}
const PRIORITY := [
	&"rocket_incoming", &"rocket_impact", &"drone_lock", &"laser_lock",
	&"leaper_charge", &"leaper_fly", &"charger_windup", &"charger_charge", &"laser_warning",
	&"laser_fire", &"laser_impact", &"claw_warning", &"finger_slam", &"boss_death", &"boss_emerge",
]
const MAX_VOICES := 28
const RANGE_REFRESH := 0.07
# The second chirp doubles as a shorter, quieter tracking reminder.
const LASER_REMINDER_OFFSET := 0.14

class Voice extends AudioStreamPlayer3D:
	var default_filter_db := attenuation_filter_db
	var cue: StringName
	var emitter: Node3D
	var attached := false
	var fading := false
	var gain := 1.0

@onready var _glider := $"../Glider" as GliderPlayer
var _clips: Dictionary[StringName, AudioStreamWAV] = {}
var _last_take: Dictionary[StringName, int] = {}
var _voices: Array[Voice] = []
var _next_play: Dictionary[StringName, float] = {}
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
var _refresh := 0.0
@onready var _swarm := SwarmApproach.new()
var _next_call := 0.0


func _ready() -> void:
	add_to_group(&"enemy_audio")
	# The pixel renderer puts the gameplay camera inside a SubViewport.
	get_viewport().audio_listener_enable_3d = true
	for cue: StringName in CUES:
		if INSECT_CLIPS.has(cue):
			_clips[cue] = INSECT_CLIPS[cue][0]
		else:
			_clips[cue] = load("res://assets/audio/enemies/%s.wav" % cue)
	add_child(_swarm)
	_swarm.add_to_group(_group(&"swarm_rush"))
	_swarm.add_to_group(_group(&"swarm_detail"))
	_glider.run_ended.connect(_silence)


static func _mixer(source: Node) -> EnemyAudio:
	if source == null or not source.is_inside_tree():
		return null
	return source.get_tree().get_first_node_in_group(&"enemy_audio") as EnemyAudio


static func play(source: Node, cue: StringName, at: Vector3) -> void:
	var mixer := _mixer(source)
	if mixer != null:
		mixer._start(cue, at, source)


static func follow(source: Node3D, cue: StringName, offset_seconds := 0.0) -> void:
	var mixer := _mixer(source)
	if mixer == null:
		return
	if LOOP_CAPS.has(cue):
		# SceneTree automatically drops the emitter on despawn.
		source.add_to_group(_group(cue))
		if cue in [&"gun_burst", &"leaper_fly", &"rocket_incoming", &"laser_travel"]:
			mixer._refresh = 0.0
	else:
		mixer._start(cue, source.global_position, source, true, offset_seconds)


static func stop(source: Node3D, cue: StringName) -> void:
	var mixer := _mixer(source)
	if mixer == null:
		return
	if LOOP_CAPS.has(cue) and source.is_in_group(_group(cue)):
		source.remove_from_group(_group(cue))
	for voice in mixer._voices:
		if voice.cue == cue and voice.emitter == source:
			voice.fading = true


static func _group(cue: StringName) -> StringName:
	return StringName("enemy_loop_" + String(cue))


func _silence() -> void:
	for voice in _voices:
		_release(voice)
	_next_play.clear()
	_next_call = 0.0
	_refresh = 0.0
	_swarm.reset()


func _release(voice: Voice) -> void:
	voice.stop()
	voice.cue = &""
	voice.emitter = null


func _acquire(cue: StringName) -> Voice:
	var quietest: Voice
	for voice in _voices:
		if voice.cue == &"":
			return voice
		if not PRIORITY.has(voice.cue) and (quietest == null or voice.volume_db < quietest.volume_db):
			quietest = voice
	if _voices.size() >= MAX_VOICES:
		if not PRIORITY.has(cue) or quietest == null:
			return null
		_release(quietest)
		return quietest
	var player := Voice.new()
	player.bus = &"Enemies"
	# Distance is measured from the rider. The camera supplies the stereo direction.
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	player.finished.connect(_release.bind(player))
	add_child(player)
	_voices.append(player)
	return player


func _level(voice: Voice) -> float:
	if voice.emitter == _swarm:
		return voice.gain * _swarm.gain_for(voice.cue)
	var radius: float = CUES[voice.cue][1]
	if is_inf(radius):
		return voice.gain
	var distance := _glider.global_position.distance_to(voice.global_position)
	return voice.gain * (1.0 - smoothstep(radius * 0.08, radius, distance))


func _select_take(cue: StringName, takes: Array) -> AudioStreamWAV:
	if takes.size() == 1:
		return takes[0]
	var previous: int = _last_take.get(cue, -1)
	var index := _rng.randi_range(0, takes.size() - 1)
	if index == previous:
		index = (index + _rng.randi_range(1, takes.size() - 1)) % takes.size()
	_last_take[cue] = index
	return takes[index]


func _start(cue: StringName, at: Vector3, source: Node, attach := false, offset := 0.0) -> void:
	if _glider.is_run_ended() or _clock < _next_play.get(cue, 0.0):
		return
	var settings: Array = CUES[cue]
	if _glider.global_position.distance_to(at) >= settings[1]:
		return
	# Only a full acquisition can start the cooldown. A new lock takes
	# precedence over another drone's quieter reminder, in either order.
	var reminder := cue == &"laser_lock" and offset > 0.0
	if cue == &"laser_lock":
		for active in _voices:
			if active.cue == cue and not active.fading:
				if reminder:
					return
				active.fading = true
	var voice := _acquire(cue)
	if voice == null:
		return
	if settings.size() > 2 and not reminder:
		_next_play[cue] = _clock + settings[2]
	var swarm := source.is_in_group(&"swarm_crawler") and SWARM_CLIPS.has(cue)
	voice.cue = cue
	var takes: Array = SWARM_CLIPS[cue] if swarm else INSECT_CLIPS.get(cue, DRONE_CLIPS.get(cue, []))
	voice.stream = _clips[cue] if takes.is_empty() else _select_take(cue, takes)
	# Preserve fine sand and metal detail, and reset the filter when the voice is reused.
	var detailed := not takes.is_empty() or cue in [
		&"gun_burst", &"gun_spin", &"drone_lock", &"laser_fire", &"laser_travel", &"laser_impact"
	]
	var rider_warning := is_inf(settings[1])
	voice.panning_strength = 0.5 if rider_warning else 1.0
	voice.attenuation_filter_db = 0.0 if rider_warning else (-3.0 if detailed else voice.default_filter_db)
	voice.emitter = source as Node3D if attach else null
	voice.attached = attach
	voice.fading = false
	voice.global_position = at
	voice.gain = db_to_linear(settings[0])
	if reminder:
		voice.gain *= db_to_linear(-4.0)
	# The victory menu pauses the game as soon as the boss goes down.
	voice.process_mode = PROCESS_MODE_ALWAYS if cue == &"boss_death" else PROCESS_MODE_INHERIT
	var looped := LOOP_CAPS.has(cue)
	voice.volume_linear = 0.0001 if looped else _level(voice)
	# Attached timed warnings must stay locked to their gameplay clocks.
	voice.pitch_scale = 1.0
	if not attach or looped:
		voice.pitch_scale = _rng.randf_range(0.94, 1.06)
	if looped:
		offset = _rng.randf() * voice.stream.get_length()
	if cue == &"laser_travel":
		voice.pitch_scale = 0.8
		offset = 0.0
	elif cue == &"gun_burst":
		voice.pitch_scale = 1.0
		offset = 0.0
	if rider_warning or cue in [&"charger_windup", &"charger_charge", &"leaper_charge", &"rocket_incoming"]:
		_swarm.warn()
	voice.play(offset)
	cue_started.emit(cue, at)


func _process(delta: float) -> void:
	if _glider.is_run_ended():
		return
	_clock += delta
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = RANGE_REFRESH
		for cue: StringName in LOOP_CAPS:
			_select_loops(cue)
		_swarm.finish_sample(_glider.global_position)
	_swarm.advance(delta)
	for voice in _voices:
		if voice.cue == &"":
			continue
		if voice.attached:
			if not is_instance_valid(voice.emitter) or not voice.emitter.is_inside_tree():
				voice.fading = true
			else:
				voice.global_position = voice.emitter.global_position
				if voice.cue == &"drone_pursuit":
					_update_pursuit(voice, delta)
				if voice.cue == &"laser_travel":
					var distance := _glider.global_position.distance_to(voice.global_position)
					# Sweep into the strike based on remaining distance, even when chasing a boost.
					voice.pitch_scale = lerpf(1.39, 0.80, smoothstep(0.0, 75.0, distance))
				elif voice.cue == &"leaper_fly":
					# Let the rush deepen only as the leaper closes in.
					var distance := _glider.global_position.distance_to(voice.global_position)
					voice.pitch_scale = lerpf(0.93, 1.04, smoothstep(0.0, 65.0, distance))
				elif voice.cue == &"rocket_incoming":
					# A falling whistle marks the final approach, even on a near miss.
					var radius: float = CUES[voice.cue][1]
					var range_m := _glider.global_position.distance_to(voice.global_position)
					voice.pitch_scale = lerpf(0.84, 1.12, smoothstep(0.0, radius, range_m))
		var target := 0.0 if voice.fading else _level(voice)
		voice.volume_linear = move_toward(voice.volume_linear, target, delta * 14.0)
		if voice.fading and voice.volume_linear <= 0.0001:
			_release(voice)


func _update_pursuit(voice: Voice, delta: float) -> void:
	var drone := voice.emitter as CharacterBody3D
	var to_rider := drone.global_position.direction_to(_glider.global_position)
	var closing := (drone.velocity - _glider.linear_velocity).dot(to_rider)
	var thrust := smoothstep(1.0, 26.0, drone.velocity.length())
	var pitch := 0.84 + 0.21 * thrust + clampf(closing / 225.0, -0.18, 0.22)
	voice.pitch_scale = move_toward(voice.pitch_scale, pitch, delta * 2.5)
	voice.gain = db_to_linear(CUES[&"drone_pursuit"][0]) * sqrt(thrust)


func _select_loops(cue: StringName) -> void:
	var nearest: Array[Node3D] = []
	var distances: Array[float] = []
	var limit: int = LOOP_CAPS[cue]
	var radius: float = CUES[cue][1]
	var position := _glider.global_position
	for node: Node3D in get_tree().get_nodes_in_group(_group(cue)):
		if node == _swarm and _swarm.gain_for(cue) < 0.002:
			continue
		var d := node.global_position.distance_squared_to(position)
		if cue in SwarmApproach.GROUND_LOOPS:
			if node.is_stunned() or not node.is_alive() or node.is_queued_for_deletion():
				continue
			if cue != &"crawler_scuttle" or node.is_in_group(&"swarm_crawler"):
				if node.velocity.is_zero_approx() or (node.garrisoned and not node.is_garrison_aggroed()):
					continue
				_swarm.collect(node, d)
		if d >= radius * radius or (nearest.size() == limit and d >= distances.back()):
			continue
		if cue == &"scarab_chatter" and node.is_stunned():
			continue
		if cue == &"drone_pursuit" and (not node is CharacterBody3D or node.velocity.length_squared() < 4.0):
			continue
		var idx := distances.bsearch(d)
		distances.insert(idx, d)
		nearest.insert(idx, node)
		if nearest.size() > limit:
			distances.pop_back()
			nearest.pop_back()
	if cue == &"crawler_scuttle" and _clock >= _next_call and not nearest.is_empty():
		var caller := nearest[_rng.randi_range(0, nearest.size() - 1)]
		if caller.is_in_group(&"swarm_crawler"):
			_start(&"crawler_call", caller.global_position, caller, true)
			_next_call = _clock + _rng.randf_range(2.2, 4.3)
	for voice in _voices:
		if voice.cue != cue:
			continue
		if is_instance_valid(voice.emitter) and nearest.has(voice.emitter):
			nearest.erase(voice.emitter)
			voice.fading = false
		else:
			voice.fading = true
	for node in nearest:
		_start(cue, node.global_position, node, true)
