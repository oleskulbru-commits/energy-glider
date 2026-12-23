extends MultiMeshInstance3D

## Write a strip of disturbed air for each step of the actual flight path.
## Old strips drift in the wind independently of the glider and the projectile.
const LIFETIME := 0.48

var _terrain: TerrainManager
var _previous: Vector3
var _time := 0.0
var _last_emission := 0.0
var _distance := 0.0
var _next := 0


func start(at: Vector3, wind: Vector3, strip: QuadMesh, capacity := 0) -> void:
	top_level = true
	global_position = at
	begin_leg(at)
	# Start each shot on a different stretch of noise without consuming combat RNG.
	_distance = float(get_instance_id() % 251)
	_terrain = get_tree().get_first_node_in_group("terrain_manager") as TerrainManager
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	extra_cull_margin = 4.0
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = strip
	multimesh.instance_count = capacity if capacity > 0 else ceili(LIFETIME * Engine.physics_ticks_per_second) + 2
	multimesh.visible_instance_count = 0
	set_instance_shader_parameter(&"wind", wind)
	set_instance_shader_parameter(&"density_scale", SandParticleVfx.RIFLE_WAKE_DENSITY)


func begin_leg(point: Vector3) -> void:
	_previous = point


func extend_to(point: Vector3, delay_sec := 0.0) -> void:
	var step := point - _previous
	var length_m := step.length()
	if length_m < 0.01:
		return
	var center := (_previous + point) * 0.5
	_previous = point
	var birth := _time + delay_sec / LIFETIME
	_last_emission = maxf(_last_emission, birth)
	var altitude := 0.0
	if is_instance_valid(_terrain):
		altitude = center.y - _terrain.sample_height(center.x, center.z)
	var up := Vector3.FORWARD if absf(step.y) > 0.98 * length_m else Vector3.UP
	var transform_at_center := Transform3D(Basis.looking_at(step, up), center - global_position)
	multimesh.set_instance_transform(_next, transform_at_center)
	multimesh.set_instance_custom_data(_next, Color(birth, length_m, _distance, altitude))
	_distance += length_m
	_next = (_next + 1) % multimesh.instance_count
	if multimesh.visible_instance_count < multimesh.instance_count:
		multimesh.visible_instance_count += 1


func _physics_process(delta: float) -> void:
	_time += delta / LIFETIME
	if _time - _last_emission > 1.0:
		queue_free()
		return
	set_instance_shader_parameter(&"elapsed", _time)
