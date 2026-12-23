extends MeshInstance3D

## One visual mesh for the entire horizon. Whole-cell steps keep the same
## triangles under the dunes while the player moves.
const CELL_M := 32.0
const CELLS := 144
const RIM_EXTENSION_M := 1400.0
const DUNE_SHADER := preload("res://shaders/distant_dunes.gdshader")

var _material := ShaderMaterial.new()
var _horizon_color := Color.BLACK
var _fog_color := Color.BLACK
var _fog_density := -1.0


func _init(world_seed: int, sand: BaseMaterial3D) -> void:
	name = "DistantDunes"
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


func _sync_atmosphere() -> void:
	var env := get_world_3d().environment
	if env == null or env.sky == null:
		return
	var sky := env.sky.sky_material
	var horizon: Color
	if sky is ShaderMaterial:
		var tint = sky.get_shader_parameter("horizon_color")
		if not tint is Color:
			return
		horizon = tint
	elif sky is ProceduralSkyMaterial:
		horizon = sky.sky_horizon_color
	else:
		return
	var density := env.fog_density if env.fog_enabled else 0.0
	var fog := env.fog_light_color.lerp(horizon, env.fog_aerial_perspective)
	# The sky blends in linear light. The shader's FOG output takes sRGB.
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
