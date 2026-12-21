extends SceneTree

## Stress the caps, replay a pooled effect and check teardown during playback.
var _failed := false


class TestDunes extends TerrainManager:
	var samples := 0

	func sample_height(x: float, z: float) -> float:
		samples += 1
		return 0.15 * sin(x) + z * 0.03

	func sample_normal(_x: float, _z: float, _epsilon := 1.0) -> Vector3:
		return Vector3.UP


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var budget := DebrisBudget.new()
	world.add_child(budget)
	var rng := RandomNumberGenerator.new()
	rng.seed = 245
	var label := DamageFloat.spawn_world(world, 123, rng, 1.0, true)
	seed(1400)
	KillSparks.spawn(self, Vector3.ZERO)
	var fresh_roll := randi()
	seed(1400)
	KillSparks.spawn(self, Vector3.ZERO, true)
	_check(randi() == fresh_roll, "Duplicate spark suppression shifted combat rolls")
	seed(245)
	AerialExplosionVfx.spawn_chain_flash(self, Vector3.LEFT)
	var full_roll := randi()
	seed(245)
	AerialExplosionVfx.spawn_chain_flash(self, Vector3.LEFT * 1.2)
	_check(randi() == full_roll, "Merged flash shifted combat rolls")
	var spark: KillSparks
	var flash: AerialExplosionVfx
	var embers: ExplosionSparkVfx
	for child in world.get_children():
		if child is KillSparks:
			spark = child
		if child is AerialExplosionVfx:
			flash = child
		if child is ExplosionSparkVfx:
			embers = child
	_check(budget.chain_lights.active == 1, "Overlapping chain blasts should share one flash")
	_check(flash._flash_light.light_energy > flash.preset.light_energy, "Merged flash lost its light")
	var first_frame := flash._material
	flash._set_frame(1)
	_check(first_frame != flash._material and first_frame.get_shader_parameter("color_tex") == flash._color_textures[0],
		"Advancing an explosion overwrote another flash's frame")
	await create_timer(2.5).timeout
	_check(not label.visible and not label.is_in_group(DamageFloat.GROUP), "Label stayed active")
	_check(not spark.visible and not flash.visible and not flash.is_processing(), "VFX stayed active")
	var next := DamageFloat.spawn_world(world, 7, rng, 0.5)
	_check(next == label and next.visible and next.text == "7", "Label was not reused")
	_check(is_zero_approx(next.transparency), "Reused damage number stayed transparent")
	_check(next.modulate == DamageFloat.COLOR and next.outline_size == DamageFloat.OUTLINE_SIZE,
		"Critical styling leaked into a normal hit")
	seed(1400)
	KillSparks.spawn(self, Vector3.RIGHT)
	_check(randi() == fresh_roll, "Replayed sparks shifted combat rolls")
	seed(245)
	AerialExplosionVfx.spawn_chain_flash(self, Vector3.RIGHT)
	_check(randi() == full_roll, "Replayed explosion shifted combat rolls")
	_check(flash._material == first_frame, "Reused chain flash did not return to the first frame")
	_check(embers.visible and embers._burst.emitting and embers.global_position == Vector3.RIGHT,
		"Reused explosion sparks did not restart at the new impact")
	_check(spark.visible and spark.emitting and spark.global_position == Vector3.RIGHT, "Spark replay failed")
	_check(flash.visible and flash.is_processing() and flash._frame == 0.0, "Flipbook did not reset")
	_check(flash._flash_light.light_energy == flash.preset.light_energy, "Light did not reset")
	for i in 200:
		KillSparks.spawn(self, Vector3.LEFT * i)
		DamageFloat.spawn_world(world, 1, rng, 1.0)
	_check(budget.sparks.active == budget.sparks.limit, "Spark cap failed")
	_check(budget.numbers.active < budget.numbers.limit, "Missing reserve for critical hits")
	var control := RandomNumberGenerator.new()
	control.state = rng.state
	DamageFloat.spawn_world(world, 1, rng, 1.0)
	DamageFloat.roll_path(Vector3.ZERO, control, true)
	_check(rng.state == control.state, "Suppressed label changed the enemy RNG")
	_check(DamageFloat.spawn_world(world, 2, rng, 1.0, true) != null, "Missing critical number")
	for frame in 4:
		for i in 40:
			AerialExplosionVfx.spawn_chain_flash(self, Vector3(i * 4, 1, -20))
		await process_frame
	_check(budget.chain_lights.active == budget.chain_lights.limit, "Light budget failed")
	_check(budget.chain_billboards.active == budget.chain_billboards.limit, "Billboard budget failed")
	await _verify_ground_marks(budget)
	await create_timer(2.5).timeout
	_check(get_node_count_in_group(DamageFloat.GROUP) == 0, "Damage numbers failed to retire")
	for pool in [budget.numbers, budget.sparks, budget.chain_lights, budget.chain_billboards, budget.chain_embers]:
		_check(pool.active == 0, "An effect stayed active past its lifetime")
	await _verify_dust(world, budget)
	_verify_tesla(world)
	KillSparks.spawn(self, Vector3.UP)
	DamageFloat.spawn_world(world, 1, rng, 1.0)
	AerialExplosionVfx.spawn_chain_flash(self, Vector3.RIGHT)
	current_scene = null
	world.free()
	await create_timer(1.2).timeout
	_check(not is_instance_valid(spark) and not is_instance_valid(flash), "Effect survived world removal")
	if not _failed:
		print("Combat effect pool verification passed")
	quit(int(_failed))


