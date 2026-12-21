extends Node3D

const SHADER := preload("res://shaders/vortex_travel.gdshader")
var _material := ShaderMaterial.new()
var _curtain := ColorRect.new()
var _light := OmniLight3D.new()
var _rumble := AudioStreamPlayer.new()
var _sand := AudioStreamPlayer.new()


func _ready() -> void:
	var wall := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(110, 60)
	wall.mesh = quad
	wall.position.z = -10.0
	_material.shader = SHADER
	_material.set_shader_parameter("motion", 0.32 if GameSettings.preferences.get("reduced", false) else 1.0)
	wall.material_override = _material
	wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wall)
	_light.position = Vector3(-1.5, 1.5, -4)
	_light.light_color = Color("ffb15c")
	_light.omni_range = 9.0
	add_child(_light)
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	layer.add_child(_curtain)
	_curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain.color = Color(0.025, 0.01, 0.006, 0)
	_rumble.stream = preload("res://assets/audio/hoverboard/loops/turbine.wav")
	_sand.stream = preload("res://assets/audio/hoverboard/loops/sand_skim.wav")
	for sound in [_rumble, _sand]:
		sound.bus = &"Hoverboard"
		sound.volume_db = -80.0
		add_child(sound)
		sound.play()
	visible = false


func update_ride(seconds: float, duration: float) -> void:
	var progress := clampf(seconds / duration, 0.0, 1.0)
	visible = seconds >= 0.0 and seconds < duration
	_material.set_shader_parameter("progress", progress)
	_material.set_shader_parameter("seconds", maxf(seconds, 0.0))
	_light.light_energy = 2.0 + 3.5 * progress
	# Hide the camera's floor crossing at each end of the ride.
	var out_time := seconds - duration
	var entry := 1.0 - smoothstep(0.0, 0.27, absf(seconds))
	var exit := smoothstep(-0.25, 0.0, out_time)
	_curtain.color = Color(0.025, 0.01, 0.006, entry) if entry > exit else Color(0.91, 0.64, 0.34, exit)
	var gain := smoothstep(-0.5, 0.25, seconds) * (1.0 - smoothstep(-0.12, 0.0, out_time))
	_rumble.pitch_scale = 0.33 + 0.18 * progress
	_rumble.volume_linear = gain * (0.32 + 0.22 * progress)
	_sand.pitch_scale = 0.53 + 0.29 * progress
	_sand.volume_linear = gain * 0.4


func fade_out() -> void:
	var fade := create_tween()
	fade.tween_property(_curtain, "color:a", 0.0, 0.1)
	fade.tween_callback(queue_free)
