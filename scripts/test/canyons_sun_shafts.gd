extends FogVolume

## Daylight scattered by dust in the wider openings of the canyon.
## Each opening stays fixed in the rock as the sun moves across it.
const Terrain := preload("res://scripts/test/canyons_terrain.gd")
const SHAFT := preload("res://shaders/test/canyons_sun_shafts.gdshader")
const ABOVE_RIM := 980.0
const REACH := 280.0
const MAX_SHAFTS := 3

var _terrain: Terrain
@onready var _sun: DirectionalLight3D = $"../Sun"
@onready var _clock: DayNightCycle = $"../DayNightCycle"
@onready var _env: Environment = $"../WorldEnvironment".environment
var _plan: Terrain.Plan
var _openings := PackedVector3Array()
var _shafts := PackedVector4Array()
var _dust := ShaderMaterial.new()
var _query := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	if not _terrain:
		_terrain = $"../TerrainManager"
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		set_physics_process(false)
		return
	shape = RenderingServer.FOG_VOLUME_SHAPE_WORLD
	_dust.shader = SHAFT
	_dust.set_shader_parameter(&"weathering", _terrain._surface.get_shader_parameter(&"weathering"))
	material = _dust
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


func _find_openings(plan: Terrain.Plan) -> void:
	_plan = plan
	_openings.clear()
	for tower in plan.towers:
		# Boss arenas have their own opening beyond the vault.
		if not plan.is_arena_tower(-tower.x):
			_add_opening(-tower.x - 132.0, 365.0)
	for reach in plan.reaches:
		_add_opening(reach.fork, 340.0)
		if reach.arena > 0.0:
			# A notch on the south shoulder just beyond the last roof.
			# It uses the same rim occlusion and local darkness as the forks.
			_openings.append(Vector3(348.0 - reach.arena, 360.0, 168.0))


func _add_opening(west: float, height: float) -> void:
	if west < _plan.first_rocks or west > _plan.last_rocks:
		return
	var reach := _plan.reach_at(west)
	var pair := reach.lines(west)
	# At this latitude the sun crosses the +Z side of the wash. Follow
	# the outermost of the two banks up to its first recessed shelf.
	var edge := maxf(pair.x + reach.half_width(west), pair.y + reach.cut_half_width(west))
	_openings.append(Vector3(-west, height, _plan.offset + edge + 26.0))


func _set_active(active: bool) -> void:
	if _env.volumetric_fog_enabled != active:
		_env.volumetric_fog_enabled = active


func _physics_process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or _terrain.surveying or _clock.is_night() or not _sun.shadow_enabled or not is_visible_in_tree():
		_set_active(false)
		return
	var sun := _sun.global_basis.z
	# At low angles the upper tiers shade the wash. Local darkness also
	# matters while the playtest clock is held still.
	var strength := smoothstep(0.45, 0.80, sun.y) * (1.0 - _clock.get_night_blend())
	if strength <= 0.0 or not _sun.is_visible_in_tree() or _sun.light_energy <= 0.0:
		_set_active(false)
		return
	var eye := camera.global_position
	var plan := _terrain.plan_at(eye.z)
	if plan != _plan:
		_find_openings(plan)
	var slope := sun / sun.y
	var count := 0
	for opening in _openings:
		var base := _terrain.global_position + opening - slope * opening.y
		var closest := base + sun * maxf(0.0, (eye - base).dot(sun))
		if closest.distance_squared_to(eye) > (REACH + 48.0) ** 2:
			continue
		# Trace from above the highest rim. A grazing shaft should vanish
		# behind the rock, even when the casting ridge is far off camera.
		_query.from = base + slope * ABOVE_RIM
		_query.to = base - slope * 24.0
		var hit := get_world_3d().direct_space_state.intersect_ray(_query)
		if hit.is_empty():
			continue
		var stop: float = hit.position.y
		var transmission := 1.0 - smoothstep(35.0, 145.0, stop)
		if transmission <= 0.0:
			continue
		_shafts[count] = Vector4(base.x, base.z, stop, strength * transmission)
		count += 1
		if count == MAX_SHAFTS:
			break
	_set_active(count > 0)
	if count:
		_dust.set_shader_parameter(&"shaft_count", count)
		_dust.set_shader_parameter(&"shafts", _shafts)
		_dust.set_shader_parameter(&"sun_slope", Vector2(slope.x, slope.z))
		_dust.set_shader_parameter(&"eye", eye)
