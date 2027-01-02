extends SubViewport

## One small planar reflection for every pool. Keep the terrain, particles,
## secondary lights and post-processing out of this viewport's world.
const Basin := preload("res://scripts/test/salt_flats_terrain.gd")
const Field := Basin.Field
const EnemyLight := preload("res://scripts/world/terrain_enemy_light.gd")
const SWARM_SHADER := preload("res://shaders/test/brine_swarm.gdshader")
const RESOLUTION := Vector2i(960, 540)
const ENEMY_LIMIT := 24
const ENEMY_RANGE := 108.0
const ENEMY_SCAN_SEC := 0.10
const SUN_SAMPLE_INTERVAL := 0.12
const SUN_RANGE := 2450.0 # Outer cutoff of the distant canyon headlands.
const SUN_RADIUS := 0.011 # Angular radius of the Martian solar disc.
var _eye := Camera3D.new()
var _light := DirectionalLight3D.new()
var _sun: DirectionalLight3D
var _terrain: Basin
var _glider: GliderPlayer
var _models: Dictionary[MeshInstance3D, MeshInstance3D] = {}
var _enemies: Dictionary[SwarmPill, Array] = {}
var _shells: Dictionary[Texture2D, ShaderMaterial] = {}
var _enemy_timer := 0.0
var _scan_pose := Transform3D.IDENTITY
var _surface: ShaderMaterial
var _source: Viewport
var _source_sky: ShaderMaterial
var _mirror_sky: ShaderMaterial
var _sky_parameters: Array[StringName] = []
var _sun_timer := 0.0
var _sun_target := 1.0
var _sun_visibility := 1.0
var _last_eye := Vector3.INF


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
	add_child(_eye)
	_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_light.shadow_enabled = false
	add_child(_light)
	if not glider:
		return # Free camera in the terraforming workshop.

	# Only the solid skin belongs in the mirror. The sockets also contain
	# billboards for exhaust and lights that would flare below the board.
	var model := glider.get_node("Visual/GliderSkin/Model/GliderRoot")
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if part.mesh and part.mesh.resource_path.begins_with("res://resources/meshes/glider_skin/"):
			_add_model(part)
	for tower in towers:
		# Use the silhouette at every distance, independent of the main camera's LOD.
		var visual := tower.get_node("OutpostVisual") as UpgradeTower.OutpostVisual
		var hull := visual.get_node("Horizon") as MeshInstance3D
		var radar := visual.get_node("Radar") as Node3D
		var dish := radar.get_node("Silhouette") as MeshInstance3D
		_add_model(hull)
		_add_model(dish)
		# Instance parameters aren't shared with the mirrored meshes. The
		# first snap can happen either before or after the mirror is built.
		visual.ground_light_changed.connect(_sync_ground.bind(_models[hull], _models[dish]))
		_sync_ground(visual.ground_light, _models[hull], _models[dish])
		# The tower type can be assigned after building the reflection.
		radar.visibility_changed.connect(_sync_relay.bind(radar, _models[hull]))
		_sync_relay(radar, _models[hull])


func _sync_ground(light: Vector4, hull: MeshInstance3D, dish: MeshInstance3D) -> void:
	hull.set_instance_shader_parameter(&"tower_ground", light)
	dish.set_instance_shader_parameter(&"tower_ground", light)


func _sync_relay(radar: Node3D, hull: MeshInstance3D) -> void:
	hull.set_instance_shader_parameter(&"bonus_relay", radar.visible)


func _add_model(source: MeshInstance3D) -> MeshInstance3D:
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
	return mirror


func _shell_material(source: MeshInstance3D) -> Material:
	# The daylight sampler can already have replaced the original finish.
	# Both use the same albedo, so one mirror material per species suffices.
	var finish := source.get_active_material(0)
	var texture: Texture2D
	if finish is StandardMaterial3D:
		texture = finish.albedo_texture
	elif finish is ShaderMaterial and finish.shader == EnemyLight.FINISH:
		texture = finish.get_shader_parameter(&"base_map")
	if not texture:
		return finish
	if not _shells.has(texture):
		var shell := ShaderMaterial.new()
		shell.shader = SWARM_SHADER
		shell.set_shader_parameter(&"base_map", texture)
		_shells[texture] = shell
	return _shells[texture]


func _add_enemy(unit: SwarmPill) -> void:
	# Mirror only solid bodies. The drone skin already tracks its articulated
	# weapon separately from exhaust cards, targeting flares and projectiles.
	var parts: Array[MeshInstance3D] = []
	if unit is CombatDrone and unit._skin_vfx:
		for mesh in [unit._skin_vfx._hull, unit._skin_vfx._weapon]:
			if mesh:
				parts.append(mesh)
	else:
		var body := unit.get_node_or_null(EnemyLight.LEAPER if unit is LeaperPill else EnemyLight.CRAWLER)
		if not body:
			body = unit.get_node_or_null("Cube" if unit is CombatDrone else "Pill")
		if body is MeshInstance3D and body.mesh:
			parts.append(body)
	if parts.is_empty():
		return
	for source in parts:
		var mirror := _add_model(source)
		if source.skin:
			mirror.material_override = _shell_material(source)
		mirror.lod_bias = 0.5
		mirror.visibility_range_end = ENEMY_RANGE
		mirror.visibility_range_end_margin = 36.0
		mirror.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	_enemies[unit] = parts
	unit.tree_exiting.connect(_remove_enemy.bind(unit))


