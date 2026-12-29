extends MultiMeshInstance3D

## One world-space batch per tumbling limb. Released drops keep their launch
## velocity even when the limb bounces, gets deflected or is removed.
const SHED_TIMES := [0.03, 0.064, 0.10, 0.14, 0.19, 0.25, 0.32, 0.40, 0.50, 0.62, 0.76]
const SPLASH_DROPS := 7
const DROP_SEC := 0.35
const STAIN_SEC := 1.6
const STAIN_M := 1.12

var _mark := CrawlerGoo.make_stain()
var _pool: DebrisBudget.EffectPool
var _body: RigidBody3D
var _offset: Vector3
var _size := 1.0
var _pace := 1.0
var _time := 0.0
var _last_drop := 0.0
var _count := 0
var _cleared_ground := false


func _ready() -> void:
	set_physics_process(false)
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	visibility_range_end = 64.0
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.use_colors = true
	multimesh.mesh = CrawlerGoo.drop_mesh()
	multimesh.instance_count = SHED_TIMES.size() + SPLASH_DROPS
	multimesh.visible_instance_count = 0
	set_instance_shader_parameter(&"shedding", true)
	set_instance_shader_parameter(&"hit_only", true)
	set_instance_shader_parameter(&"height", 0.0)
	_mark.hide()
	add_child(_mark)


func start(body: RigidBody3D, bounds: AABB, size: float, pool: DebrisBudget.EffectPool) -> void:
	_pool = pool
	_body = body
	_body.max_contacts_reported = maxi(1, body.max_contacts_reported)
	# The original model pivot is at the creature's feet. Spin an outlet
	# near the torn end around the actual physics centre of this piece.
	_offset = Vector3.UP * bounds.size.y * 0.22
	_size = clampf(sqrt(size), 0.8, 1.5)
	# Stagger adjacent limbs without drawing from the combat or debris RNG.
	var phase := float(hash(bounds.get_center()) % 251) / 251.0
	_pace = lerpf(0.86, 1.12, phase)
	set_instance_shader_parameter(&"twist", phase)
	global_position = body.to_global(bounds.get_center())
	_time = 0.0
	_last_drop = 0.0
	_count = 0
	_cleared_ground = false
	multimesh.visible_instance_count = 0
	_mark.hide()
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	_time += delta
	if is_instance_valid(_body):
		var state := PhysicsServer3D.body_get_direct_state(_body.get_rid())
		if state:
			_follow(state)
	var age := _time - _last_drop
	if age < DROP_SEC:
		set_instance_shader_parameter(&"seconds", _time)
	elif multimesh.visible_instance_count > 0:
		multimesh.visible_instance_count = 0
	if _mark.visible:
		var width := STAIN_M * _size * lerpf(0.25, 1.0, smoothstep(0.0, 0.14, age))
		_mark.size = Vector3(width, 0.32, width)
		_mark.modulate.a = 1.0 - smoothstep(0.4, STAIN_SEC, age)
	if not is_instance_valid(_body) and age >= (STAIN_SEC if _mark.visible else DROP_SEC):
		set_physics_process(false)
		if _pool:
			_pool.release(self)
		else:
			queue_free()


func _follow(state: PhysicsDirectBodyState3D) -> void:
	# Several feet already touch sand on the launch frame. Arm the splat
	# after lift-off and ignore wall scrapes and subsequent bounces.
	if state.get_contact_count() == 0:
		# The first empty contact list can precede the very first physics step.
		_cleared_ground = _time >= 0.05
	elif _cleared_ground and state.get_contact_local_normal(0).y > 0.35:
		_land(state.get_contact_collider_position(0), state.get_contact_local_normal(0))
		_body = null
		return
	if _count >= SHED_TIMES.size() or _time < SHED_TIMES[_count] * _pace:
		return
	var arm := _body.global_basis * _offset
	var point := _body.global_position + state.center_of_mass + arm
	var spin := state.angular_velocity.cross(arm).limit_length(4.0)
	var velocity := state.linear_velocity * 0.68 + spin + arm.normalized() * 1.8
	var radius := lerpf(0.096, 0.046, float(_count) / (SHED_TIMES.size() - 1))
	_emit(point, velocity, radius)


func _land(point: Vector3, normal: Vector3) -> void:
	var plane := TerrainQuery.basis_from_up(normal).rotated(normal, (_time + _pace) * TAU)
	_mark.global_transform = Transform3D(plane, point)
	_mark.texture_albedo = CrawlerGoo.stain_for(STAIN_M * _size)
	_mark.show()
	for i in SPLASH_DROPS:
		var angle := TAU * i / SPLASH_DROPS
		var out := Vector3(cos(angle), 0.0, sin(angle)) * (1.45 + 0.46 * (i % 3))
		out.y = 1.8 + 0.45 * (i % 4)
		_emit(point + normal * 0.035, plane * out * _size, 0.048 + 0.011 * (i % 3))


func _emit(point: Vector3, velocity: Vector3, radius: float) -> void:
	var local := point - global_position
	# The shader integrates gravity. Include its displacement in culling.
	var bounds := AABB(local, Vector3.ZERO).expand(local + velocity * DROP_SEC).grow(1.6)
	multimesh.custom_aabb = bounds if _count == 0 else multimesh.custom_aabb.merge(bounds)
	multimesh.set_instance_transform(_count, Transform3D(Basis.IDENTITY, local))
	multimesh.set_instance_custom_data(_count, Color(velocity.x, velocity.y, velocity.z, _time))
	multimesh.set_instance_color(_count, Color(radius * _size, 0.0, 0.0))
	_count += 1
	multimesh.visible_instance_count = _count
	_last_drop = _time
