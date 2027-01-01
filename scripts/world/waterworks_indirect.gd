extends RefCounted

## The lake, its landmarks and moving receivers use one linear palette.
## Each visit has its own region boundaries and the same viewport clock.
signal palette_changed(parameter: StringName, light: Vector3)

const MAX_CLEARANCE := 16.0
# Shoreline, Mirror Flats, Waterworks, Salt Gardens, Dead Sea.
const REGIONS := [
	Vector3(1.14, 0.63, 0.36), Vector3(0.80, 1.04, 1.21), Vector3(1.06, 0.85, 0.61),
	Vector3(0.58, 0.79, 1.05), Vector3(0.61, 0.93, 1.16),
]
# Sand, mud, dry salt, shallow brine, deep brine.
const BEDS := [
	Vector3(0.92, 0.26, 0.095), Vector3(0.76, 0.52, 0.27), Vector3.ONE,
	Vector3(0.39, 0.86, 1.18), Vector3(0.29, 0.47, 0.72),
]
var _fill := Vector3.ZERO
var _bounce := Vector3.ZERO


func bind(material: ShaderMaterial) -> void:
	material.set_shader_parameter(&"salt_tints", PackedVector3Array(REGIONS))
	material.set_shader_parameter(&"bed_tints", PackedVector3Array(BEDS))
	bind_daylight(material)


func bind_daylight(material: ShaderMaterial) -> void:
	if not palette_changed.is_connected(material.set_shader_parameter):
		palette_changed.connect(material.set_shader_parameter)
	material.set_shader_parameter(&"works_sky", _fill)
	material.set_shader_parameter(&"works_salt", _bounce)


func has_daylight() -> bool:
	return _bounce.x > 0.0


func reflected_light(bed: Vector3, clearance: float) -> Vector3:
	return _bounce * bed * (0.86 * (1.0 - smoothstep(1.0, MAX_CLEARANCE, clearance)))


func update_light(elevation: float, zenith: Color, horizon: Color, sunlight: Color, darkness: float) -> void:
	var day := smoothstep(-0.075, 0.26, elevation) * (1.0 - darkness)
	var sky := zenith.lerp(horizon, 0.28).lerp(Color("c8e0ff"), 0.46).srgb_to_linear()
	var salt := Color("e6f2ff").lerp(sunlight, 0.32).srgb_to_linear()
	var fill := Vector3(sky.r, sky.g, sky.b) * lerpf(0.023, 0.24, day)
	var bounce := Vector3(salt.r, salt.g, salt.b) * (0.58 * day)
	if _fill != fill:
		_fill = fill
		palette_changed.emit(&"works_sky", _fill)
	if _bounce != bounce:
		_bounce = bounce
		palette_changed.emit(&"works_salt", _bounce)
