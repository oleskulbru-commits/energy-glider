class_name KillSparks
extends CPUParticles3D

## One-shot yellow burst. Parent to the world so it outlives the dead pill.

const SceneUtilScript := preload("res://scripts/util/scene_util.gd")

const LIFETIME_SEC := 0.55
const FREE_BUFFER_SEC := 0.2


static var _spark_mesh := SparkParticleVfx.round_spark(
	0.18, Color(1.0, 0.92, 0.45, 1.0), Color(1.0, 0.85, 0.3, 1.0), 5.0
)

static func spawn(tree: SceneTree, origin: Vector3, already_emitted := false) -> void:
	if tree == null:
		return
	var parent := SceneUtilScript.world_parent(tree)
	if parent == null:
		return
	if already_emitted:
		SparkParticleVfx.skip_burst_seeds()
		return
	var budget := DebrisBudget.find_in_tree(tree)
	var burst: KillSparks
	if budget != null:
		var reuse := budget.sparks.has_idle()
		burst = budget.sparks.acquire(parent, KillSparks.new) as KillSparks
		if burst == null:
			SparkParticleVfx.skip_burst_seeds()
			return
		if reuse:
			burst.seed = randi() # Replace the seed a new emitter would draw before restart.
		var camera := burst.get_viewport().get_camera_3d()
		var distant := camera != null and camera.global_position.distance_squared_to(origin) > 35.0 * 35.0
		burst.amount = 24 if distant and budget.sparks.active > 16 else 48
		var timer := tree.create_timer(LIFETIME_SEC + FREE_BUFFER_SEC, false)
		timer.timeout.connect(burst._recycle.bind(budget.sparks))
	else:
		burst = KillSparks.new()
		parent.add_child(burst)
		tree.create_timer(LIFETIME_SEC + FREE_BUFFER_SEC).timeout.connect(burst.queue_free)
	burst.global_position = origin
	burst.restart()
	burst.emitting = true


func _recycle(pool: DebrisBudget.EffectPool) -> void:
	emitting = false
	pool.release(self)


func _ready() -> void:
	emitting = false
	one_shot = true
	explosiveness = 1.0
	amount = 48
	lifetime = LIFETIME_SEC
	randomness = 0.7
	direction = Vector3(0.0, 1.0, 0.0)
	spread = 180.0
	gravity = Vector3(0.0, -12.0, 0.0)
	initial_velocity_min = 6.0
	initial_velocity_max = 16.0
	scale_amount_min = 1.0
	scale_amount_max = 1.8
	color = Color(1.0, 0.86, 0.32, 1.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	local_coords = false

	mesh = _spark_mesh
