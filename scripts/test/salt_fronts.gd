extends MultiMeshInstance3D

## Crosswind curtains and lower streamers in one batch. Translate in metres
## so turning the wind bends their paths without rotating the entire basin.
const Field := preload("res://scripts/test/salt_flats_height.gd")
const Band := preload("res://scripts/terrain/campaign_band.gd")
const FRONTS := [Vector2(192, -31), Vector2(-211, 21), Vector2(-405, -92)]
const LAYERS := 4
const STREAMS := 34
@export var follow_course := false
var course_length := 14000.0
var band: Band
var _drift := Vector2.ZERO
var _material := ShaderMaterial.new()
@onready var _wind: WindField = $"../WindField"
@onready var _streaks: WindStreaks = $"../WindStreaks"
@onready var _board: GliderPlayer = $"../PlayerRig/Glider"


func _ready() -> void:
	position = Vector3(Field.MIDDLE_X, Field.FLOOR_M, 0.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var strip := QuadMesh.new()
	strip.subdivide_width = 31
	strip.subdivide_depth = 2
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = strip
	batch.instance_count = FRONTS.size() * LAYERS + STREAMS
	batch.custom_aabb = AABB(Vector3(-690, -2, -420), Vector3(1380, 16, 840))
	var rng := RandomNumberGenerator.new()
	rng.seed = 15021
	for i in batch.instance_count:
		var center := Vector2(rng.randf_range(-510, 510), rng.randf_range(-225, 225))
		var layer := -1.0
		if i < FRONTS.size() * LAYERS:
			center = FRONTS[i / LAYERS]
			layer = float(i % LAYERS) / (LAYERS - 1)
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		batch.set_instance_custom_data(i, Color(center.x, center.y, rng.randf(), layer))
	multimesh = batch
	_material.shader = preload("res://shaders/test/salt_fronts.gdshader")
	_material.set_shader_parameter(&"sand_noise", WindStreaks.SAND_NOISE)
	material_override = _material
	_process(0.0)


func _process(delta: float) -> void:
	var direction := _wind.get_wind_direction()
	if band:
		# Re-entering a basin must not restart the advancing fronts.
		_drift = _streaks.displacement()
	else:
		_drift += direction * _wind.wind_strength * delta
	var strength := 1.0
	if follow_course:
		# Reuse the same batch over the long crossing. The shader cancels
		# the window's motion so gusts travel with the wind alone.
		position.x = _board.global_position.x
		var west := -position.x - (band.anchor_m if band else 0.0)
		_material.set_shader_parameter(&"window_x", -west - Field.MIDDLE_X)
		if band:
			# Fade with the actual shoreline, also on short and repeated visits.
			var span := band.west_m - band.east_m
			var ramp := minf(1120.0, 0.5 * span)
			_material.set_shader_parameter(&"shore_distances", Vector2(west, span - west))
			strength = smoothstep(ramp * 0.48, ramp, west) * smoothstep(0.0, ramp, span - west)
			strength *= _streaks.sand_opacity / WindStreaks.DEFAULT_OPACITY
		else:
			strength = smoothstep(530.0, 1120.0, west) * smoothstep(course_length - 800.0, course_length - 2250.0, west)
	visible = strength > 0.0 and _wind.wind_strength > 0.1 and not GameSettings.preferences.get("reduced", false)
	if visible:
		_material.set_shader_parameter(&"drift", _drift)
		_material.set_shader_parameter(&"wind_dir", direction)
		_material.set_shader_parameter(&"sand_opacity", 0.60 * strength * smoothstep(0.1, 8.0, _wind.wind_strength))

