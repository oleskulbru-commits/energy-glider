class_name RocketTrail
extends MultiMeshInstance3D

## Independent world-space exhaust. Only the nozzle writes samples. The GPU
## expands, lights and advects all the old ones, even after the missile is gone.
const SPACING := 0.40
const LIFE := 4.2
const CAPACITY := 672 # 63 m/s at maximum projectile speed, plus the launch turn.
const DRONE_LIFE := 0.72
const DRONE_CAPACITY := 192
const SMOKE := preload("res://shaders/rocket_smoke.gdshader")
const NOISE := preload("res://assets/materials/vfx/sand_noise.tres")

static var _quad: QuadMesh
static var _drone_quad: QuadMesh
var _lifetime := LIFE
var _pool: DebrisBudget.EffectPool
var _wind: WindField
var _drift := Vector2.ZERO
var _clock := 0.0
var _last_trace := 0.0
var _previous := Vector3.ZERO
var _until_next := SPACING
var _count := 0
var _bounds := AABB()


static func start(parent: Node, nozzle: Vector3, drone := false) -> RocketTrail:
	var budget := DebrisBudget.find_in_tree(parent.get_tree())
	var trail: RocketTrail
	if budget:
		var pool := budget.drone_trails if drone else budget.rocket_trails
		trail = pool.acquire(parent, RocketTrail.new.bind(drone)) as RocketTrail
		if not trail:
			return null
		trail._pool = pool
	else:
		trail = RocketTrail.new(drone)
		parent.add_child(trail)
	trail._reset(nozzle)
	return trail


static func smoke_quad(lifetime: float, impact: bool) -> QuadMesh:
	var mat := ShaderMaterial.new()
	mat.shader = SMOKE
	mat.set_shader_parameter(&"noise_map", NOISE)
	mat.set_shader_parameter(&"life", lifetime)
	mat.set_shader_parameter(&"impact", impact)
	# The fireball and embers should stay visible through the rising smoke.
	mat.render_priority = -1 if impact else 0
	var quad := QuadMesh.new()
	quad.material = mat
	return quad


func _init(drone := false) -> void:
	if drone:
		_lifetime = DRONE_LIFE
		if not _drone_quad:
			_drone_quad = smoke_quad(DRONE_LIFE, false)
			_drone_quad.material.set_shader_parameter(&"drone", true)
	elif not _quad:
		_quad = smoke_quad(LIFE, false)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = _drone_quad if drone else _quad
	batch.instance_count = DRONE_CAPACITY if drone else CAPACITY
	batch.visible_instance_count = 0
	multimesh = batch
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED


func _reset(nozzle: Vector3) -> void:
	_wind = get_tree().get_first_node_in_group(&"wind_field") as WindField
	global_position = nozzle
	_previous = nozzle
	_until_next = SPACING
	_count = 0
	_clock = 0.0
	_last_trace = 0.0
	_drift = Vector2.ZERO
	_bounds = AABB()
	multimesh.visible_instance_count = 0
	set_instance_shader_parameter(&"seed_phase", float(Engine.get_physics_frames() % 991))
	set_instance_shader_parameter(&"seconds", 0.0)
	set_instance_shader_parameter(&"wind_path", _drift)
	_emit_sample(Vector3.ZERO)
	set_physics_process(true)


func trace_to(nozzle: Vector3) -> void:
	# A slow air miss may linger within one sample. Keep the trail leased
	# until its rocket stops reporting, even when no new puff was needed.
	_last_trace = _clock
	# Sample distance rather than time, including across a sharp homing turn.
	var offset := nozzle - _previous
	var distance := offset.length()
	if distance < 0.00001:
		return
	var direction := offset / distance
	# Supply the flight tangent so narrow puffs overlap along the path.
	var basis := Basis(Quaternion(Vector3.RIGHT, direction))
	while _until_next <= distance:
		_emit_sample((_previous - global_position) + direction * _until_next, basis)
		_until_next += SPACING
	_until_next -= distance
	_previous = nozzle


func _emit_sample(point: Vector3, basis := Basis.IDENTITY) -> void:
	var index := _count % multimesh.instance_count
	multimesh.set_instance_transform(index, Transform3D(basis, point))
	# Snapshot integrated wind at birth. A gust affects only the time that
	# each sample actually spent in it, including after a change in direction.
	multimesh.set_instance_custom_data(index, Color(_clock, _drift.x, _drift.y, _count * SPACING))
	_count += 1
	multimesh.visible_instance_count = mini(_count, multimesh.instance_count)
	_bounds = _bounds.expand(point)
	multimesh.custom_aabb = _bounds.grow(20.0)


func _physics_process(delta: float) -> void:
	_clock += delta
	if _clock - _last_trace >= _lifetime:
		set_physics_process(false)
		if _pool:
			_pool.release(self)
		else:
			queue_free()
		return
	if is_instance_valid(_wind):
		var wind := _wind.get_wind_at(_previous)
		_drift += Vector2(wind.x, wind.z) * delta
	set_instance_shader_parameter(&"seconds", _clock)
	set_instance_shader_parameter(&"wind_path", _drift)
