extends RefCounted

## One sky and sun response per clock. The material resolves the minerals
## at each vertex, so a formation can straddle a regional boundary.
signal palette_changed(parameter: StringName, palette: Basis)
signal daylight_changed(active: bool)

# Linear reflectance, shared by the ground, the rocks and moving objects.
# The first five entries follow the course's Region enum. The last is the
# violet underside of the Painted Steps.
const MINERALS := [
	Vector3(1.04, 0.64, 0.28),
	Vector3(0.94, 0.23, 0.095),
	Vector3(1.19, 1.01, 0.78),
	Vector3(1.03, 0.54, 0.32),
	Vector3(0.49, 0.20, 0.115),
	Vector3(0.59, 0.32, 0.64),
]
var _palette := Basis(Vector3(0.1, 0.19, 0.32), Vector3.ONE, Vector3.ZERO)


func bind(material: ShaderMaterial) -> void:
	if not palette_changed.is_connected(material.set_shader_parameter):
		palette_changed.connect(material.set_shader_parameter)
	material.set_shader_parameter(&"badlands_light", _palette)


func has_daylight() -> bool:
	return _palette.y.x > 0.0


static func mineral_color(weights: Vector4, shelter: float) -> Vector3:
	var steps := MINERALS[3].lerp(MINERALS[5], shelter)
	return MINERALS[0] * (1.0 - weights.dot(Vector4.ONE)) + MINERALS[1] * weights.x \
			+ MINERALS[2] * weights.y + steps * weights.z + MINERALS[4] * weights.w


func reflected_light(weights: Vector4, shelter: float) -> Vector3:
	return mineral_color(weights, shelter) * _palette.y


func update_light(sun: Vector3, zenith: Color, sunlight: Color, darkness: float) -> void:
	var visible := 1.0 - darkness
	var day := smoothstep(-0.008, 0.09, sun.y) * visible
	var high := smoothstep(0.05, 0.48, sun.y)
	var sky := zenith.lerp(Color("91c3ff"), 0.68).srgb_to_linear()
	var sky_fill := Vector3(sky.r, sky.g, sky.b) * (0.52 * visible)
	var sun_color := Color("ffad79").lerp(Color("fff4e6"), high).lerp(sunlight, 0.20).srgb_to_linear()
	var sand := Vector3(sun_color.r, sun_color.g, sun_color.b) * day * lerpf(1.28, 1.0, high)
	# Low sun favours the exposed side of a bank. No permanent direction
	# is stored in the bake, even when the scatterer rotates a formation.
	var next := Basis(sky_fill, sand, Vector3(sun.x, 0, sun.z) * (0.34 * day))
	if next != _palette:
		var was_lit := has_daylight()
		_palette = next
		palette_changed.emit(&"badlands_light", _palette)
		if was_lit != has_daylight():
			daylight_changed.emit(has_daylight())
