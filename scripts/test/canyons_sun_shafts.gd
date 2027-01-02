extends FogVolume

## Daylight scattered by dust in the wider openings of the canyon.
## Each opening stays fixed in the rock as the sun moves across it.
const Terrain := preload("res://scripts/test/canyons_terrain.gd")
const SHAFT := preload("res://shaders/test/canyons_sun_shafts.gdshader")
const ABOVE_RIM := 980.0
const REACH := 280.0
const MAX_SHAFTS := 3
const WISPS_PER_RAY := 220
const WISPS_PER_OPENING := 3 * WISPS_PER_RAY
const CLOSE_GRAINS := 1440
# Includes the outermost side ray and the 14 m radius around the lens.
const GRAIN_REACH := 78.0
# Linear scattering of the iron-rich silt suspended above the wash.
const DUST_SCATTER := Vector3(0.88, 0.53, 0.48)
const NOON_ENERGY := 1.35

var _terrain: Terrain
@onready var _sun: DirectionalLight3D = $"../Sun"
@onready var _clock: DayNightCycle = $"../DayNightCycle"
@onready var _env: Environment = $"../WorldEnvironment".environment
@onready var _wind := get_node_or_null("../WindStreaks") as WindStreaks
var _plan: Terrain.Plan
var _openings := PackedVector3Array()
var _shafts := PackedVector4Array()
var _dust := ShaderMaterial.new()
var _wisps: MultiMeshInstance3D
var _fines := ShaderMaterial.new()
var _drift := Vector2.ZERO
var _query := PhysicsRayQueryParameters3D.new()
var _lit_ground: ShaderMaterial
var _reflected := false


func _ready() -> void:
	if not _terrain:
		_terrain = $"../TerrainManager"
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		set_physics_process(false)
		return
	shape = RenderingServer.FOG_VOLUME_SHAPE_WORLD
	_dust.shader = SHAFT
	_reflected = _terrain.campaign_band != null
	_dust.set_shader_parameter(&"reflected_light", _reflected)
	_dust.set_shader_parameter(&"weathering", _terrain._surface.get_shader_parameter(&"weathering"))
	material = _dust
	_setup_wisps()
	_query.collision_mask = 1 # Solid terrain, including the sculpted cliff faces.
	_shafts.resize(MAX_SHAFTS)
	# Only the shafts supply density. Keep the blue sky and the existing
	# distance fog intact, and stop short of the directional shadow fade.
	_env.volumetric_fog_density = 0.0
	_env.volumetric_fog_length = REACH
	_env.volumetric_fog_detail_spread = 1.25
	_env.volumetric_fog_ambient_inject = 0.0
	_env.volumetric_fog_gi_inject = 0.0
	_env.volumetric_fog_anisotropy = 0.1
	_env.volumetric_fog_temporal_reprojection_amount = 0.68
	_sun.light_volumetric_fog_energy = 25.0


func _setup_wisps() -> void:
	# One batch for the detail below the resolution of the fog grid.
	# Distribute the samples in height once. The GPU handles all motion.
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = WISPS_PER_OPENING * MAX_SHAFTS + CLOSE_GRAINS
	batch.visible_instance_count = 0
	batch.custom_aabb = AABB(-Vector3.ONE * REACH, Vector3.ONE * REACH * 2.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4389
	for i in batch.instance_count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		if i < WISPS_PER_OPENING * MAX_SHAFTS:
			var height := (i % WISPS_PER_RAY + rng.randf()) / WISPS_PER_RAY
			batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), height, rng.randf()))
	_fines.shader = preload("res://shaders/test/canyons_sun_dust.gdshader")
	_fines.set_shader_parameter(&"sand_noise", WindStreaks.SAND_NOISE)
	_fines.set_shader_parameter(&"wisps_per_ray", WISPS_PER_RAY)
	_fines.set_shader_parameter(&"reflected_light", _reflected)
	_wisps = MultiMeshInstance3D.new()
	_wisps.name = "SunlitDust"
	_wisps.multimesh = batch
	_wisps.material_override = _fines
	_wisps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wisps.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_wisps.hide()
	add_child(_wisps)


func _find_openings(plan: Terrain.Plan) -> void:
	_plan = plan
	_openings.clear()
	for tower in plan.towers:
		# Boss arenas have their own opening beyond the vault.
		if not plan.is_arena_tower(-tower.x):
			_add_opening(-tower.x - 132.0, 365.0)
	for reach in plan.reaches:
		_add_opening(reach.fork, 340.0)
		if reach.arena > 0.0 and not _reflected:
			# A notch on the south shoulder just beyond the last roof.
			# It uses the same rim occlusion and local darkness as the forks.
			_openings.append(Vector3(348.0 - reach.arena, 360.0, 168.0))


