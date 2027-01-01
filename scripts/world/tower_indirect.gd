extends RefCounted

## One palette per clock. The title can run alongside a paused game at a
## different time of day. All towers in one viewport share a single update.
const HULL := preload("res://shaders/tower_hull.gdshader")
const STEEL := preload("res://assets/materials/tower_steel.tres")
const SOLAR := preload("res://assets/materials/tower_solar.tres")
const SAND := preload("res://assets/materials/sand.tres")

var _finishes: Array[ShaderMaterial] = []
var _deck: ShaderMaterial
var _sky := Vector3.ZERO
var _sand := Vector3.ZERO
var _daylight := Vector3.ZERO
var _power := 0.0


func bind(visual: Node3D, solis := false) -> void:
	var service := visual.get_node("ServiceWorks") as MeshInstance3D
	var trim := visual.get_node("Relay") as MeshInstance3D if solis else service
	if _finishes.is_empty():
		_register(_hull(STEEL))
		_register(_hull(SOLAR))
		_register(_paint(trim))
	for path in [^"Structure", ^"Approach", ^"Horizon"]:
		var model := visual.get_node(path) as MeshInstance3D
		model.set_surface_override_material(1, _finishes[0])
		if path != ^"Horizon":
			model.set_surface_override_material(2, _finishes[1])
	trim.material_override = _finishes[2]
	if solis:
		# Only the hangar shell has the finer interior grid and deck wear.
		# Never share those settings with relays, even if Solis spawns first.
		if _deck == null:
			_deck = _paint(service)
			_register(_deck)
		service.material_override = _deck
	else:
		for path in [^"Radar/Receiver", ^"Radar/Silhouette"]:
			visual.get_node(path).material_override = _finishes[2]


static func _paint(model: MeshInstance3D) -> ShaderMaterial:
	var paint := model.material_override.duplicate() as ShaderMaterial
	paint.set_shader_parameter(&"tower_bake", true)
	return paint


func _register(finish: ShaderMaterial) -> void:
	finish.set_shader_parameter(&"settled_sand", SAND.albedo_texture)
	finish.set_shader_parameter(&"deposit_tint", SandMaterial.dune_tint(SAND))
	_finishes.append(finish)
	_apply(finish)


func update_light(elevation: float, zenith: Color, horizon: Color, sun: Color, darkness: float) -> void:
	var day := smoothstep(-0.07, 0.24, elevation) * (1.0 - darkness)
	var sky := zenith.lerp(horizon, 0.24).lerp(Color("bcdcff"), 0.52).srgb_to_linear()
	var sand := Color("ff8952").lerp(sun, 0.22).srgb_to_linear()
	# Keep the incident light separate from the iron-rich sand. Salt and
	# basalt can then reflect blue skylight without amplifying a weak channel.
	var daylight := Color.WHITE.lerp(sun, 0.32).srgb_to_linear()
	_sky = Vector3(sky.r, sky.g, sky.b) * lerpf(0.045, 0.29, day)
	_sand = Vector3(sand.r, sand.g, sand.b) * (0.56 * day)
	_daylight = Vector3(daylight.r, daylight.g, daylight.b) * (0.56 * day)
	_power = lerpf(0.26, 3.2, darkness)
	for finish in _finishes:
		_apply(finish)


func _apply(finish: ShaderMaterial) -> void:
	finish.set_shader_parameter(&"tower_sky", _sky)
	finish.set_shader_parameter(&"tower_sand", _sand)
	finish.set_shader_parameter(&"tower_daylight", _daylight)
	finish.set_shader_parameter(&"tower_power", _power)


static func _hull(source: StandardMaterial3D) -> ShaderMaterial:
	# Keep the original UV densities and packed occlusion/roughness/metal maps.
	var finish := ShaderMaterial.new()
	finish.shader = HULL
	finish.set_shader_parameter(&"albedo_tex", source.albedo_texture)
	finish.set_shader_parameter(&"orm", source.roughness_texture)
	finish.set_shader_parameter(&"normal_tex", source.normal_texture)
	finish.set_shader_parameter(&"uv_scale", Vector2(source.uv1_scale.x, source.uv1_scale.y))
	finish.set_shader_parameter(&"metal", source.metallic)
	finish.set_shader_parameter(&"reflectivity", source.metallic_specular)
	finish.set_shader_parameter(&"relief", source.normal_scale)
	finish.set_shader_parameter(&"has_ao", source.ao_enabled)
	return finish
