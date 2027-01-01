extends RefCounted

## One daylight palette per viewport. The first two columns are the warm
## sand and cool sky in linear space. The last is the current sun direction.
signal palette_changed(parameter: StringName, palette: Basis)

const Grid := preload("res://scripts/terrain/dune_light_grid.gd")
const Surface := preload("res://scripts/materials/dune_surface.gd")
const MAX_CLEARANCE := 16.0
var _palette := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)


func bind(material: ShaderMaterial) -> void:
	if not palette_changed.is_connected(material.set_shader_parameter):
		palette_changed.connect(material.set_shader_parameter)
	material.set_shader_parameter(&"dune_light", _palette)


func update_light(sun: Vector3, zenith: Color, sunlight: Color, darkness: float) -> void:
	var day := smoothstep(-0.045, 0.22, sun.y) * (1.0 - darkness)
	if day <= 0.0 and not has_daylight():
		return
	var high := smoothstep(0.04, 0.57, sun.y)
	var warm := Color("ffa269").lerp(Color("ffe7ce"), high).lerp(sunlight, 0.22).srgb_to_linear()
	var cool := zenith.lerp(Color("a7c8ff"), 0.68).srgb_to_linear()
	var palette := Basis(Vector3(warm.r, warm.g, warm.b) * day,
			Vector3(cool.r, cool.g, cool.b) * day, sun)
	if palette != _palette:
		_palette = palette
		palette_changed.emit(&"dune_light", _palette)


func has_daylight() -> bool:
	return _palette.x.x > 0.0


static func _pigment(pale: float) -> Vector3:
	return Vector3(0.78, 0.19, 0.085).lerp(Vector3(1.0, 0.52, 0.24), pale)


static func tower_ground(pale: float) -> Vector4:
	var sand := _pigment(pale)
	return Vector4(sand.x, sand.y, sand.z, 0.8)


func reflected_light(point: Vector3, clearance: float, chunks: Dictionary, key: Vector2i,
		drifts: Surface.Drifts) -> Vector4:
	if clearance >= MAX_CLEARANCE or not has_daylight():
		return Vector4.ZERO
	var chunk: Node3D = chunks.get(key)
	if not chunk or not chunk.has_meta(Grid.META):
		return Vector4.ZERO
	var grid: Grid = chunk.get_meta(Grid.META)
	var pos := Vector2(point.x, point.z)
	var sample := grid.sample(pos - Vector2(key) * ChunkBuilder.CHUNK_SIZE)
	var weight := 1.0 - smoothstep(1.0, MAX_CLEARANCE, clearance)
	if grid.crossing_x != 0.0:
		weight *= smoothstep(8.0, 160.0, absf(pos.x - grid.crossing_x))
	var pale := lerpf(sample.a, 1.0, drifts.cover(pos, key.x) * 0.72)
	var facing := (sample.r * 2.0 - 1.0) * _palette.z.x + (sample.g * 2.0 - 1.0) * _palette.z.z
	var lee := smoothstep(0.01, 0.19, -facing)
	var hollow := maxf(sample.b * 2.0 - 1.0, 0.0)
	var sand := _pigment(pale)
	var fill := _palette.x * sand * (0.41 - 0.24 * lee - 0.075 * hollow)
	fill += _palette.y * (0.034 + 0.095 * lee) * (1.0 - 0.6 * hollow)
	return Vector4(fill.x, fill.y, fill.z, 0.0) * weight