func _remove_enemy(unit: SwarmPill) -> void:
	unit.tree_exiting.disconnect(_remove_enemy.bind(unit))
	for source: MeshInstance3D in _enemies[unit]:
		var mirror := _models[source]
		mirror.hide()
		mirror.queue_free()
		_models.erase(source)
	_enemies.erase(unit)


func _select_enemies(tangent: float, aspect: float) -> void:
	# Cull from the reflected camera, not the rider. Even a drone just above
	# the screen can still be visible on the water. Allow room for wings and legs.
	var terrain := _glider.get_terrain_manager()
	var view := _scan_pose.inverse()
	var distances: Dictionary[SwarmPill, float] = {}
	for actor in get_tree().get_nodes_in_group(&"swarm_pill"):
		var unit := actor as SwarmPill
		if not unit or unit._terrain != terrain or unit.is_queued_for_deletion() or not unit.is_visible_in_tree():
			continue
		var p := view * unit.global_position
		var distance_sq := p.length_squared()
		if distance_sq > ENEMY_RANGE * ENEMY_RANGE or p.z > 4.0:
			continue
		if absf(p.x) > 4.0 - p.z * tangent * aspect or absf(p.y) > 4.0 - p.z * tangent:
			continue
		# Slight preference for current silhouettes so neighbours don't trade slots every tick.
		distances[unit] = distance_sq * (0.88 if _enemies.has(unit) else 1.0)
	if distances.size() > ENEMY_LIMIT:
		var ranked := distances.keys()
		ranked.sort_custom(func(a, b): return distances[a] < distances[b])
		for i in range(ENEMY_LIMIT, ranked.size()):
			distances.erase(ranked[i])
	for unit in _enemies.keys():
		if not distances.has(unit):
			_remove_enemy(unit)
	for unit in distances:
		if not _enemies.has(unit):
			_add_enemy(unit)


func _sync_enemies(delta: float, tangent: float, aspect: float, level: float) -> void:
	_enemy_timer -= delta
	var pose := _eye.global_transform
	if _enemy_timer <= 0.0 or pose.origin.distance_squared_to(_scan_pose.origin) > 12.0 * 12.0 \
			or pose.basis.z.dot(_scan_pose.basis.z) < 0.96:
		_enemy_timer = ENEMY_SCAN_SEC
		_scan_pose = pose
		_select_enemies(tangent, aspect)
	for shell in _shells.values():
		shell.set_shader_parameter(&"brine_level", level)
	# Transforms and bone palettes follow the originals every frame. The
	# per-instance ground bounce and moving gun parts don't come with the mesh.
	for unit in _enemies:
		for source: MeshInstance3D in _enemies[unit]:
			var mirror := _models[source]
			var bounce: Variant = source.get_instance_shader_parameter(&"sandstone_bounce")
			if mirror.get_instance_shader_parameter(&"sandstone_bounce") != bounce:
				mirror.set_instance_shader_parameter(&"sandstone_bounce", bounce)
			if unit is CombatDrone:
				var finish := source.get_surface_override_material(0)
				if mirror.get_surface_override_material(0) != finish:
					mirror.set_surface_override_material(0, finish)
				mirror.set_instance_shader_parameter(&"mechanism", source.get_instance_shader_parameter(&"mechanism"))


func _ready() -> void:
	_surface.set_shader_parameter(&"brine_sky", get_texture())


func _sync_sky(sky: Sky) -> void:
	var source := sky.sky_material as ShaderMaterial
	if not source or not source.shader:
		_source_sky = null
		_eye.environment.sky = sky
		return
	if source != _source_sky or source.shader != _mirror_sky.shader:
		# Each preset has its own weather inputs. Share the shader and
		# textures, but keep sky visibility local to the reflection.
		_source_sky = source
		_last_eye = Vector3.INF
		_mirror_sky = ShaderMaterial.new()
		_mirror_sky.shader = source.shader
		_mirror_sky.set_shader_parameter(&"show_stars", false)
		_sky_parameters.clear()
		for parameter in source.shader.get_shader_uniform_list():
			# cloud_view corrects TAA for the main camera's projection only.
			if parameter.name not in [&"show_stars", &"cloud_view", &"sun_visibility"]:
				_sky_parameters.append(parameter.name)
		var reflected := Sky.new()
		reflected.radiance_size = Sky.RADIANCE_SIZE_32
		reflected.sky_material = _mirror_sky
		_eye.environment.sky = reflected
	for key in _sky_parameters:
		var value: Variant = source.get_shader_parameter(key)
		if value != _mirror_sky.get_shader_parameter(key):
			_mirror_sky.set_shader_parameter(key, value)


