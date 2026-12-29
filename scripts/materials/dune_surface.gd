extends RefCounted

## One sand palette and grain pattern for all terrain, including the menu.
const BEDROCK := preload("res://assets/materials/fractured_wasteland/icelandic_smooth_cracked_rock_sm2jefdp_color.res")
const BEDROCK_SURFACE := preload("res://assets/materials/fractured_wasteland/icelandic_smooth_cracked_rock_sm2jefdp_surface.res")

var sand: StandardMaterial3D
var material := ShaderMaterial.new()


func _init(source: StandardMaterial3D, world_seed: int, bank_weights := false) -> void:
	material.shader = preload("res://shaders/test/dunes.gdshader")
	bind_sand(material, source, world_seed)
	material.set_shader_parameter("bank_weights", bank_weights)
	# The distant mesh still consumes a StandardMaterial3D.
	sand = source.duplicate() as StandardMaterial3D
	sand.albedo_color = material.get_shader_parameter("sand_tint")


## Keep the wind phase tied to the world, even on a second visit with a
## different local layout seed. Never recolor the source resource in place.
static func bind_sand(target: ShaderMaterial, source: StandardMaterial3D, world_seed: int) -> void:
	target.set_shader_parameter("sand", source.albedo_texture)
	target.set_shader_parameter("ripples", source.normal_texture)
	target.set_shader_parameter("occlusion", source.ao_texture)
	target.set_shader_parameter("roughness_map", source.roughness_texture)
	target.set_shader_parameter("sand_tint", SandMaterial.dune_tint(source))
	target.set_shader_parameter("rover_tint", SandMaterial.ROVER_TINT)
	target.set_shader_parameter("sand_scale", source.uv1_scale.x)
	target.set_shader_parameter("normal_strength", source.normal_scale)
	target.set_shader_parameter("bedrock", BEDROCK)
	target.set_shader_parameter("bedrock_surface", BEDROCK_SURFACE)
	target.set_shader_parameter("sand_noise", preload("res://assets/materials/vfx/sand_noise.tres"))
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	target.set_shader_parameter("wind_offset", Vector2(rng.randf(), rng.randf()))
