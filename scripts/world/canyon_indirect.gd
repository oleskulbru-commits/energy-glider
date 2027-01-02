extends RefCounted

## One palette per clock. The columns are cool skylight and the two ends
## of the sunlit wash. Each visit has its own terrain material and biome mask.
signal palette_changed(parameter: StringName, palette: Basis)

## Only the active canyon visit tints the campaign's animated distance fog.
var haze := Color.TRANSPARENT
var _palette := Basis(Vector3(0.09, 0.15, 0.23), Vector3(1.0, 0.51, 0.27), Vector3(1.0, 0.51, 0.27))


func bind(material: ShaderMaterial) -> void:
	if not palette_changed.is_connected(material.set_shader_parameter):
		palette_changed.connect(material.set_shader_parameter)
	material.set_shader_parameter(&"canyon_light", _palette)


func sandstone_fill() -> Vector3:
	return (_palette.y + _palette.z) * 0.5


## The lens and the rider use the same openings already traced for fog and ground.
static func shaft_exposure(projection: ShaderMaterial, point: Vector3) -> float:
	# A headless or unlit visit may never have set this uniform.
	var count: Variant = projection.get_shader_parameter(&"shaft_count")
	if not count:
		return 0.0
	var slope: Vector2 = projection.get_shader_parameter(&"sun_slope")
	var shafts: PackedVector4Array = projection.get_shader_parameter(&"shafts")
	var projected := Vector2(point.x, point.z) - slope * point.y
	var light := 0.0
	for i in count:
		var shaft := shafts[i]
		var offset := projected - Vector2(shaft.x, shaft.y)
		var slit := Vector2(0.48 * offset.x, offset.y + 0.16 * offset.x)
		var beam := 1.0 - smoothstep(0.0, 190.0, slit.length_squared())
		light = maxf(light, beam * shaft.w * smoothstep(-5.0, 5.0, point.y - shaft.z))
	return light


func update_light(sun: Vector3, zenith: Color, sunlight: Color, darkness: float) -> void:
	var visible := 1.0 - darkness
	var day := smoothstep(-0.012, 0.105, sun.y) * visible
	var high := smoothstep(0.08, 0.45, sun.y)
	var sky := zenith.lerp(Color("83bcff"), 0.72).srgb_to_linear()
	var sky_fill := Vector3(sky.r, sky.g, sky.b) * (0.45 * visible)
	var pigment := Color("ff8f58").lerp(Color("ffb784"), high).lerp(sunlight, 0.14).srgb_to_linear()
	var sand := Vector3(pigment.r, pigment.g, pigment.b) * day * lerpf(1.36, 1.12, high)
	# +X faces dawn. The far opening still picks up scattered light.
	var bias := 0.56 * sun.x
	var next := Basis(sky_fill, sand * (1.0 - bias), sand * (1.0 + bias))
	if next != _palette:
		_palette = next
		palette_changed.emit(&"canyon_light", _palette)
