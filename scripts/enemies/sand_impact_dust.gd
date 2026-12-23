class_name SandImpactDust
extends Node3D

## World-spawned sand burst. Tuning lives in sand_burst_*_gpu.tscn — this script only places and plays.

const RunRandom := preload("res://scripts/game/run_random.gd")
const SandImpactDustScene := preload("res://scenes/effects/sand_impact_dust.tscn")
const SandImpactDustExplosionScene := preload("res://scenes/effects/sand_impact_dust_explosion.tscn")
const LaserImpactScene := preload("res://scenes/effects/laser_impact.tscn")
const SandParticleVfxScript := preload("res://scripts/vfx/sand_particle_vfx.gd")
const CameraImpactShakeScript := preload("res://scripts/player/camera_impact_shake.gd")
const SceneUtilScript := preload("res://scripts/util/scene_util.gd")

const GROUND_LIFT := 0.05
const LASER_SHOCKWAVE_DURATION_SEC := 0.35

var _burst: GPUParticles3D


static func spawn(
	tree: SceneTree,
	impact: Vector3,
	terrain: TerrainManager = null,
	preset: SandParticleVfx.BurstPreset = SandParticleVfx.BurstPreset.HEAVY,
	scale_mult: float = 1.0,
	shake_strength: float = 0.0,
	shake_radius_m: float = 0.0,
	shot_direction: Vector3 = Vector3.ZERO,
	profile: SandParticleVfx.Profile = null
) -> SandImpactDust:
	if tree == null:
		return null
	var parent := SceneUtilScript.world_parent(tree)
	if parent == null:
		return null
	# Laser shockwaves free their own ring. Only reuse intact sand scenes.
	var budget := DebrisBudget.find_in_tree(tree)
	var pool: DebrisBudget.EffectPool
	var dust: SandImpactDust
	if budget != null and preset != SandParticleVfx.BurstPreset.LASER:
		pool = budget.dust_pool(preset)
		dust = pool.acquire(parent, _make_dust.bind(preset)) as SandImpactDust
	if dust == null:
		pool = null
		dust = _make_dust(preset)
		parent.add_child(dust)
	if dust._burst == null:
		dust._burst = dust._find_burst() as GPUParticles3D
		if dust._burst == null:
			dust.queue_free()
			return null
		var material: ShaderMaterial
		if preset == SandParticleVfx.BurstPreset.LASER:
			material = SandParticleVfxScript.material_for_laser_impact()
		SandParticleVfxScript.configure_gpu_burst(dust._burst, material)
		if preset == SandParticleVfx.BurstPreset.LEAP_LANDING:
			SandParticleVfx.configure_leap_landing(dust._burst)
	else:
		dust.transform = Transform3D.IDENTITY
	# A charger, a bullet and bouncing debris can all borrow the same MG
	# emitter. Reapply both colour and density every time it leaves the pool.
	if profile == null:
		profile = SandParticleVfx.burst_profile(preset)
	if preset == SandParticleVfx.BurstPreset.LASER:
		profile.apply_to(dust.get_node("SandFan"))
	else:
		profile.apply_to(dust._burst)
	dust._place_on_surface(impact, terrain)
	if not shot_direction.is_zero_approx():
		var up := dust.global_basis.y
		var spray := (up + shot_direction.slide(up) * 0.72).normalized()
		dust.global_basis = TerrainQuery.basis_from_up(spray)
	if scale_mult > 0.0 and not is_equal_approx(scale_mult, 1.0):
		dust.scale = Vector3.ONE * scale_mult
	dust._play_burst(pool)
	if shake_strength > 0.0 and shake_radius_m > 0.0:
		CameraImpactShakeScript.request(tree, impact, shake_strength, shake_radius_m)
	return dust


static func _make_dust(preset: SandParticleVfx.BurstPreset) -> SandImpactDust:
	if preset == SandParticleVfx.BurstPreset.HEAVY:
		return SandImpactDustScene.instantiate() as SandImpactDust
	if preset == SandParticleVfx.BurstPreset.EXPLOSION:
		return SandImpactDustExplosionScene.instantiate() as SandImpactDust
	if preset == SandParticleVfx.BurstPreset.LASER:
		return LaserImpactScene.instantiate() as SandImpactDust
	var dust := SandImpactDust.new()
	dust.add_child(SandParticleVfx.burst_scene(preset).instantiate())
	return dust


func _recycle(pool: DebrisBudget.EffectPool) -> void:
	_burst.emitting = false
	pool.release(self)


func _play_burst(pool: DebrisBudget.EffectPool) -> void:
	_burst.seed = RunRandom.effects.randi()
	_burst.restart(true)
	_burst.emitting = true
	var shockwave := get_node_or_null("ShockwaveRing")
	if shockwave != null and shockwave.has_method("play"):
		shockwave.call("play")
	var free_after := _burst.lifetime + SandParticleVfx.FREE_BUFFER_SEC
	if shockwave != null:
		# Start the laser's secondary spray after placement. Its dust outlives the flash.
		for child in get_children():
			if child is GPUParticles3D and child != _burst:
				child.seed = RunRandom.effects.randi()
				child.restart(true)
				free_after = maxf(free_after, child.lifetime + SandParticleVfx.FREE_BUFFER_SEC)
		free_after = maxf(
			free_after,
			LASER_SHOCKWAVE_DURATION_SEC + SandParticleVfx.FREE_BUFFER_SEC
		)
	var timer := get_tree().create_timer(free_after)
	timer.timeout.connect(_recycle.bind(pool) if pool != null else queue_free)


func _find_burst() -> Node:
	var direct := get_node_or_null("SandBurst") as GPUParticles3D
	if direct != null:
		return direct
	var burst_root := get_node_or_null("BurstRoot")
	if burst_root != null:
		return burst_root.get_node_or_null("SandBurst")
	for child in get_children():
		var nested := child.get_node_or_null("SandBurst") as GPUParticles3D
		if nested != null:
			return nested
	return null


func _place_on_surface(impact: Vector3, terrain: TerrainManager) -> void:
	var space: PhysicsDirectSpaceState3D = null
	var world := get_world_3d()
	if world != null:
		space = world.direct_space_state
	var surface := TerrainQuery.sample_surface(
		terrain,
		space,
		impact.x,
		impact.z,
		impact.y + 2.0
	)
	if surface.is_empty():
		global_position = Vector3(impact.x, impact.y + GROUND_LIFT, impact.z)
		return
	var normal: Vector3 = surface.normal
	global_position = surface.position + normal * GROUND_LIFT
	global_basis = TerrainQuery.basis_from_up(normal)
