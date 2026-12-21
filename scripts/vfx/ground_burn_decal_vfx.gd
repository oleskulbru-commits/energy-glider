class_name GroundBurnDecalVfx
extends Node3D

## Terrain-conforming scorch mesh spawned for near-ground explosions.

const SceneUtilScript := preload("res://scripts/util/scene_util.gd")
const TerrainQueryScript := preload("res://scripts/terrain/terrain_query.gd")
const BurnShader := preload("res://assets/vfx/shaders/ground_burn_decal.gdshader")
const DefaultAlbedoPath := "res://assets/vfx/effect_textures/decals/burnt_ground_albedo.png"
const GROUND_LIFT_M := 0.03
const GRID_SEGMENTS := 16

var _mesh: MeshInstance3D
var _material: ShaderMaterial


static func spawn_from_preset(
	tree: SceneTree,
	world_pos: Vector3,
	preset: AerialExplosionPreset,
	scale_mult: float = 1.0,
	terrain: TerrainManager = null
) -> GroundBurnDecalVfx:
	if tree == null or preset == null:
		return null
	var parent := SceneUtilScript.world_parent(tree)
	if parent == null:
		return null
	var fx := GroundBurnDecalVfx.new()
	fx.name = "GroundBurnDecal"
	parent.add_child(fx)
	var budget := DebrisBudget.find_in_tree(tree)
	if budget != null:
		budget.register_scorch(fx)
	fx.configure(world_pos, preset, scale_mult, terrain, tree)
	return fx


func configure(
	world_pos: Vector3,
	preset: AerialExplosionPreset,
	scale_mult: float,
	terrain: TerrainManager,
	tree: SceneTree
) -> void:
	_mesh = MeshInstance3D.new()
	_mesh.name = "GroundBurnMesh"
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var albedo := preset.ground_burn_albedo
	if albedo == null:
		albedo = load(DefaultAlbedoPath) as Texture2D
	_material = ShaderMaterial.new()
	_material.shader = BurnShader
	_material.set_shader_parameter("albedo_tex", albedo)
	_material.set_shader_parameter("alpha_scale", preset.ground_burn_opacity)
	_material.set_shader_parameter(
		"color_tint",
		Vector3(preset.ground_burn_tint.r, preset.ground_burn_tint.g, preset.ground_burn_tint.b)
	)
	_mesh.material_override = _material
	add_child(_mesh)

	var diameter := preset.world_scale * maxf(scale_mult, 0.01) * preset.ground_burn_size_mult
	var space := _space_from_tree(tree)
	var surface := TerrainQueryScript.sample_surface(
		terrain,
		space,
		world_pos.x,
		world_pos.z,
		world_pos.y + 2.0
	)
	var conforming := not surface.is_empty() and terrain != null
	_place_on_surface(surface, world_pos, conforming)
	_mesh.mesh = _build_flat_quad()
	_mesh.scale = Vector3(diameter, diameter, 1.0)
	if conforming:
		call_deferred(
			"_finish_conforming_mesh",
			surface,
			world_pos,
			diameter,
			terrain,
			space,
			preset.ground_burn_lifetime_sec,
			preset.ground_burn_fade_sec
		)
	else:
		_begin_lifetime(preset.ground_burn_lifetime_sec, preset.ground_burn_fade_sec)


func _finish_conforming_mesh(
	surface: Dictionary,
	world_pos: Vector3,
	diameter: float,
	terrain: TerrainManager,
	space: PhysicsDirectSpaceState3D,
	lifetime_sec: float,
	fade_sec: float
) -> void:
	if is_queued_for_deletion() or _mesh == null:
		return
	if not is_instance_valid(terrain):
		queue_free()
		return
	_mesh.mesh = _build_conforming_mesh(surface, world_pos, diameter, terrain, space)
	_mesh.scale = Vector3.ONE
	_begin_lifetime(lifetime_sec, fade_sec)


func _space_from_tree(tree: SceneTree) -> PhysicsDirectSpaceState3D:
	if tree == null or tree.root == null:
		return null
	var world := tree.root.get_world_3d()
	if world == null:
		return null
	return world.direct_space_state


func _place_on_surface(surface: Dictionary, world_pos: Vector3, conforming: bool) -> void:
	if surface.is_empty():
		global_position = Vector3(world_pos.x, world_pos.y + GROUND_LIFT_M, world_pos.z)
		global_basis = Basis.from_euler(Vector3(-PI * 0.5, 0.0, 0.0))
		return
	var normal: Vector3 = surface.normal
	var center: Vector3 = surface.position
	if conforming:
		global_position = center
		global_basis = TerrainQueryScript.basis_from_up(normal)
	else:
		global_position = center + normal * GROUND_LIFT_M
		global_basis = TerrainQueryScript.basis_from_up(normal) * Basis.from_euler(Vector3(-PI * 0.5, 0.0, 0.0))


func _build_conforming_mesh(
	surface: Dictionary,
	world_pos: Vector3,
	diameter: float,
	terrain: TerrainManager,
	space: PhysicsDirectSpaceState3D
) -> ArrayMesh:
	var center: Vector3 = surface.position
	var basis := TerrainQueryScript.basis_from_up(surface.normal)
	# A 16 x 16 grid has 256 unique samples shared by 450 triangles.
	var inverse := global_transform.affine_inverse()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in GRID_SEGMENTS:
		for i in GRID_SEGMENTS:
			var uv := Vector2(i, j) / float(GRID_SEGMENTS - 1)
			var offset := basis.x * ((uv.x - 0.5) * diameter) + basis.z * ((uv.y - 0.5) * diameter)
			var point := center + offset
			var height := TerrainQueryScript.sample_height(terrain, space, point.x, point.z, world_pos.y + 2.0)
			point.y = center.y if is_nan(height) else height
			st.set_uv(uv)
			st.add_vertex(inverse * (point + basis.y * GROUND_LIFT_M))
	for j in GRID_SEGMENTS - 1:
		for i in GRID_SEGMENTS - 1:
			var corner := j * GRID_SEGMENTS + i
			st.add_index(corner)
			st.add_index(corner + 1)
			st.add_index(corner + GRID_SEGMENTS + 1)
			st.add_index(corner)
			st.add_index(corner + GRID_SEGMENTS + 1)
			st.add_index(corner + GRID_SEGMENTS)
	st.generate_normals()
	return st.commit()


func _build_flat_quad() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	return quad


func _begin_lifetime(lifetime_sec: float, fade_sec: float) -> void:
	# A node-bound tween is cancelled when the oldest scorch is retired.
	var tween := create_tween()
	tween.tween_interval(maxf(lifetime_sec - fade_sec, 0.0))
	var start_alpha: float = _material.get_shader_parameter("alpha_scale")
	tween.tween_method(_set_opacity, start_alpha, 0.0, maxf(fade_sec, 0.01))
	tween.tween_callback(queue_free)


func _set_opacity(value: float) -> void:
	_material.set_shader_parameter("alpha_scale", value)
