extends MeshInstance3D

## Audiovisual preview. Later storm gameplay should reduce spawns, stop living
## enemies until they have a cower animation, halve collision damage to the rider,
## and leave no extra whirlwinds behind.
const SKY := preload("res://assets/materials/desert_sky.tres")
const WALL := preload("res://shaders/sandstorm_wall.gdshader")
const SIZE := Vector3(920.0, 850.0, 4800.0)
const SPEED := 50.0
const START_DISTANCE := 1900.0

var _origin: Vector3
var _age := 0.0
var _dust := ShaderMaterial.new()
var _grains := MultiMeshInstance3D.new()
var _sand := ShaderMaterial.new()
var _rumble: AudioStreamPlayer
var _gale: AudioStreamPlayer
var _impact: AudioStreamPlayer
var _struck := false
@onready var _cycle: DayNightCycle = $"../DayNightCycle"
@onready var _streams := $"../WindStreaks"


func _ready() -> void:
	process_priority = -5
	var terrain := $"../TerrainManager" as TerrainManager
	_origin = Vector3(terrain.run_origin.x, 255.0, terrain.run_origin.y)
	rotation.y = deg_to_rad(19.0)
	var volume := BoxMesh.new()
	volume.size = SIZE
	mesh = volume
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_dust.shader = WALL
	_dust.set_shader_parameter("billows", SKY.get_shader_parameter("cloud_noise"))
	_dust.set_shader_parameter("bounds", SIZE * 0.5)
	_dust.render_priority = -20
	material_override = _dust
	_sand.shader = preload("res://shaders/storm_grains.gdshader")
	_sand.set_shader_parameter("wind", global_basis.x)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = QuadMesh.new()
	batch.instance_count = 6000
	batch.custom_aabb = AABB(Vector3.ONE * -17.0, Vector3.ONE * 34.0)
	_grains.multimesh = batch
	_grains.material_override = _sand
	_grains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grains)
	_grains.top_level = true
	_grains.hide()
	_rumble = _voice(preload("res://assets/audio/sandstorm/front.wav"))
	_gale = _voice(preload("res://assets/audio/sandstorm/gale.wav"))
	_impact = _voice(preload("res://assets/audio/sandstorm/impact.wav"))
	_process(0.0)


func _process(delta: float) -> void:
	_age += delta
	var distance := _age * SPEED - START_DISTANCE
	global_position = _origin + global_basis.x * distance
	_dust.set_shader_parameter("age", _age)
	var camera := get_viewport().get_camera_3d()
	if camera:
		_update_weather(camera.global_position)
	if distance > 2900.0 and _cycle.storm_shadow <= 0.0:
		queue_free()


func _update_weather(eye: Vector3) -> void:
	var p := to_local(eye)
	var span := (1.0 - smoothstep(2090.0, 2400.0, absf(p.z))) * (1.0 - smoothstep(20.0, 210.0, p.y))
	var front := 125.0 + 116.0 * (1.0 - smoothstep(20.0, 190.0, eye.y)) - p.x
	var wake := p.x + 310.0
	var cover := span * smoothstep(-510.0, 55.0, front) * smoothstep(-1100.0, 0.0, wake)
	var inside := span * smoothstep(-65.0, 68.0, front) * smoothstep(-95.0, 35.0, wake)
	var gust := 0.5 + 0.29 * sin(_age * 2.7 + p.z * 0.04) + 0.21 * sin(_age * 5.1)
	var grit := lerpf(cover * 0.31, 0.78 + 0.22 * gust, inside)
	_mix_storm(front, wake, span, inside, gust)
	_cycle.storm_shadow = cover
	_cycle.storm_dust = grit
	_streams.storm_wind = global_basis.x * 32.0 * grit
	_dust.set_shader_parameter("immersion", inside)
	_grains.visible = grit > 0.001
	if _grains.visible:
		_grains.global_position = eye
		_sand.set_shader_parameter("age", _age)
		_sand.set_shader_parameter("strength", grit)


func _voice(stream: AudioStream) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.bus = &"SFX"
	voice.stream = stream
	add_child(voice)
	return voice


func _mix_storm(front: float, wake: float, span: float, inside: float, gust: float) -> void:
	var approach := smoothstep(-1800.0, 0.0, front)
	var tail := smoothstep(-1100.0, 0.0, wake)
	var roar := span * approach * tail
	_rumble.pitch_scale = 0.78 + 0.14 * approach
	_loop_gain(_rumble, roar * (0.75 - 0.32 * inside))
	var wind := span * smoothstep(-450.0, 45.0, front) * smoothstep(-570.0, 0.0, wake)
	_gale.pitch_scale = 0.88 + 0.18 * gust
	_loop_gain(_gale, wind * 0.22 + inside * (0.43 + 0.32 * gust))
	# Only strike on the advancing face, never on the retreating edge.
	if not _struck and inside >= 0.5 and wake > 0.0:
		_struck = true
		_impact.play()


func _loop_gain(voice: AudioStreamPlayer, gain: float) -> void:
	voice.volume_linear = gain
	if gain > 0.001:
		if not voice.playing:
			voice.play()
	elif voice.playing:
		voice.stop()
