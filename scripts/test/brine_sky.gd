extends SubViewport

## One small planar reflection for every pool. Keep the terrain, particles,
## secondary lights and post-processing out of this viewport's world.
const Basin := preload("res://scripts/test/salt_flats_terrain.gd")
const Field := Basin.Field
const RESOLUTION := Vector2i(960, 540)
var _eye := Camera3D.new()
var _light := DirectionalLight3D.new()
var _sun: DirectionalLight3D
var _terrain: Basin
var _glider: GliderPlayer
var _models: Dictionary[MeshInstance3D, MeshInstance3D] = {}
var _surface: ShaderMaterial
var _source: Viewport


func _init(terrain: Basin, glider: GliderPlayer, towers: Array[UpgradeTower], sun: DirectionalLight3D) -> void:
	name = "BrineSky"
	_terrain = terrain
	_glider = glider
	_sun = sun
	_source = terrain.get_viewport()
	_surface = terrain._surface
	process_priority = 200 # Follow the final camera pose, including look-around.
	world_3d = World3D.new()
	size = RESOLUTION
	use_hdr_2d = true
	gui_disable_input = true
	render_target_update_mode = UPDATE_DISABLED
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_eye.environment = Environment.new()
	_eye.environment.background_mode = Environment.BG_SKY
	_eye.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_eye.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_eye.environment.fog_sky_affect = 0.0
	add_child(_eye)
	_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_light.shadow_enabled = false
	add_child(_light)

	# Only the solid skin belongs in the mirror. The sockets also contain
	# billboards for exhaust and lights that would flare below the board.
	var model := glider.get_node("Visual/GliderSkin/Model/GliderRoot")
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if part.mesh and part.mesh.resource_path.begins_with("res://resources/meshes/glider_skin/"):
			_add_model(part)
	for tower in towers:
		# Use the silhouette at every distance, independent of the main camera's LOD.
		_add_model(tower.get_node("OutpostVisual/Horizon"))
		_add_model(tower.get_node("OutpostVisual/Radar/Silhouette"))


func _add_model(source: MeshInstance3D) -> void:
	var mirror := MeshInstance3D.new()
	mirror.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mirror.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mirror.mesh = source.mesh
	mirror.material_override = source.material_override
	for i in source.mesh.get_surface_count():
		mirror.set_surface_override_material(i, source.get_surface_override_material(i))
	# Reuse the live bone palette, including Eve's IK and the sail deployment.
	if source.skin:
		mirror.skin = source.skin
		mirror.skeleton = source.get_node(source.skeleton).get_path()
	add_child(mirror)
	_models[source] = mirror


func _ready() -> void:
	_surface.set_shader_parameter(&"brine_sky", get_texture())


func _sync_models(env: Environment) -> void:
	_light.global_basis = _sun.global_basis
	_light.light_color = _sun.light_color
	_light.light_energy = _sun.light_energy
	var lighting := _eye.environment
	lighting.ambient_light_color = env.fog_light_color.lerp(Color.WHITE, 0.32)
	lighting.ambient_light_energy = 0.42
	lighting.fog_enabled = env.fog_enabled
	lighting.fog_light_color = env.fog_light_color
	lighting.fog_density = env.fog_density
	for source: MeshInstance3D in _models:
		var mirror := _models[source]
		mirror.visible = source.is_visible_in_tree()
		if mirror.visible:
			# The solar film switches to its flexible mesh when fully open.
			if mirror.mesh != source.mesh:
				mirror.mesh = source.mesh
				for i in source.mesh.get_surface_count():
					mirror.set_surface_override_material(i, source.get_surface_override_material(i))
			mirror.global_transform = source.get_global_transform_interpolated()


func _process(_delta: float) -> void:
	var camera := _source.get_camera_3d()
	var env := _source.find_world_3d().environment
	var active := camera != null and env != null and env.sky != null
	if active:
		active = _terrain.reflection_active(camera.global_position - _terrain.global_position)
	render_target_update_mode = UPDATE_ALWAYS if active else UPDATE_DISABLED
	_surface.set_shader_parameter(&"sky_ready", active)
	if not active:
		return
	if _eye.environment.sky != env.sky:
		_eye.environment.sky = env.sky
	_sync_models(env)
	# A few centimetres of bed relief are visible under the board. Keep the
	# mirror on the salt when the glider jumps or climbs a steel ramp.
	var board := _glider.get_global_transform_interpolated().origin
	var level := minf(Field.FLOOR_M, _terrain.sample_height(board.x - _terrain.global_position.x, board.z))
	var pose := camera.get_camera_transform()
	pose.origin.y = 2.0 * level - pose.origin.y
	# Invert the vertical axis twice to preserve handedness. Project the
	# snapped world-space rays into this view in the terrain shader.
	pose.basis = pose.basis.scaled(Vector3(1, -1, 1))
	pose.basis.y = -pose.basis.y
	_eye.global_transform = pose
	var projection := camera.get_camera_projection()
	var aspect := float(size.x) / size.y
	var tangent := maxf(1.0 / projection.y.y, 1.0 / (aspect * projection.x.x)) * 1.04
	_eye.fov = rad_to_deg(2.0 * atan(tangent))
	var axes := pose.basis.transposed().scaled(Vector3(0.5 / (aspect * tangent), -0.5 / tangent, -1.0))
	_surface.set_shader_parameter(&"sky_view", axes)

