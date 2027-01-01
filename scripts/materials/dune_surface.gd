extends RefCounted

## One sand palette and grain pattern for all terrain, including the menu.
const BEDROCK := preload("res://assets/materials/fractured_wasteland/icelandic_smooth_cracked_rock_sm2jefdp_color.res")
const BEDROCK_SURFACE := preload("res://assets/materials/fractured_wasteland/icelandic_smooth_cracked_rock_sm2jefdp_surface.res")

var sand: StandardMaterial3D
var material := ShaderMaterial.new()


## Each visit contains stretches of bare sand between weathered dunes.
## Store both ends of each fade in westbound metres. A tile and its shale
## use the same four coordinates, independent of the order they stream in.
class Drifts:
	var columns: Dictionary[int, Vector4] = {}
	var preview := 0

	func add_visit(seed_value: int, start_m: float, end_m: float) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([seed_value, "sand_drifts"])
		var length := end_m - start_m
		var count := maxi(1, roundi(length / rng.randf_range(3400.0, 4800.0)))
		var span := length / count
		# Leave native material at biome joins and more than a tile of
		# weathered ground between consecutive drifts on long visits.
		var margin := minf(ChunkBuilder.CHUNK_SIZE, span * 0.16)
		for i in count:
			var first := start_m + i * span + rng.randf_range(margin, span * 0.27)
			var last := start_m + (i + 1) * span - rng.randf_range(margin, span * 0.27)
			var fade := minf(420.0, (last - first) * rng.randf_range(0.13, 0.21))
			var edges := Vector4(first, first + fade, last - fade, last)
			for col in range(floori(-last / ChunkBuilder.CHUNK_SIZE), ceili(-first / ChunkBuilder.CHUNK_SIZE)):
				columns[col] = edges

	func apply_to(mesh: GeometryInstance3D, column: int) -> void:
		if columns.has(column):
			mesh.set_instance_shader_parameter(&"drift_edges", columns[column])

	# Match dune_drift.gdshaderinc for moving receivers. The wind bend is
	# needed only on the short feathered ends of a drift.
	func cover(pos: Vector2, column: int) -> float:
		if preview != 0:
			return 1.0 if preview == 1 else 0.0
		var edges: Vector4 = columns.get(column, Vector4.ZERO)
		var west := -pos.x
		if west <= edges.x or west >= edges.w:
			return 0.0
		if west >= edges.y and west <= edges.z:
			return 1.0
		var t := minf(west - edges.x, edges.w - west) / (edges.y - edges.x)
		var bend := 0.68 * sin(0.016 * pos.y + 0.003 * west) + 0.28 * sin(0.046 * pos.y - 0.013 * west) \
				+ 0.13 * sin(0.093 * pos.y + 0.056 * west)
		return smoothstep(0.0, 1.0, t + t * (1.0 - t) * bend)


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
