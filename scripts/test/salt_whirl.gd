extends MultiMeshInstance3D

## One short-lived dust devil at a time, carried by the same wind as the
## surface streaks. Recycle the batch only while it is completely faded.
const Basin := preload("res://scripts/test/salt_flats_terrain.gd")
const SOURCES := [Vector2(-1034, 59), Vector2(-1596, -148), Vector2(-1419, 89)]
const INTERVAL := 46.0
const LIFETIME := 25.0
const PUFFS := 72
const DRIFT_FACTOR := 0.37
var _time := 6.0
var _source := 0
var _xz: Vector2 = SOURCES[0]
var _material := ShaderMaterial.new()
var _track: GliderPlayer
var _terrain: Basin
var _last_x := 0.0
@onready var _streaks: WindStreaks = $"../WindStreaks"
@onready var _wind: WindField = $"../WindField"


func _ready() -> void:
	if not _terrain:
		_terrain = $"../TerrainManager"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = PUFFS
	batch.custom_aabb = AABB(Vector3(-24, -6, -24), Vector3(48, 48, 48))
	var rng := RandomNumberGenerator.new()
	rng.seed = 79231
	for i in PUFFS:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		batch.set_instance_custom_data(i, Color(float(i) / PUFFS, rng.randf(), rng.randf(), rng.randf()))
	multimesh = batch
	_material.shader = preload("res://shaders/test/salt_whirl.gdshader")
	_material.set_shader_parameter("sand_noise", WindStreaks.SAND_NOISE)
	material_override = _material
	hide()


func follow_course(board: GliderPlayer) -> void:
	_track = board
	_last_x = board.global_position.x
	_time = 0.0
	if not _terrain.campaign_band:
		_pick_source()


func _dry_source(x: float) -> Vector2:
	var band := _terrain.campaign_band
	var span := band.west_m - band.east_m
	var ahead := 216.0 if _track.linear_velocity.x > 0.0 else -216.0
	x = clampf(x + ahead, -span + 190.0, -minf(0.65 * span, 830.0))
	# Check where the vortex will be as it comes into view as well as
	# where it starts. A narrow dry bank beside brine is a poor source.
	var drift := _wind.get_wind_at(_track.global_position) * DRIFT_FACTOR * 6.0
	var source := Vector2(x, 0.0)
	var best := -1.0
	for i in SOURCES.size():
		var z: float = SOURCES[(_source + i) % SOURCES.size()].y
		var point := Vector3(x, 0.0, z)
		var wet := maxf(_terrain.surface_at(point).x, _terrain.surface_at(point + drift).x)
		var dry := _terrain.powder_at(point) * (1.0 - wet)
		if dry > best:
			best = dry
			source.y = z
	return source


func _pick_source() -> void:
	_xz = SOURCES[_source]
	if _track:
		var x := _track.global_position.x - _terrain.global_position.x
		_xz = _dry_source(x) if _terrain.campaign_band else Vector2(x - 216.0, _xz.y)
	reset_physics_interpolation()


func _process(delta: float) -> void:
	var shore := 1.0
	if _terrain.campaign_band and _track:
		var x := _track.global_position.x
		if absf(x - _last_x) > 500.0:
			_time = 0.0
		_last_x = x
		var local_x := x - _terrain.global_position.x
		shore = smoothstep(420.0, 620.0, -local_x) * _terrain.campaign_band.influence(local_x)
		if shore <= 0.0:
			_time = 0.0
			hide()
			return
		if _time == 0.0:
			_pick_source()
	_time += delta
	if _time >= INTERVAL:
		_time = fmod(_time, INTERVAL)
		_source = (_source + 1) % SOURCES.size()
		_pick_source()
	visible = _time < LIFETIME and _wind.wind_strength > 0.1 and not GameSettings.preferences.get("reduced", false)
	if not visible:
		return
	var wind := _wind.get_wind_direction()
	_xz += wind * _wind.wind_strength * DRIFT_FACTOR * delta
	# Far down the campaign, rounding to world coordinates shifts X slightly.
	# Sample the exact rendered point while keeping drift in local coordinates.
	var origin := _terrain.global_position
	var point := origin + Vector3(_xz.x, 0.0, _xz.y)
	var local := point - origin
	local.y = _terrain.sample_height(local.x, local.z)
	point.y += local.y
	global_position = point
	var fade := smoothstep(0.0, 4.0, _time) * smoothstep(0.0, 5.0, LIFETIME - _time)
	if _track:
		fade *= 1.0 - smoothstep(0.38, 0.86, _terrain.surface_at(local).x)
	if _terrain.campaign_band:
		fade *= shore * _terrain.campaign_band.influence(local.x) * _terrain.region_at(local)
		fade *= _streaks.sand_opacity / WindStreaks.DEFAULT_OPACITY
	fade *= smoothstep(0.1, 6.0, _wind.wind_strength)
	_material.set_shader_parameter(&"gust", Vector4(wind.x, wind.y, _time, fade))
	set_instance_shader_parameter(&"salt_fraction", _terrain.powder_at(local))
