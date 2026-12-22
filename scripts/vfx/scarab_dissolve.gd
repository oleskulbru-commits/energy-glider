extends CPUParticles3D

## Break the small purple silhouette into drifting, shrinking dark fragments.
const RunRandom := preload("res://scripts/game/run_random.gd")
static var _fragment := _make_fragment()


static func spawn(tree: SceneTree, point: Vector3) -> void:
	var parent := SceneUtil.world_parent(tree)
	var budget := DebrisBudget.find_in_tree(tree)
	var pool := budget.scarab_bursts if budget else null
	var burst: CPUParticles3D
	if pool:
		burst = pool.acquire(parent, _make_burst) as CPUParticles3D
		if burst == null:
			return
	else:
		burst = new()
		parent.add_child(burst)
	burst.global_position = point
	burst.amount = 12 if GameSettings.preferences.get("reduced", false) else 26
	burst.seed = RunRandom.effects.randi()
	burst.restart(true)
	burst.emitting = true
	var end := tree.create_timer(burst.lifetime + 0.08, false)
	end.timeout.connect(pool.release.bind(burst) if pool else burst.queue_free)


static func _make_burst() -> CPUParticles3D:
	return new()


static func _make_fragment() -> BoxMesh:
	var shard := BoxMesh.new()
	shard.size = Vector3(0.072, 0.135, 0.09)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	shard.material = mat
	return shard


func _ready() -> void:
	name = "ScarabDissolve"
	emitting = false
	one_shot = true
	explosiveness = 1.0
	lifetime = 0.52
	lifetime_randomness = 0.3
	emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	emission_sphere_radius = 0.19
	direction = Vector3.UP
	spread = 112.0
	initial_velocity_min = 1.6
	initial_velocity_max = 5.5
	damping_min = 5.0
	damping_max = 9.0
	gravity = Vector3.UP * 2.6
	particle_flag_rotate_y = true
	angle_max = 360.0
	angular_velocity_min = -480.0
	angular_velocity_max = 480.0
	scale_amount_min = 0.65
	scale_amount_max = 1.45
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.26, 0.88))
	shrink.add_point(Vector2(1.0, 0.0))
	scale_amount_curve = shrink
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(0.48, 0.1, 0.84), Color(0.05, 0.01, 0.105), Color(0.005, 0.002, 0.012)])
	fade.offsets = PackedFloat32Array([0.0, 0.21, 1.0])
	color_ramp = fade
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh = _fragment
