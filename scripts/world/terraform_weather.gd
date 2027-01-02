extends Node3D

## A single wind-driven coverage map for the lower clouds and their shadows.
## Each World3D has its own clock, wind and projection, including the title.
const COVERAGE := preload("res://assets/materials/storm_coverage.tres")
const TILE_M := 6144.0
const CLOUD_UNIT_M := 560.0
const START_M := Vector2(5066.0, 252.0)

var _shadows: Array[Decal] = []
var _wind: WindField
var _offset := START_M
var _last_seconds := 0.0


func _init(wind: WindField) -> void:
	name = "TerraformWeather"
	_wind = wind
	# Four tiles around the nearest corner cover at least 3 km in every
	# direction. Recycle the off-screen pair as the player crosses a tile.
	for i in 4:
		var shadow := Decal.new()
		shadow.name = "CloudShadow%d" % i
		shadow.size = Vector3(TILE_M, 512.0, TILE_M)
		shadow.upper_fade = 0.01
		shadow.lower_fade = 0.01
		shadow.normal_fade = 0.0
		shadow.cull_mask = TerrainManager.GROUND_LIGHT_MASK
		shadow.texture_albedo = COVERAGE
		add_child(shadow)
		_shadows.append(shadow)


func update_weather(sky: ShaderMaterial, seconds: float, sun: Vector3, darkness: float) -> void:
	# High winds keep moving east even as the local gusts veer. Integrate
	# displacement so a change in direction cannot teleport the weather.
	var wind := _wind.get_wind_direction() * _wind.wind_strength if _wind != null else Vector2.ZERO
	var velocity := Vector2(2.1, 0.86) + wind * 0.33
	_offset -= velocity * (seconds - _last_seconds)
	_last_seconds = seconds
	var camera := get_viewport().get_camera_3d()
	var eye := camera.global_position if camera else Vector3.ZERO
	# Alternating dry and humid stretches along the westbound route.
	var moisture := 0.5 + 0.5 * sin(-eye.x * 0.00047 + 1.0)
	sky.set_shader_parameter(&"storm_map", Vector4(_offset.x, _offset.y, CLOUD_UNIT_M, TILE_M))
	sky.set_shader_parameter(&"rain_wind", velocity.normalized())
	sky.set_shader_parameter(&"moisture", moisture)
	sky.set_shader_parameter(&"sheet_lightning", _lightning(seconds) * (1.0 - darkness))

	# Project opposite the sun. Soften and fade at grazing angles before
	# the accelerated sunrise/sunset would send shadows racing past Eve.
	var strength := smoothstep(0.045, 0.24, sun.y) * (1.0 - darkness)
	visible = strength > 0.001
	if not visible:
		return
	var projection := Vector2(sun.x, sun.z) * (0.78 * CLOUD_UNIT_M / sqrt(sun.y * sun.y + 0.055))
	var origin := -_offset - projection
	var corner := (Vector2(eye.x, eye.z) - origin).snapped(Vector2.ONE * TILE_M) + origin
	for i in _shadows.size():
		var center := corner + (Vector2(i % 2, i >> 1) - Vector2(0.5, 0.5)) * TILE_M
		_shadows[i].position = Vector3(center.x, 60.0, center.y)
		_shadows[i].albedo_mix = strength * lerpf(0.30, 0.52, moisture)


static func _lightning(seconds: float) -> float:
	if GameSettings.preferences.get("reduced", false):
		return 0.0
	# A soft, occasional glow inside distant storm cores only.
	var interval := floorf(seconds / 43.0)
	var age := fposmod(seconds, 43.0) - (17.0 + 9.0 * sin(interval * 4.17))
	return smoothstep(0.0, 0.18, age) * (1.0 - smoothstep(0.18, 0.90, age))
