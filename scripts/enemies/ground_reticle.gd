class_name GroundReticle
extends Node3D

## One fixed impact centre, reserved until this rocket lands.
const TerrainQueryScript := preload("res://scripts/terrain/terrain_query.gd")
const ReticleMaterial := preload("res://assets/materials/vfx/ground_reticle_material.tres")
const ACTIVE_GROUP := &"missile_ground_warnings"
const GROUND_LIFT_M := 0.085
const GRID_STEPS := 6
const MARKER_RADIUS_M := 2.5
const HALF_SIZE_M := MARKER_RADIUS_M + 0.45
const PROJECTOR_HEIGHT_M := 9.0
const MASK_SIZE := 86
const RING_PX := MARKER_RADIUS_M * preload("res://scripts/materials/texel_density.gd").WORLD * 0.5
const DESIGN_RADIUS := 18.0
const WARNING := Color(0.12, 0.91, 1.73)
const IMMINENT := Color(1.35, 0.96, 0.23)

static var _frames: Array[Texture2D] = []

var _life := 0.0
var _duration := 0.0
var _mesh: MeshInstance3D
var _spot: SpotLight3D


static func warmup() -> void:
	if not _frames.is_empty():
		return
	# Keep the original eleven notch positions and timing across volleys.
	for reach in range(13, 2, -1):
		_frames.append(_make_pattern(reach))


static func _make_pattern(reach: int) -> ImageTexture:
	var image := Image.create(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_RGBA8)
	var center := Vector2.ONE * (MASK_SIZE - 1) * 0.5
	var gap := roundf(2.0 + (reach - 3) * 0.3)
	for y in MASK_SIZE:
		for x in MASK_SIZE:
			var p := (Vector2(x, y) - center).abs() * (DESIGN_RADIUS / RING_PX)
			var major := maxf(p.x, p.y)
			var minor := minf(p.x, p.y)
			var ring := maxf(absf(p.length() - DESIGN_RADIUS) - 1.0, gap - minor)
			var arrow := maxf(absf(major - reach - minor) - 1.0, minor - 3.0)
			var edge := minf(ring, minf(arrow, major - 1.0))
			# A faint fringe catches the nearby ridges without filling the disc.
			var value := 1.0 if edge <= 0.0 else 0.24 * (1.0 - smoothstep(0.0, 2.0, edge))
			image.set_pixel(x, y, Color(value, value, value))
	return ImageTexture.create_from_image(image)


func place(world_pos: Vector3, life_sec: float, terrain: TerrainManager = null) -> void:
	top_level = true
	_duration = maxf(life_sec, 0.01)
	_life = _duration
	if (
		terrain and RenderingServer.get_current_rendering_method() == &"forward_plus"
		and get_viewport().positional_shadow_atlas_size > 0
	):
		world_pos.y = terrain.sample_height(world_pos.x, world_pos.z)
		global_transform = Transform3D(Basis.IDENTITY, world_pos)
		_add_projector()
	else:
		# Keep the warning visible on renderers without spot projection.
		global_transform = Transform3D(Basis.IDENTITY, world_pos + Vector3.UP * GROUND_LIFT_M)
		_add_surface(world_pos, terrain)
	add_to_group(ACTIVE_GROUP)
	_update_warning()


func _add_projector() -> void:
	warmup()
	_spot = SpotLight3D.new()
	_spot.name = "ReticleProjector"
	_spot.position.y = PROJECTOR_HEIGHT_M
	_spot.rotation.x = -PI * 0.5
	var half_width := MARKER_RADIUS_M * (0.5 * MASK_SIZE / RING_PX)
	_spot.spot_angle = rad_to_deg(atan(half_width / PROJECTOR_HEIGHT_M))
	_spot.spot_range = 16.0
	_spot.spot_angle_attenuation = 0.007
	_spot.light_cull_mask = TerrainManager.GROUND_LIGHT_MASK
	_spot.light_bake_mode = Light3D.BAKE_DISABLED
	# Forward+ uses the shadow projection matrix for the light texture.
	# No objects need to render into the shadow map for a ground warning.
	_spot.shadow_enabled = true
	_spot.shadow_caster_mask = 0
	add_child(_spot)


func _add_surface(world_pos: Vector3, terrain: TerrainManager) -> void:
	_mesh = MeshInstance3D.new()
	_mesh.name = "ReticleQuad"
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_mesh.mesh = _surface_mesh(world_pos, terrain)
	_mesh.material_override = ReticleMaterial
	add_child(_mesh)
	_mesh.set_instance_shader_parameter(&"radius_m", MARKER_RADIUS_M)


func _physics_process(delta: float) -> void:
	_life -= delta
	if _life <= 0.0:
		queue_free()
		return
	_update_warning()


func _update_warning() -> void:
	var remaining := _life / _duration
	if _mesh:
		_mesh.set_instance_shader_parameter(&"remaining", remaining)
		_mesh.set_instance_shader_parameter(&"seconds_left", _life)
		return
	var closing := smoothstep(0.05, 0.96, 1.0 - remaining)
	var urgent := 1.0 - smoothstep(0.12, 0.34, _life)
	var pattern := _frames[roundi(closing * (_frames.size() - 1))]
	if _spot.light_projector != pattern:
		_spot.light_projector = pattern
	_spot.light_color = WARNING.lerp(IMMINENT, urgent)
	# Offset the spotlight's linear distance attenuation at the raised height.
	_spot.light_energy = 44.0 + 20.0 * closing + 6.0 * urgent


func _surface_mesh(center: Vector3, terrain: TerrainManager) -> ArrayMesh:
	# Sample once at launch. The shader uses local XZ metres for the artwork.
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var stride := GRID_STEPS + 1
	var space := get_world_3d().direct_space_state if not terrain else null
	for row in stride:
		for col in stride:
			var p := (Vector2(col, row) * (2.0 / GRID_STEPS) - Vector2.ONE) * HALF_SIZE_M
			var height := TerrainQueryScript.sample_height(
				terrain, space, center.x + p.x, center.z + p.y, center.y
			)
			var y := height - center.y if is_finite(height) else 0.0
			vertices.append(Vector3(p.x, y, p.y))
			if row < GRID_STEPS and col < GRID_STEPS:
				var i := row * stride + col
				indices.append_array([i, i + 1, i + stride, i + 1, i + stride + 1, i + stride])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return surface
