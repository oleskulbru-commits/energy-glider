extends RefCounted

## Exercise the same drawing paths as combat while the loading screen is up.
## A mesh below the terrain can be culled before Godot creates its pipeline.
const SWARM_BURST_SIZE := 32
const LaserReticle := preload("res://scripts/enemies/laser_ground_reticle.gd")
const LaserOptics := preload("res://scripts/vfx/drone_laser_optics.gd")
const LaserSkin := preload("res://scenes/enemies/rebel_drones/laser_drone_skin.tscn")
const MissileSkin := preload("res://scenes/enemies/rebel_drones/missile_drone_skin.tscn")

static var _done := false


static func run(view: Viewport) -> void:
	var tree := view.get_tree()
	var budget := DebrisBudget.find_in_tree(tree)
	if budget and tree.current_scene:
		# Pool nodes belong to this run. Shader and texture caches survive a restart.
		var world := SceneUtil.world_parent(tree)
		budget.goo.prefill(world, CrawlerGoo.new, SWARM_BURST_SIZE)
		budget.shard_blood.prefill(world, CrawlerDeathBurst.ShardBlood.new, DebrisBudget.MAX_SPAWN_PER_FRAME)
		budget.numbers.prefill(tree.current_scene, DamageFloat._make_label, SWARM_BURST_SIZE)
		AerialExplosionVfx.prepare_chain_pool(world, budget)
	if _done:
		return
	LaserReticle.warmup()
	GroundReticle.warmup()
	CrawlerDeathBurst.warmup()
	EnemyHitFragmentVfx.warmup(CombatDrone.DRONE_FRAGMENT_KIT)
	AerialExplosionVfx.warmup()
	if DisplayServer.get_name() == "headless":
		return

	var preview := SubViewport.new()
	preview.name = "CombatWarmup"
	preview.size = Vector2i(64, 64)
	preview.own_world_3d = true
	preview.msaa_3d = view.msaa_3d
	preview.use_taa = view.use_taa
	preview.screen_space_aa = view.screen_space_aa
	preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.add_child(preview)
	var camera := Camera3D.new()
	camera.position.z = 12.0
	preview.add_child(camera)
	var holder := Node3D.new()
	# Render visual components only. No combat ticks, collisions or audio.
	holder.process_mode = Node.PROCESS_MODE_DISABLED
	preview.add_child(holder)
	_draw_samples(holder)
	# Allow the particle buffers to populate before releasing the viewport.
	await tree.process_frame
	await tree.process_frame
	if is_instance_valid(preview):
		preview.queue_free()
		_done = true


static func _draw_samples(holder: Node3D) -> void:
	_draw_rifle(holder)
	var beam := LaserBeam.new()
	holder.add_child(beam)
	beam._show_beam(Vector3.LEFT, Vector3.RIGHT)
	# Only real shots should feed the world's ground lighting.
	beam._glow_ribbon.mesh_instance.remove_from_group(&"laser_primary_light")
	holder.add_child(TeslaStrike.new())
	TeslaStrike._burst_sparks(holder, Vector3.ZERO)
	var heart := preload("res://scripts/vfx/eon_transfer.gd").new()
	holder.add_child(heart)
	heart.start(Vector3.RIGHT * 2.0)
	heart._process(0.15)
	AerialExplosionVfx.warmup_draw(holder)
	var drops := CrawlerGoo.new()
	holder.add_child(drops)
	drops._begin(1.0, 0.5)
	var label := DamageFloat._make_label()
	label.text = "0123456789"
	label.outline_size = DamageFloat.OUTLINE_SIZE
	holder.add_child(label)
	holder.add_child(RocketBlast.new())
	holder.add_child(DroneRocket.DroneMissileProjectileScene.instantiate())
	holder.add_child(MissileSkin.instantiate())
	holder.add_child(LaserSkin.instantiate())
	var tracer := DroneMgRound.new()
	holder.add_child(tracer)
	tracer.configure(Vector3.RIGHT, null)
	var optics := LaserOptics.new()
	holder.add_child(optics)
	optics.warmup_draw()
	holder.add_child(DroneLaserBlast.BLAST_SCENE.instantiate())
	var impact := SandImpactDust.LaserImpactScene.instantiate() as SandImpactDust
	holder.add_child(impact)
	SandParticleVfx.configure_gpu_burst(
		impact._find_burst() as GPUParticles3D, SandParticleVfx.material_for_laser_impact()
	)
	for emitter: GPUParticles3D in holder.find_children("*", "GPUParticles3D", true, false):
		emitter.preprocess = 0.02
		emitter.emitting = true


static func _draw_rifle(holder: Node3D) -> void:
	# Use the real materials and instance formats, without putting a live
	# projectile, targeting or firing callbacks into the scene tree.
	const Shot := preload("res://scripts/vfx/rifle_shot_vfx.gd")
	# Resolve the cached scene here to avoid a load cycle through AutoRifle.
	var scene := load("res://scenes/weapons/rifle_bullet.tscn") as PackedScene
	var bullet := scene.instantiate()
	var visual := bullet.get_node("Visual") as Shot
	var streak := MeshInstance3D.new()
	streak.mesh = visual.mesh
	streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	streak.set_instance_shader_parameter(&"tail_world", Vector3.LEFT)
	holder.add_child(streak)
	var wake := Shot.SandWake.new()
	holder.add_child(wake)
	wake.start(Vector3.LEFT, Vector3.RIGHT * 8.0, visual.wake_mesh, 1)
	wake.extend_to(Vector3.RIGHT)
	wake.set_instance_shader_parameter(&"elapsed", 0.15)
	Shot.Flash.spawn(holder, Vector3.LEFT, Vector3.RIGHT, true, false, false)
	bullet.free()
