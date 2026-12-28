extends Node

const QUAKE := preload("res://assets/audio/rifts/quake.wav")
const RUBBLE := preload("res://assets/audio/rifts/rubble.wav")
const RUPTURE := preload("res://assets/audio/rifts/rupture.wav")
const SAMPLE_INTERVAL := 0.055
var _sites := PackedVector3Array()
var _times := PackedFloat32Array()
var _bounds: AABB
var _clock := 0.0
var _next_sample := 0.0
var _next_crack := 0.0
var _roar := 0.0
var _cascade := 0.0
var _rumble := AudioStreamPlayer.new()
var _stones := AudioStreamPlayer.new()
var _rng := RandomNumberGenerator.new()
@onready var _rig: PlayerRig = $"../../../PlayerRig"


func add_wave(points: PackedVector3Array, launches: PackedColorArray, bounds: AABB) -> void:
	var area := bounds.grow(360.0)
	_bounds = area if _sites.is_empty() else _bounds.merge(area)
	set_process(true)
	# Reuse the visual emission timeline, sampling roughly every six metres.
	for i in range(0, points.size(), 3):
		if launches[i].r < 0.0:
			continue
		_sites.append(points[i])
		_times.append(_clock + launches[i].r)


func _ready() -> void:
	_rumble.stream = QUAKE
	_stones.stream = RUBBLE
	for voice in [_rumble, _stones]:
		voice.bus = &"SFX"
		voice.volume_linear = 0.0
		add_child(voice)


func _process(delta: float) -> void:
	_clock += delta
	if _clock >= _next_sample:
		_next_sample = _clock + SAMPLE_INTERVAL
		_sample(_rig.get_tracking_position())
	_mix(_rumble, _roar, delta)
	_mix(_stones, _cascade, delta)


func _sample(rider: Vector3) -> void:
	_roar = 0.0
	_cascade = 0.0
	if not _bounds.has_point(rider):
		return
	var closest := INF
	var strike := Vector3.ZERO
	var fresh := INF
	var pressure := 0.0
	for i in _sites.size():
		var age := _clock - _times[i]
		if age < -0.65:
			continue
		var d2 := rider.distance_squared_to(_sites[i])
		if age >= 0.0:
			closest = minf(closest, d2)
		if age > 2.8 or d2 > 360.0 * 360.0:
			continue
		var pulse := smoothstep(-0.65, 0.0, age) * (1.0 - smoothstep(0.18, 2.8, age))
		pressure = maxf(pressure, pulse * (1.0 - smoothstep(0.0, 360.0, sqrt(d2))))
		if age >= 0.0 and age < 0.2 and d2 < fresh:
			fresh = d2
			strike = _sites[i]
	_cascade = 0.86 * (1.0 - smoothstep(6.0, 62.0, sqrt(closest)))
	_roar = 1.38 * pressure
	_rumble.pitch_scale = 0.8 + pressure * 0.19
	var camera := _rig.get_follow_camera()
	if camera != null and pressure > 0.0:
		camera.rumble_ground(0.68 * pow(pressure, 5.0))
	if _clock < _next_crack or fresh > 260.0 * 260.0:
		return
	var near := 1.0 - smoothstep(5.0, 260.0, sqrt(fresh))
	_next_crack = _clock + _rng.randf_range(0.48, 1.05)
	if camera != null:
		camera.rumble_ground(near * near)
	var crack := AudioStreamPlayer3D.new()
	crack.bus = &"SFX"
	crack.stream = RUPTURE
	crack.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	crack.panning_strength = 0.72
	crack.volume_db = linear_to_db(maxf(0.001, 0.72 * near))
	crack.pitch_scale = _rng.randf_range(0.61, 0.97)
	add_child(crack)
	crack.global_position = strike
	crack.finished.connect(crack.queue_free)
	crack.play()


func _mix(voice: AudioStreamPlayer, target: float, delta: float) -> void:
	var rate := 9.0 if target > voice.volume_linear else 3.0
	voice.volume_linear = lerpf(voice.volume_linear, target, 1.0 - exp(-rate * delta))
	if voice.volume_linear > 0.001:
		if not voice.playing:
			voice.play()
	elif voice.playing:
		voice.stop()
