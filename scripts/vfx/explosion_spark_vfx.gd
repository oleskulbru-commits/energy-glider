class_name ExplosionSparkVfx
extends Node3D

## One-shot ember spark burst layered on aerial explosion impacts.

const RunRandom := preload("res://scripts/game/run_random.gd")
const DroneHitSparkVfxScript := preload("res://scripts/vfx/drone_hit_spark_vfx.gd")
const SparkParticleVfxScript := preload("res://scripts/vfx/spark_particle_vfx.gd")
const SceneUtilScript := preload("res://scripts/util/scene_util.gd")

const LIFETIME_SEC := 0.35
const FREE_BUFFER_SEC := 0.12
const REFERENCE_WORLD_SCALE := 12.0

# Keep one owner of the particle shader between waves. Releasing the last
# process material forces the next burst to compile the same shader again.
static var _spray: ParticleProcessMaterial
static var _spray_size := -1.0

var _burst: GPUParticles3D


static func warmup_draw(holder: Node3D) -> void:
	if holder == null:
		return
	var mat := SparkParticleVfxScript.tinted_material(Color.WHITE, 4.5)
	var proc := _spray_process(1.0, Vector3.UP)
	var burst := GPUParticles3D.new()
	burst.name = "WarmupExplosionSpark"
	burst.emitting = false
	burst.amount = 1
	burst.lifetime = 0.05
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.process_material = proc
	burst.draw_pass_1 = SparkParticleVfxScript.make_spark_quad(mat)
	holder.add_child(burst)
	burst.restart()
	burst.emitting = true


static func spawn_from_preset(
	tree: SceneTree,
	world_pos: Vector3,
	preset: AerialExplosionPreset,
	scale_mult: float = 1.0,
	spray_dir: Vector3 = Vector3.UP,
	pool: DebrisBudget.EffectPool = null
) -> Node3D:
	if tree == null or preset == null or not preset.spawn_sparks or preset.spark_count <= 0:
		return null
	var parent := SceneUtilScript.world_parent(tree)
	if parent == null:
		return null

	# Only chain blasts share a fixed direction, scale and spark preset.
	var fx: ExplosionSparkVfx
	if pool != null:
		fx = pool.acquire(parent, ExplosionSparkVfx.new) as ExplosionSparkVfx
	if fx == null:
		pool = null
		fx = ExplosionSparkVfx.new()
		parent.add_child(fx)
	fx.global_position = world_pos
	if fx._burst == null:
		fx._build_burst(preset, scale_mult, spray_dir)
	fx._burst.seed = RunRandom.effects.randi()
	fx._burst.restart(true)
	fx._burst.emitting = true
	var timer := tree.create_timer(LIFETIME_SEC + FREE_BUFFER_SEC)
	timer.timeout.connect(fx._recycle.bind(pool) if pool != null else fx.queue_free)
	return fx


static func _spray_process(size_ratio: float, spray_dir: Vector3) -> ParticleProcessMaterial:
	var burst_dir := Vector3.UP if spray_dir.length_squared() < 0.0001 else spray_dir.normalized()
	if _spray != null and _spray_size == size_ratio and _spray.direction == burst_dir:
		return _spray
	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	proc.emission_sphere_radius = 0.42 * maxf(size_ratio, 0.55)
	proc.direction = burst_dir
	proc.spread = 118.0
	var velocity_scale := maxf(sqrt(size_ratio), 0.85)
	proc.initial_velocity_min = 6.0 * velocity_scale
	proc.initial_velocity_max = 18.0 * velocity_scale
	proc.gravity = Vector3(0.0, -5.5, 0.0)
	proc.damping_min = 0.6
	proc.damping_max = 1.2
	proc.scale_min = 0.65 * maxf(size_ratio, 0.7)
	proc.scale_max = 1.35 * maxf(size_ratio, 0.85)
	DroneHitSparkVfxScript.configure_spark_process(proc)
	_spray = proc
	_spray_size = size_ratio
	return proc


func _build_burst(
	preset: AerialExplosionPreset,
	scale_mult: float,
	spray_dir: Vector3
) -> void:
	var size_ratio := preset.world_scale * maxf(scale_mult, 0.01) / REFERENCE_WORLD_SCALE
	var spark_length := SparkParticleVfxScript.SPARK_LENGTH_M * maxf(size_ratio, 0.75) * 2.2
	spark_length *= preset.spark_length_mult
	var aabb_half := 4.0 * maxf(size_ratio, 0.75)

	var mat := SparkParticleVfxScript.tinted_material(preset.spark_color, preset.spark_glow_strength)

	var proc := _spray_process(size_ratio, spray_dir)

	var burst := GPUParticles3D.new()
	burst.name = "ExplosionSparkBurst"
	burst.emitting = false
	burst.amount = preset.spark_count
	burst.lifetime = LIFETIME_SEC
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.randomness = 0.72
	burst.visibility_aabb = AABB(
		Vector3(-aabb_half, -aabb_half, -aabb_half),
		Vector3(aabb_half * 2.0, aabb_half * 2.0, aabb_half * 2.0)
	)
	burst.local_coords = false
	burst.process_material = proc
	burst.amount_ratio = 1.0
	burst.draw_pass_1 = SparkParticleVfxScript.make_spark_quad(mat, spark_length)
	add_child(burst)
	_burst = burst


func _recycle(pool: DebrisBudget.EffectPool) -> void:
	_burst.emitting = false
	pool.release(self)
