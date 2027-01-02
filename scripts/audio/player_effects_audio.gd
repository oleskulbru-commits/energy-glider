extends AudioStreamPlayer

## Local feedback shares a bounded set of voices, independent of enemy voice limits.
signal cue_started(cue: StringName)

const DIR := "res://assets/audio/feedback/"
const CLIPS := {
	&"steel_impact": preload(DIR + "steel_impact.wav"),
	&"rock_impact": preload("res://assets/audio/hoverboard/one_shots/land_heavy_2.wav"),
	&"departure": preload(DIR + "departure.wav"),
	&"vestige_drop": preload(DIR + "vestige.wav"),
	&"vestige": preload(DIR + "vestige.wav"),
	&"shockwave": preload(DIR + "shockwave.wav"),
	&"phantom": preload(DIR + "phantom.wav"),
	&"protocol_on": preload(DIR + "protocol_on.wav"),
	&"protocol_off": preload(DIR + "protocol_off.wav"),
	&"chain_reaction": preload(DIR + "chain_reaction.wav"),
}
const CHAIN_WINDOW := 0.11
const AUDIBLE_RANGE := 95.0

var _last_frame := {}
var _blast_count := 0
var _nearest := INF
var _cooldown := 0.0


func _ready() -> void:
	bus = &"SFX"
	volume_db = -7.0
	var voices := AudioStreamPolyphonic.new()
	voices.polyphony = 16
	stream = voices
	set_process(false)


func cue(key: StringName, trim_db := 0.0, pitch := 1.0, gap := 0.0) -> void:
	var frame := Engine.get_physics_frames()
	if _last_frame.has(key) and frame - _last_frame[key] < ceili(gap * Engine.physics_ticks_per_second):
		return
	if not playing:
		play()
	var playback := get_stream_playback() as AudioStreamPlaybackPolyphonic
	if playback.play_stream(CLIPS[key], 0.0, trim_db, pitch) != AudioStreamPlaybackPolyphonic.INVALID_ID:
		_last_frame[key] = frame
		cue_started.emit(key)


func add_blast(distance: float) -> void:
	if distance >= AUDIBLE_RANGE:
		return
	_nearest = minf(_nearest, distance)
	_blast_count += 1
	set_process(true)


func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	if _cooldown > 0.0:
		return
	if _blast_count == 0:
		set_process(false)
		return
	# Sample the closest explosion of the volley. Larger cascades gain weight
	# without playing a new transient for every link.
	var size := minf(1.0, (_blast_count - 1) / 5.0)
	var trim := -5.0 + size * 2.5 - 24.0 * smoothstep(9.0, AUDIBLE_RANGE, _nearest)
	cue(&"chain_reaction", trim, 1.06 - size * 0.24)
	_nearest = INF
	_blast_count = 0
	_cooldown = CHAIN_WINDOW


func reset() -> void:
	stop()
	set_process(false)
	_last_frame.clear()
	_nearest = INF
	_blast_count = 0
	_cooldown = 0.0
