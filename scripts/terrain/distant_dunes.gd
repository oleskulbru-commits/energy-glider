extends MeshInstance3D

## One visual mesh for the entire horizon. Whole-cell steps keep the same
## triangles under the dunes while the player moves.
const CELL_M := 32.0
const CELLS := 144
const RIM_EXTENSION_M := 1400.0
const DUNE_SHADER := preload("res://shaders/distant_dunes.gdshader")

var _material := ShaderMaterial.new()
var _relays: ShaderMaterial
var _horizon_color := Color.BLACK
var _horizon_haze := Color.TRANSPARENT
var _fog_color := Color.BLACK
var _fog_density := -1.0
var _dust_sun := Vector4.ZERO
var _dust_sky: ShaderMaterial
var _dust_flow := Vector3.ZERO
var _terraform := false


func _init(world_seed: int, sand: BaseMaterial3D, relays: ShaderMaterial = null) -> void:
	name = "DistantDunes"
	_relays = relays
	layers |= TerrainManager.GROUND_LIGHT_MASK
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var grid := PlaneMesh.new()
	grid.size = Vector2.ONE * CELL_M * CELLS
	grid.subdivide_width = CELLS - 1
	grid.subdivide_depth = CELLS - 1
	mesh = grid
	# The renderer only sees the flat grid before the vertex shader runs.
	custom_aabb = grid.get_aabb().grow(RIM_EXTENSION_M)

	var noise := FastNoiseLite.new()
	noise.seed = world_seed
	noise.frequency = 0.025
	noise.fractal_octaves = 3
	var relief := NoiseTexture2D.new()
	relief.noise = noise
	relief.seamless = true
	relief.generate_mipmaps = false
	_material.shader = DUNE_SHADER
	_material.set_shader_parameter("rim_extension", RIM_EXTENSION_M)
	_material.set_shader_parameter("relief", relief)
	_material.set_shader_parameter("sand_noise", preload("res://assets/materials/vfx/sand_noise.tres"))
	_material.set_shader_parameter("sand_tint", sand.albedo_color)
	_material.set_shader_parameter("sand_texture", sand.albedo_texture)
	material_override = _material


func follow(target: Vector3) -> void:
	var center := Vector3(snappedf(target.x, CELL_M), 0.0, snappedf(target.z, CELL_M))
	if global_position != center:
		global_position = center
	_sync_atmosphere()


func set_dust_flow(flow: Vector3) -> void:
	# WindStreaks integrates the wind once for the whole desert, including
	# the title's independent World3D. Keep the sky on that same displacement.
	_dust_flow = flow
	_material.set_shader_parameter(&"dust_flow", flow)
	if _dust_sky != null:
		_dust_sky.set_shader_parameter(&"dust_flow", flow)


## Both mountain ranges sample the same air as the distant sand, including
## when a new strip comes into view while the clock is stopped.
func sync_mountain(stone: ShaderMaterial) -> void:
	if not stone or _fog_density < 0.0:
		return
	var fog := Color(_fog_color, _fog_density)
	if stone.get_shader_parameter(&"mountain_fog") != fog:
		stone.set_shader_parameter(&"mountain_fog", fog)
	if stone.get_shader_parameter(&"horizon_color") != _horizon_color:
		stone.set_shader_parameter(&"horizon_color", _horizon_color)
	if stone.get_shader_parameter(&"horizon_haze") != _horizon_haze:
		stone.set_shader_parameter(&"horizon_haze", _horizon_haze)
	if stone.get_shader_parameter(&"dust_sun") != _dust_sun:
		stone.set_shader_parameter(&"dust_sun", _dust_sun)
	if stone.get_shader_parameter(&"terraform") != _terraform:
		stone.set_shader_parameter(&"terraform", _terraform)


func _sync_atmosphere() -> void:
	var env := get_world_3d().environment
	if env == null or env.sky == null:
		return
	var sky := env.sky.sky_material
	var dust_sky := DayNightCycle.dust_sky(env)
	if dust_sky != _dust_sky:
		_dust_sky = dust_sky
		_terraform = dust_sky != null and dust_sky.shader == DayNightCycle.TERRAFORM_SHADER
		_material.set_shader_parameter(&"terraform", _terraform)
		# A preset switch can happen while WindStreaks is paused.
		if dust_sky != null:
			dust_sky.set_shader_parameter(&"dust_flow", _dust_flow)
	var horizon: Color
	var haze := Color.TRANSPARENT
	if sky is ShaderMaterial:
		var tint = sky.get_shader_parameter("horizon_color")
		if not tint is Color:
			return
		horizon = tint
		# The biome veil is applied to the visible sky after solar scattering.
		# It can change independently of the clock, including during a crossing.
		var veil = sky.get_shader_parameter(&"horizon_haze")
		if veil is Color and veil.a > 0.0:
			haze = veil
			haze.a *= 1.0 - float(sky.get_shader_parameter(&"local_night"))
	elif sky is ProceduralSkyMaterial:
		horizon = sky.sky_horizon_color
	else:
		return
	if haze != _horizon_haze:
		_horizon_haze = haze
		_material.set_shader_parameter(&"horizon_haze", haze)
	var density := env.fog_density if env.fog_enabled else 0.0
	var sun := DayNightCycle.dust_sun(env)
	if sun != _dust_sun:
		_dust_sun = sun
		_material.set_shader_parameter(&"dust_sun", sun)
		if _relays != null:
			_relays.set_shader_parameter(&"dust_sun", sun)
	var fog := env.fog_light_color.lerp(horizon, env.fog_aerial_perspective)
	# Match the sky's linear blend before passing the result back as a Color.
	if env.fog_enabled:
		horizon = horizon.srgb_to_linear().lerp(
			env.fog_light_color.srgb_to_linear(), env.fog_sky_affect
		).linear_to_srgb()
	if fog == _fog_color and density == _fog_density and horizon == _horizon_color:
		return
	_fog_color = fog
	_fog_density = density
	_horizon_color = horizon
	_material.set_shader_parameter("fog_color", fog)
	_material.set_shader_parameter("fog_density", density)
	_material.set_shader_parameter("horizon_color", horizon)
	if _relays != null:
		_relays.set_shader_parameter(&"fog_density", density)
		_relays.set_shader_parameter(&"horizon_color", horizon)