## Look along the reflected sun ray, including terrain across the next biome
## boundary. Only the part beyond the water plane can cast a shadow on it.
static func _visible_sun(terrain: TerrainManager, eye: Vector3, level: float, sun: Vector3) -> float:
	if sun.y <= 0.0:
		return 0.0
	var heading := Vector2(sun.x, sun.z)
	if heading.is_zero_approx():
		return 1.0
	var slope := sun.y / heading.length()
	heading = heading.normalized()
	var distance := maxf(8.0, (level - eye.y) / slope)
	var clearance := SUN_RADIUS
	while distance < SUN_RANGE:
		var height := terrain.sample_height(eye.x + heading.x * distance, eye.z + heading.y * distance)
		# Ignore the centimetres of relief in the reflective crust itself.
		if height > level + 0.5:
			clearance = minf(clearance, slope - (height - eye.y) / distance)
			if clearance <= -SUN_RADIUS:
				return 0.0
		distance += clampf(distance * 0.08, 10.0, 48.0)
	return smoothstep(-SUN_RADIUS, SUN_RADIUS, clearance)


func _sync_sun(eye: Vector3, level: float, delta: float) -> void:
	if not _source_sky:
		return
	var reset := eye.distance_squared_to(_last_eye) > 32.0 * 32.0
	_sun_timer -= delta
	if reset or _sun_timer <= 0.0:
		_sun_timer = SUN_SAMPLE_INTERVAL
		_last_eye = eye
		var terrain := _glider.get_terrain_manager() if _glider else _terrain
		var sun: Variant = _source_sky.get_shader_parameter(&"sun_direction")
		_sun_target = _visible_sun(terrain, eye, level, sun) if terrain and sun is Vector3 else 1.0
	if not reset and _sun_visibility == _sun_target:
		return
	# Soften the crossing of a sharp ridge, but never carry a shadow across a teleport.
	_sun_visibility = _sun_target if reset else move_toward(_sun_visibility, _sun_target, delta / SUN_SAMPLE_INTERVAL)
	_mirror_sky.set_shader_parameter(&"sun_visibility", _sun_visibility)


func _sync_models(env: Environment) -> void:
	_light.global_basis = _sun.global_basis
	_light.light_color = _sun.light_color
	_light.light_energy = _sun.light_energy
	var lighting := _eye.environment
	lighting.ambient_light_color = env.fog_light_color.lerp(Color.WHITE, 0.32)
	lighting.ambient_light_energy = 0.42
	lighting.fog_enabled = env.fog_enabled
	lighting.fog_light_color = env.fog_light_color
	lighting.fog_light_energy = env.fog_light_energy
	lighting.fog_density = env.fog_density
	lighting.fog_aerial_perspective = env.fog_aerial_perspective
	lighting.fog_sun_scatter = env.fog_sun_scatter
	lighting.fog_sky_affect = env.fog_sky_affect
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


func _process(delta: float) -> void:
	var camera := _source.get_camera_3d()
	var env := _source.find_world_3d().environment
	var active := camera != null and env != null and env.sky != null
	if active:
		active = _terrain.reflection_active(camera.global_position - _terrain.global_position)
	render_target_update_mode = UPDATE_ALWAYS if active else UPDATE_DISABLED
	_surface.set_shader_parameter(&"sky_ready", active)
	for pond in _terrain.ponds:
		pond.set_shader_parameter(&"sky_ready", active)
	if not active:
		_last_eye = Vector3.INF
		if not _enemies.is_empty():
			for unit in _enemies.keys():
				_remove_enemy(unit)
		_enemy_timer = 0.0
		return
	_sync_sky(env.sky)
	# A few centimetres of bed relief are visible under the board. Keep the
	# mirror on the salt when the glider jumps or climbs a steel ramp.
	var board := _glider.get_global_transform_interpolated().origin if _glider else camera.global_position
	var level := minf(Field.FLOOR_M, _terrain.sample_height(board.x - _terrain.global_position.x, board.z))
	var pose := camera.get_camera_transform()
	pose.origin.y = 2.0 * level - pose.origin.y
	_sync_sun(pose.origin, level, delta)
	# Invert the vertical axis twice to preserve handedness. Project the
	# snapped world-space rays into this view in the terrain shader.
	pose.basis = pose.basis.scaled(Vector3(1, -1, 1))
	pose.basis.y = -pose.basis.y
	_eye.global_transform = pose
	var projection := camera.get_camera_projection()
	var aspect := float(size.x) / size.y
	var tangent := maxf(1.0 / projection.y.y, 1.0 / (aspect * projection.x.x)) * 1.04
	_eye.fov = rad_to_deg(2.0 * atan(tangent))
	if _glider:
		_sync_enemies(delta, tangent, aspect, level)
	_sync_models(env)
	var axes := pose.basis.transposed().scaled(Vector3(0.5 / (aspect * tangent), -0.5 / tangent, -1.0))
	_surface.set_shader_parameter(&"sky_view", axes)
	for pond in _terrain.ponds:
		pond.set_shader_parameter(&"brine_sky", get_texture())
		pond.set_shader_parameter(&"sky_view", axes)
		pond.set_shader_parameter(&"brine_wind", _surface.get_shader_parameter(&"brine_wind"))

