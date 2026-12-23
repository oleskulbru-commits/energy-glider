extends AudioStreamPlayer

## Two slightly different lub-dubs, each 750 ms apart. Use the sample clock
## for the screen pulse so changing the tempo doesn't restart or drift.
const PERIOD := 0.75
const BUSES := [&"SFX", &"Music"]
const OPEN_HZ := 19000.0

var _filter: AudioEffectLowPassFilter


func _init() -> void:
	name = "CriticalHeartbeat"
	stream = preload("res://assets/audio/feedback/heartbeat.wav")
	# The heartbeat sits well below the cutoff and follows the effects slider.
	bus = &"SFX"


func mix_warning(strength: float, urgency: float) -> void:
	pitch_scale = lerpf(1.0, 1.42, urgency)
	volume_linear = strength * lerpf(0.29, 0.42, urgency)
	var cutoff := lerpf(1750.0, 900.0, urgency)
	if _filter == null:
		_filter = AudioEffectLowPassFilter.new()
		_filter.resonance = 0.5
		_filter.db = AudioEffectFilter.FILTER_12DB
		_filter.cutoff_hz = OPEN_HZ
		for channel: StringName in BUSES:
			var index := AudioServer.get_bus_index(channel)
			if index >= 0:
				AudioServer.add_bus_effect(index, _filter)
	_filter.cutoff_hz = OPEN_HZ * pow(cutoff / OPEN_HZ, strength)
	if not playing:
		play()


func pulse() -> float:
	var t := fmod(get_playback_position(), PERIOD)
	var first := smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.08, 0.27, t))
	var second := smoothstep(0.20, 0.29, t) * (1.0 - smoothstep(0.29, 0.57, t))
	return first + 0.62 * second


func _exit_tree() -> void:
	silence()


func silence() -> void:
	if _filter == null:
		return
	stop()
	# Bus effects outlive the scene. Other systems can change the slot order.
	for channel: StringName in BUSES:
		var index := AudioServer.get_bus_index(channel)
		if index < 0:
			continue
		for slot in AudioServer.get_bus_effect_count(index):
			if AudioServer.get_bus_effect(index, slot) == _filter:
				AudioServer.remove_bus_effect(index, slot)
				break
	_filter = null