func _add_opening(west: float, height: float) -> void:
	if west < _plan.first_rocks or west > _plan.last_rocks:
		return
	var reach := _plan.reach_at(west)
	if _reflected:
		# In the campaign the sun never clears the high rim. The opposite
		# bank catches it and throws a softer fan back across the wash.
		var ledge := reach.outer_edge(west, -1.0)
		_openings.append(Vector3(-west, height * 0.25, _plan.offset + ledge - 26.0))
		return
	# At this latitude the sun crosses the +Z side of the wash. Follow
	# the outermost of the two banks up to its first recessed shelf.
	var edge := reach.outer_edge(west, 1.0)
	_openings.append(Vector3(-west, height, _plan.offset + edge + 26.0))


func _set_active(active: bool) -> void:
	_wisps.visible = active and not GameSettings.preferences.get("reduced", false)
	if _lit_ground and (not active or _lit_ground != _terrain._surface):
		_lit_ground.set_shader_parameter(&"shaft_count", 0)
		_lit_ground = null
	if _env.volumetric_fog_enabled != active:
		_env.volumetric_fog_enabled = active


func _project(target: ShaderMaterial, count: int, slope: Vector3) -> void:
	target.set_shader_parameter(&"shaft_count", count)
	target.set_shader_parameter(&"shafts", _shafts)
	target.set_shader_parameter(&"sun_slope", Vector2(slope.x, slope.z))


func _physics_process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or _terrain.surveying or _clock.is_night() or not _sun.shadow_enabled or not is_visible_in_tree():
		_set_active(false)
		return
	var sun := _sun.global_basis.z
	# At low angles the upper tiers shade the wash. Local darkness also
	# matters while the playtest clock is held still.
	var strength := smoothstep(0.21, 0.51, sun.y) if _reflected else smoothstep(0.45, 0.80, sun.y)
	if _reflected:
		sun = (sun * Vector3(1.0, 1.0, -0.62)).normalized()
	strength *= 1.0 - _clock.get_night_blend()
	if strength < 0.01 or not _sun.is_visible_in_tree() or _sun.light_energy <= 0.0:
		_set_active(false)
		return
	var eye := camera.global_position
	var plan := _terrain.plan_at(eye.z)
	if plan != _plan:
		_find_openings(plan)
	var slope := sun / sun.y
	var count := 0
	var grains := 0
	for opening in _openings:
		var base := _terrain.global_position + opening - slope * opening.y
		var closest := base + sun * maxf(0.0, (eye - base).dot(sun))
		var distance_sq := closest.distance_squared_to(eye)
		if distance_sq > (REACH + 48.0) ** 2:
			continue
		# Trace from the reflecting shelf or above the highest rim for
		# direct sun. A beam must end at the first intervening rock.
		_query.from = base + slope * (opening.y if _reflected else ABOVE_RIM)
		_query.to = base - slope * 24.0
		var hit := get_world_3d().direct_space_state.intersect_ray(_query)
		if hit.is_empty():
			continue
		var stop: float = hit.position.y
		var transmission := 1.0 - (smoothstep(22.0, 48.0, stop) if _reflected else smoothstep(35.0, 145.0, stop))
		if strength * transmission < 0.01:
			continue
		if distance_sq < GRAIN_REACH * GRAIN_REACH:
			grains = CLOSE_GRAINS
		_shafts[count] = Vector4(base.x, base.z, stop, strength * transmission)
		count += 1
		if count == MAX_SHAFTS:
			break
	_set_active(count > 0)
	if count:
		# The campaign pool receives light from the opposite bank. The
		# standalone course receives direct sun through the opening.
		var color := _sun.light_color.srgb_to_linear()
		var direct := Vector3(color.r, color.g, color.b) * (_sun.light_energy / NOON_ENERGY)
		var source := _clock.canyon_light.sandstone_fill() if _reflected else direct
		# Keep both layers within the light the fog can actually scatter.
		var scattered := (source * DUST_SCATTER).min(direct)
		# Godot lights the fog with the directional sun. Remove that factor
		# from its albedo so the sun's tint and energy are applied once.
		_dust.set_shader_parameter(&"dust_albedo", scattered / direct.maxf(0.001))
		_dust.set_shader_parameter(&"scattered_light", scattered)
		# The standalone canyon course has no WindStreaks node.
		_drift = _wind.displacement() if _wind else _drift + Vector2(7.4, 3.0) * delta
		_project(_dust, count, slope)
		_dust.set_shader_parameter(&"eye", eye)
		_dust.set_shader_parameter(&"drift", _drift)
		if _wisps.visible:
			_wisps.global_position = eye
			# Append a single local field even if two openings overlap.
			_wisps.multimesh.visible_instance_count = count * WISPS_PER_OPENING + grains
			_project(_fines, count, slope)
			_fines.set_shader_parameter(&"scattered_light", scattered)
			_fines.set_shader_parameter(&"drift", _drift)
		if _reflected:
			_lit_ground = _terrain._surface
			_project(_lit_ground, count, slope)
