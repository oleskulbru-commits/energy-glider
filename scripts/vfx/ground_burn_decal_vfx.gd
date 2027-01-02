class_name GroundBurnDecalVfx
extends Node3D

## Terrain-conforming scorch mesh spawned for near-ground explosions.

const SceneUtilScript := preload("res://scripts/util/scene_util.gd")
const TerrainQueryScript := preload("res://scripts/terrain/terrain_query.gd")
const BurnShader := preload("res://assets/vfx/shaders/ground_burn_decal.gdshader")
const DefaultAlbedoPath := "res://assets/vfx/effect_textures/decals/burnt_ground_albedo.png"
const GROUND_LIFT_M := 0.03
# A secondary chain blast leaves a 1.54 m mark. Seven vertices across
# keep the terrain samples within 27 cm, even closer than a large drone
# scorch. Both sizes use the same world-space texture density.
const SMALL_MARK_M := 1.6

class BurnGrid:
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()

	func _init(side: int) -> void:
		for j in side:
			for i in side:
				uv.append(Vector2(i, j) / float(side - 1))
				if i == side - 1 or j == side - 1:
					continue
				var a := j * side + i
				var b := a + side
				indices.append_array(PackedInt32Array([a, a + 1, b + 1, a, b + 1, b]))

	func mesh(vertices: PackedVector3Array) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = indices
		var result := ArrayMesh.new()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return result


static var _large := BurnGrid.new(16)
static var _small := BurnGrid.new(7)

var _mesh: MeshInstance3D
var _material: ShaderMaterial
var _terrain: TerrainManager
var _grid: BurnGrid
var _diameter: float
var _vertices := PackedVector3Array()
var _next_vertex := 0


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
	fx.configure(world_pos, preset, scale_mult, terrain, budget)
	return fx


func configure(
	world_pos: Vector3,
	preset: AerialExplosionPreset,
	scale_mult: float,
	terrain: TerrainManager,
	budget: DebrisBudget = null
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

	_diameter = preset.world_scale * maxf(scale_mult, 0.01) * preset.ground_burn_size_mult
	_material.set_shader_parameter(&"diameter_m", _diameter)
	var space := get_world_3d().direct_space_state if terrain == null else null
	var surface := TerrainQueryScript.sample_surface(
		terrain,
		space,
		world_pos.x,
		world_pos.z,
		world_pos.y + 2.0
	)
	var conforming := not surface.is_empty() and terrain != null
	_place_on_surface(surface, world_pos, conforming)
	if conforming:
		# Keep the mesh empty until all vertices conform. Lifetime and fading
		# start at impact even if several marks share the sampling budget.
		_terrain = terrain
		_grid = _small if _diameter <= SMALL_MARK_M else _large
		_vertices.resize(_grid.uv.size())
		if budget:
			budget.queue_scorch_mesh(self)
		else:
			build_surface_batch.call_deferred(_vertices.size())
	else:
		_mesh.mesh = _build_flat_quad()
		_mesh.scale = Vector3(_diameter, _diameter, 1.0)
	_begin_lifetime(preset.ground_burn_lifetime_sec, preset.ground_burn_fade_sec)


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


static func warmup_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	for uv in _large.uv:
		vertices.append(Vector3(uv.x - 0.5, 0.5 - uv.y, 0.0))
	return _large.mesh(vertices)


## Return true when the mark is complete or retired. Terrain may use live
## physics rays, so sample on the main thread even on a render-only frame.
func build_surface_batch(count: int) -> bool:
	if is_queued_for_deletion():
		return true
	if not is_instance_valid(_terrain) or _terrain.is_queued_for_deletion():
		queue_free()
		return true
	var center := global_position
	var basis := global_basis
	var inverse := global_transform.affine_inverse()
	var end := mini(_next_vertex + count, _vertices.size())
	for i in range(_next_vertex, end):
		var offset := (_grid.uv[i] - Vector2(0.5, 0.5)) * _diameter
		var point := center + basis.x * offset.x + basis.z * offset.y
		var height := _terrain.sample_height(point.x, point.z)
		point.y = center.y if is_nan(height) else height
		_vertices[i] = inverse * (point + basis.y * GROUND_LIFT_M)
	_next_vertex = end
	if end < _vertices.size():
		return false
	_mesh.mesh = _grid.mesh(_vertices)
	_vertices.clear()
	_terrain = null
	return true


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