func _verify_dust(world: Node3D, budget: DebrisBudget) -> void:
	var preset := SandParticleVfx.BurstPreset.HEAVY
	var pool := budget.dust_pool(preset)
	seed(117)
	SandImpactDust.spawn(self, Vector3.LEFT, null, preset, 2.0)
	var fresh_roll := randi()
	var first := world.get_child(-1) as SandImpactDust
	var amount := first._burst.amount
	await create_timer(first._burst.lifetime + SandParticleVfx.FREE_BUFFER_SEC + 0.1).timeout
	_check(not first.visible and pool.active == 0, "Dust emitter did not retire")
	seed(117)
	SandImpactDust.spawn(self, Vector3.RIGHT, null, preset)
	_check(randi() == fresh_roll, "Dust replay shifted combat rolls")
	_check(first.visible and first._burst.emitting and first._burst.amount == amount, "Dust replay lost particles")
	_check(first.scale.is_equal_approx(Vector3.ONE) and is_equal_approx(first.global_position.x, 1.0),
		"Reused dust kept the old position or scale")
	SandImpactDust.spawn(self, Vector3.ZERO, null, SandParticleVfx.BurstPreset.CLIMB)
	_check(world.get_child(-1) != first and first.visible, "Different presets stole a live dust emitter")


func _verify_tesla(world: Node3D) -> void:
	var start := Vector3(1, 2, -4)
	var end := Vector3(7, -3, 2)
	TeslaStrike.spawn(self, start)
	var vertical := world.get_child(-1) as TeslaStrike
	TeslaStrike.spawn_link(self, start, end)
	var link := world.get_child(-1) as TeslaStrike
	for i in 2:
		var rod := link.get_child(i) as MeshInstance3D
		var bolt := vertical.get_child(i) as MeshInstance3D
		_check(rod.mesh == bolt.mesh, "Tesla hop rebuilt the rod mesh")
		_check(rod.to_global(Vector3.DOWN * 0.5).is_equal_approx(start), "Tesla hop missed the start")
		_check(rod.to_global(Vector3.UP * 0.5).is_equal_approx(end), "Tesla hop missed the target")
		_check(bolt.to_global(Vector3.UP * 0.5).is_equal_approx(start + Vector3.UP * TeslaStrike.HEIGHT_M),
			"Tesla hop changed the sky bolt")


func _verify_ground_marks(budget: DebrisBudget) -> void:
	var preset := AerialExplosionVfx.DefaultPresetResource
	var terrain := TestDunes.new()
	var burn := GroundBurnDecalVfx.spawn_from_preset(self, Vector3.ZERO, preset, 1.0, terrain)
	await process_frame
	var arrays := burn._mesh.mesh.surface_get_arrays(0)
	_check(terrain.samples == 257, "Expected one center sample and a 16 x 16 height grid")
	_check(arrays[Mesh.ARRAY_INDEX].size() == 1350, "Scorch mesh lost triangles")
	terrain.free()
	for i in DebrisBudget.MAX_SCORCHES + 2:
		GroundBurnDecalVfx.spawn_from_preset(self, Vector3.RIGHT * i, preset)
	await process_frame
	_check(not is_instance_valid(burn), "Oldest mark should be retired")
	_check(budget._scorches.size() == DebrisBudget.MAX_SCORCHES, "Scorch cap failed")
