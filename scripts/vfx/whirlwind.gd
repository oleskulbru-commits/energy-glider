extends MultiMeshInstance3D

const DUST := preload("res://shaders/whirlwind.gdshader")
const TEST_IN_NORMAL_PLAY := true
const DIAMETERS := [20, 40, 60, 80, 100]
const SPEEDS := [Vector2(12, 20), Vector2(10, 17), Vector2(8, 14), Vector2(6, 11), Vector2(4, 8)]
@export_enum("Random:0", "20 m:20", "40 m:40", "60 m:60", "80 m:80", "100 m:100") var size_override := 0
## West of the run origin. Level 1 ends at the first tower, 1000 m west.
@export var preview_west_m := 205.0
## North is positive, south is negative, measured from the westbound trail.
@export var preview_z_m := 0.0
var core_diameter: float
@onready var terrain := $"../TerrainManager" as TerrainManager
var dust_material := ShaderMaterial.new()
var _rng := RandomNumberGenerator.new()
var _cruise: float
var _turn_rate: float
var _heading := Vector2.UP
var _offset := Vector2(24, 18)
var _drift := 0.0
var _drift_target := 0.0
var _drift_timer := 0.0
var _gust_time: float
var _gust_duration: float
var _gust_strength: float


func _ready() -> void:
	var director := $"../EonDirector" as EonDirector
	director.attempt_started.connect(_sync_pull.bind(director))
	director.eon_collected.connect(_sync_pull.bind(director))
	director.player_died.connect(_sync_pull.bind(director).unbind(1))
	_sync_pull(director)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_range_end = 1400.0
	dust_material.shader = DUST
	core_diameter = size_override if size_override != 0 else DIAMETERS.pick_random()
	add_to_group("sand_whirlwinds")
	var width_factor := core_diameter / 10.0
	var height_factor := sqrt(width_factor)
	var size_fraction := inverse_lerp(20.0, 100.0, core_diameter)
	var speeds: Vector2 = SPEEDS[DIAMETERS.find(int(core_diameter))]
	_cruise = _rng.randf_range(speeds.x, speeds.y)
	_turn_rate = lerpf(1.15, 0.28, size_fraction)
	_schedule_gust()
	dust_material.set_shader_parameter("spin_rate", lerpf(1.0, 0.68, size_fraction))
	dust_material.set_shader_parameter("width_factor", width_factor)
	dust_material.set_shader_parameter("height_factor", height_factor)
	var quad := QuadMesh.new()
	quad.material = dust_material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	# Larger funnels need more airborne grains to fill their wider silhouette.
	batch.instance_count = 1900 + 150 * int(width_factor)
	var extent := Vector3(36 * width_factor, 20 * width_factor, 36 * width_factor)
	batch.custom_aabb = AABB(-extent, Vector3(2 * extent.x, extent.y + 70 * height_factor, 2 * extent.z))
	for i in batch.instance_count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	multimesh = batch
	_follow_dunes()


func _sync_pull(director: EonDirector) -> void:
	if TEST_IN_NORMAL_PLAY or director.is_rescuing_eon():
		if not is_in_group("active_whirlwinds"):
			add_to_group("active_whirlwinds")
	elif is_in_group("active_whirlwinds"):
		remove_from_group("active_whirlwinds")


func pull_strength(pos: Vector3) -> float:
	var radius := core_diameter * 0.5
	var distance := Vector2(pos.x - global_position.x, pos.z - global_position.z).length()
	var height := 56.0 * sqrt(core_diameter / 10.0)
	var vertical := 1.0 - smoothstep(height * 0.65, height, pos.y - global_position.y)
	return vertical * (1.0 - smoothstep(radius, radius * 1.6 + 20.0, distance))


func _schedule_gust() -> void:
	_gust_time = -_rng.randf_range(5.0, 13.0)
	_gust_duration = _rng.randf_range(3.0, 6.0)
	_gust_strength = _rng.randf_range(0.12, 0.30)


func _physics_process(delta: float) -> void:
	_gust_time += delta
	if _gust_time >= _gust_duration:
		_schedule_gust()
	var pulse := sin(PI * maxf(_gust_time, 0.0) / _gust_duration)
	var speed := _cruise * (1.0 + _gust_strength * pulse * pulse)

	# Drift around the preview area, with a gradual correction back toward the route.
	_drift_timer -= delta
	if _drift_timer <= 0.0:
		_drift_target = _rng.randf_range(-0.85, 0.85)
		_drift_timer = _rng.randf_range(2.0, 5.0)
	_drift = lerpf(_drift, _drift_target, 1.0 - exp(-_turn_rate * delta))
	var correction := atan((_offset.length() - 90.0) / 32.0)
	var desired := _offset.orthogonal().rotated(_drift - correction)
	var turn := _turn_rate * delta
	_heading = _heading.rotated(clampf(_heading.angle_to(desired), -turn, turn)).normalized()
	_offset += _heading * speed * delta
	_follow_dunes()


func _follow_dunes() -> void:
	var x := terrain.run_origin.x - preview_west_m + _offset.x
	var z := terrain.run_origin.y + preview_z_m + _offset.y
	global_position = Vector3(x, terrain.sample_height(x, z), z)
	# Estimate the slope under the broad dust skirt separately from the funnel.
	var r := core_diameter * 0.5
	var slope := Vector2(
		terrain.sample_height(x + r, z) - terrain.sample_height(x - r, z),
		terrain.sample_height(x, z + r) - terrain.sample_height(x, z - r)
	) / core_diameter
	dust_material.set_shader_parameter("ground_slope", slope)
