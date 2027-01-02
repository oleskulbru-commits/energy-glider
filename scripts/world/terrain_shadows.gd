extends RefCounted

## One directional light per game viewport. Only the receiving materials
## need the fade interval, including skyline strips created mid-crossing.
signal fade_changed(parameter: StringName, interval: Vector2)

const RANGE_M := 360.0
const SPLITS := Vector3(0.035, 0.14, 0.405)

var _sun: DirectionalLight3D
var _base_range: float
var _base_splits: Vector3
var _weight := 0.0
var _fade := Vector2.ZERO


func setup(light: DirectionalLight3D) -> void:
	_sun = light
	_base_range = light.directional_shadow_max_distance
	_base_splits = Vector3(light.directional_shadow_split_1, light.directional_shadow_split_2,
			light.directional_shadow_split_3)
	if _weight > 0.0:
		_apply()
	else:
		_publish_fade(_base_range)


func bind(material: ShaderMaterial, standalone := false) -> void:
	if standalone:
		set_weight(1.0)
	if not fade_changed.is_connected(material.set_shader_parameter):
		fade_changed.connect(material.set_shader_parameter)
	material.set_shader_parameter(&"terrain_shadow_fade", _fade)


func set_weight(weight: float) -> void:
	if weight == _weight:
		return
	_weight = weight
	if _sun:
		_apply()


func _apply() -> void:
	var distance_m := lerpf(_base_range, RANGE_M, _weight)
	# Interpolate split planes in metres. Interpolating fractions would
	# push the first split well past the glider midway through a crossing.
	var splits := _base_splits
	if _weight > 0.0:
		splits = (_base_splits * _base_range).lerp(SPLITS * RANGE_M, _weight) / distance_m
	_sun.directional_shadow_max_distance = distance_m
	_sun.directional_shadow_split_1 = splits.x
	_sun.directional_shadow_split_2 = splits.y
	_sun.directional_shadow_split_3 = splits.z
	_publish_fade(distance_m)


func _publish_fade(distance_m: float) -> void:
	_fade = Vector2(distance_m * _sun.directional_shadow_fade_start, distance_m)
	fade_changed.emit(&"terrain_shadow_fade", _fade)
