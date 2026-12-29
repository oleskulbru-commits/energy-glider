extends SceneTree

## Stress the caps, replay a pooled effect and check teardown during playback.
const RunRandom := preload("res://scripts/game/run_random.gd")
const CombatBonus := preload("res://scripts/game/combat_bonus.gd")

var _failed := false
var _bonus := CombatBonus.new()
var _wallet := VestigeWallet.new()
var _expected_combat := RandomNumberGenerator.new()
var _expected_loot := RandomNumberGenerator.new()


class TestDunes extends TerrainManager:
	var samples := 0

	func _ready() -> void:
		add_to_group(&"terrain_manager")
		set_process(false)

	func sample_height(x: float, z: float) -> float:
		samples += 1
		return 0.15 * sin(x) + z * 0.03

	func sample_normal(x: float, _z: float, _epsilon := 1.0) -> Vector3:
		return Vector3(-0.15 * cos(x), 1.0, -0.03).normalized()


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


# The controls never render anything. Check both the real outcomes and the
# stream positions so equal outcomes by chance cannot hide an extra draw.
func _check_gameplay_rolls(context: String) -> void:
	for i in 64:
		var extra := _expected_combat.randi_range(1, 100) <= 15
		var dodge := _expected_combat.randi_range(1, 100) <= 15
		var drop := VestigeDrop.should_drop(1, _wallet.dropped_count(1), _expected_loot.randf())
		_check(_bonus.extra_attack() == extra, context + " changed Double Trouble")
		_check((_bonus.incoming(10) == 0) == dodge, context + " changed Phantom")
		_check(VestigeDrop.try_from_corpse(self, Vector3.ZERO, Vector3.LEFT, null) == drop,
			context + " changed a Vestige drop")
		if _failed:
			return
	_check(RunRandom.combat.state == _expected_combat.state, context + " shifted combat rolls")
	_check(RunRandom.loot.state == _expected_loot.state, context + " shifted loot rolls")


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var budget := DebrisBudget.new()
	world.add_child(budget)
	world.add_child(_wallet)
	_bonus.activate(&"double_trouble", 0)
	_bonus.activate(&"phantom", 0)
	RunRandom.reseed(245)
	_expected_combat.state = RunRandom.combat.state
	_expected_loot.state = RunRandom.loot.state
	await _verify_warmup(budget)
	var label := DamageFloat.spawn_world(world, 123, 1.0, true)
	KillSparks.spawn(self, Vector3.ZERO)
	var active_effects := RunRandom.effects.state
	KillSparks.spawn(self, Vector3.ZERO, true)
	_check(RunRandom.effects.state == active_effects, "Suppressed sparks spent an effect seed")
	AerialExplosionVfx.spawn_chain_flash(self, Vector3.LEFT)
	_check_gameplay_rolls("Fresh explosion and sparks")
	AerialExplosionVfx.spawn_chain_flash(self, Vector3.LEFT * 1.2)
	_check_gameplay_rolls("Merged flash")
	var spark: KillSparks
	var flash: AerialExplosionVfx
	var embers: ExplosionSparkVfx
	for child in world.get_children():
		if child is KillSparks:
			spark = child
		if child is AerialExplosionVfx and child.visible:
			flash = child
		if child is ExplosionSparkVfx and child.visible:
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
	var next := DamageFloat.spawn_world(world, 7, 0.5)
	_check(next == label and next.visible and next.text == "7", "Label was not reused")
	_check(is_zero_approx(next.transparency), "Reused damage number stayed transparent")
	_check(next.modulate == DamageFloat.COLOR and next.outline_size == DamageFloat.OUTLINE_SIZE,
		"Critical styling leaked into a normal hit")
	KillSparks.spawn(self, Vector3.RIGHT)
	AerialExplosionVfx.spawn_chain_flash(self, Vector3.RIGHT)
	_check_gameplay_rolls("Reused explosion, sparks and label")
	_check(flash._material == first_frame, "Reused chain flash did not return to the first frame")
	_check(embers.visible and embers._burst.emitting and embers.global_position == Vector3.RIGHT,
		"Reused explosion sparks did not restart at the new impact")
	_check(spark.visible and spark.emitting and spark.global_position == Vector3.RIGHT, "Spark replay failed")
	_check(flash.visible and flash.is_processing() and flash._frame == 0.0, "Flipbook did not reset")
	_check(flash._flash_light.light_energy == flash.preset.light_energy, "Light did not reset")
	var numbers: Array[Label3D] = []
	for i in 200:
		KillSparks.spawn(self, Vector3.LEFT * i)
		var number := DamageFloat.spawn_world(world, 100 + i, 1.0)
		if number:
			numbers.append(number)
	_check(numbers.front().visible and not numbers.back().visible, "Large burst rebuilt all labels at once")
	_check(budget.sparks.active == budget.sparks.limit, "Spark cap failed")
	_check(budget.numbers.active < budget.numbers.limit, "Missing reserve for critical hits")
	active_effects = RunRandom.effects.state
	_check(DamageFloat.spawn_world(world, 1, 1.0) == null, "Normal label bypassed the reserve")
	_check(RunRandom.effects.state == active_effects, "Suppressed label rolled a path")
	var critical := DamageFloat.spawn_world(world, 2, 1.0, true)
	_check(critical != null and critical.visible and critical.text == "2", "Critical number was delayed")
	await create_timer(0.18).timeout
	for i in numbers.size():
		_check(numbers[i].visible and numbers[i].text == str(100 + i), "Delayed damage number lost its hit")
	for frame in 4:
		for i in 40:
			AerialExplosionVfx.spawn_chain_flash(self, Vector3(i * 4, 1, -20))
		await process_frame
	_check(budget.chain_lights.active == budget.chain_lights.limit, "Light budget failed")
	_check(budget.chain_billboards.active == budget.chain_billboards.limit, "Billboard budget failed")
	_check_gameplay_rolls("Saturated effect pools")
	await _verify_ground_marks(budget)
	await create_timer(2.5).timeout
	_check(get_node_count_in_group(DamageFloat.GROUP) == 0, "Damage numbers failed to retire")
	for pool in [budget.numbers, budget.sparks, budget.chain_lights, budget.chain_billboards, budget.chain_embers]:
		_check(pool.active == 0, "An effect stayed active past its lifetime")
	await _verify_dust(world, budget)
	_verify_tesla(world)
	KillSparks.spawn(self, Vector3.UP)
	# Unload with outstanding reveals. No callback should touch a freed label.
	for i in 32:
		DamageFloat.spawn_world(world, 500 + i, 1.0)
	AerialExplosionVfx.spawn_chain_flash(self, Vector3.RIGHT)
	var dunes := TestDunes.new()
	world.add_child(dunes)
	var unfinished := GroundBurnDecalVfx.spawn_from_preset(
		self, Vector3.ZERO, AerialExplosionVfx.DefaultPresetResource, 1.0, dunes
	)
	current_scene = null
	world.free()
	await create_timer(1.2).timeout
	_check(not is_instance_valid(unfinished), "Pending scorch survived world teardown")
	_check(not is_instance_valid(spark) and not is_instance_valid(flash), "Effect survived world removal")
	if not _failed:
		print("Combat effect pool verification passed")
	quit(int(_failed))


func _verify_warmup(budget: DebrisBudget) -> void:
	const Warmup := preload("res://scripts/vfx/combat_warmup.gd")
	var effects_state := RunRandom.effects.state
	var camera := root.get_camera_3d()
	await Warmup.run(root)
	await process_frame
	var pieces := EnemyHitFragmentVfx._ensure_kit_cache(CombatDrone.DRONE_FRAGMENT_KIT)
	_check(not pieces.is_empty(), "Drone fragment kit is empty")
	for piece in pieces:
		_check(piece.get("shape") is Shape3D, "Drone hit would have to cook a hull during combat")
	var count := get_node_count()
	await Warmup.run(root)
	await process_frame
	_check(not root.has_node("CombatWarmup") and root.get_camera_3d() == camera,
		"Warm-up changed the game camera or left a render target alive")
	_check(get_node_count() == count, "Repeated warm-up allocated duplicate nodes")
	var lights := budget.find_children("*", "OmniLight3D", true, false)
	_check(lights.size() == DebrisBudget.ExplosionLights.LIMIT, "Missing preallocated blast lights")
	for light in lights:
		_check(not light.visible and not light.is_processing(), "Warm-up left a blast light active")
	_check(get_node_count_in_group(&"drone_laser_light") == 0, "Warm-up lit the wind field")
	_check(RunRandom.effects.state == effects_state, "Warm-up advanced the effects RNG")
	for pool in [budget.goo, budget.shard_blood, budget.numbers, budget.chain_embers,
			budget.chain_lights, budget.chain_billboards]:
		_check(pool.active == 0 and not pool._idle.is_empty(), "Warm-up used an active slot")
		for effect in pool._idle:
			_check(not effect.visible and not effect.is_physics_processing() and not effect.is_processing(),
				"A preallocated effect started before combat")
			if effect is ExplosionSparkVfx:
				_check(not effect._burst.emitting, "Prepared chain embers started before combat")
	var first := budget.goo._idle.back() as CrawlerGoo
	CrawlerGoo.spawn(current_scene, budget, Vector3.ZERO, Vector3.LEFT, null, 1.0)
	_check(first.visible and first.is_physics_processing(), "Prepared spray did not start")
	first._physics_process(CrawlerGoo.FLIGHT_SEC)
	_check(not first.visible and budget.goo.active == 0, "Prepared spray did not retire")


func _verify_dust(world: Node3D, budget: DebrisBudget) -> void:
	var preset := SandParticleVfx.BurstPreset.MG
	var pool := budget.dust_pool(preset)
	var first := SandImpactDust.spawn(self, Vector3.LEFT, null, preset, 2.0,
		0.0, 0.0, Vector3.ZERO, SandParticleVfx.charger)
	var first_seed := first._burst.seed
	_check_gameplay_rolls("Fresh charger dust")
	_check(first._burst.get_instance_shader_parameter(&"sand_soil") == SandParticleVfx.charger.soil,
		"Charger should override the bullet colours")
	var charge_density: float = first._burst.get_instance_shader_parameter(&"density_scale")
	_check(is_equal_approx(charge_density, SandParticleVfx.charger.density),
		"Charger should override bullet density")
	var amount := first._burst.amount
	await create_timer(first._burst.lifetime + SandParticleVfx.FREE_BUFFER_SEC + 0.1).timeout
	_check(not first.visible and pool.active == 0, "Dust emitter did not retire")
	SandImpactDust.spawn(self, Vector3.RIGHT, null, preset)
	_check_gameplay_rolls("Reused bullet dust")
	_check(first._burst.seed != first_seed, "Reused dust repeated the same particle pattern")
	_check(first.visible and first._burst.emitting and first._burst.amount == amount, "Dust replay lost particles")
	_check(first._burst.get_instance_shader_parameter(&"sand_soil") == SandParticleVfx.bullet.soil
		and first._burst.get_instance_shader_parameter(&"sand_fines") == SandParticleVfx.bullet.dust,
		"Reused bullet dust kept the charger colours")
	_check(is_equal_approx(first._burst.get_instance_shader_parameter(&"density_scale"), SandParticleVfx.bullet.density)
		and SandParticleVfx.bullet.density < charge_density,
		"Reused bullet dust should be lighter than the charge")
	_check(first.scale.is_equal_approx(Vector3.ONE) and is_equal_approx(first.global_position.x, 1.0),
		"Reused dust kept the old position or scale")
	SandImpactDust.spawn(self, Vector3.ZERO, null, SandParticleVfx.BurstPreset.CLIMB)
	_check(world.get_child(-1) != first and first.visible, "Different presets stole a live dust emitter")
	var landing := SandImpactDust.spawn(self, Vector3.ZERO, null, SandParticleVfx.BurstPreset.LEAP_LANDING)
	var ring := landing._burst.process_material as ParticleProcessMaterial
	_check(landing._burst.local_coords and ring.emission_shape == ParticleProcessMaterial.EMISSION_SHAPE_RING
		and ring.radial_velocity_min > 0.0 and landing._burst.amount == 24
		and is_equal_approx(landing._burst.get_instance_shader_parameter(&"density_scale"), SandParticleVfx.leap_landing.density)
		and landing._burst.get_instance_shader_parameter(&"sand_soil") == SandParticleVfx.leaper.soil,
		"Leaper landings should expand along the surface using the heavy burst budget")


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


func _wait_for_scorch(mark: GroundBurnDecalVfx) -> bool:
	# Even a physics tick on every frame must advance at least one batch.
	for frame in 12:
		await process_frame
		if is_instance_valid(mark) and mark._mesh.mesh is ArrayMesh:
			return true
	_check(false, "Scorch did not finish within the frame budget")
	return false


func _verify_ground_marks(budget: DebrisBudget) -> void:
	var preset := AerialExplosionVfx.DefaultPresetResource
	var terrain := TestDunes.new()
	var burn := GroundBurnDecalVfx.spawn_from_preset(self, Vector3.ZERO, preset, 1.0, terrain)
	_check(terrain.samples == 1 and burn._mesh.mesh == null, "Impact built the entire scorch at once")
	if not await _wait_for_scorch(burn):
		return
	var arrays := burn._mesh.mesh.surface_get_arrays(0)
	_check(terrain.samples == 257, "Expected one center sample and a 16 x 16 height grid")
	_check(arrays[Mesh.ARRAY_INDEX].size() == 1350, "Scorch mesh lost triangles")
	_check_slope(burn, terrain)
	var contact := Vector3(3.0, 2.0, 5.0)
	var before := terrain.samples
	var small := GroundBurnDecalVfx.spawn_from_preset(
		self, contact, preset, AerialExplosionVfx.CHAIN_SCALE, terrain
	)
	if not await _wait_for_scorch(small):
		return
	var grid := small._mesh.mesh.surface_get_arrays(0)
	_check(terrain.samples - before == 50, "Chain scorch should use a center and 7 x 7 height grid")
	_check(grid[Mesh.ARRAY_INDEX].size() == 216, "Chain scorch lost triangles")
	_check_slope(small, terrain)
	# Player rockets hit a body above the sand and don't pass a terrain reference.
	current_scene.add_child(terrain)
	var count := budget._scorches.size()
	var blast := AerialExplosionVfx.spawn(self, contact, RocketBlast.explosion_preset())
	_check(blast.global_position.is_equal_approx(contact), "Fireball moved away from the missile hit")
	_check(budget._scorches.size() == count + 1, "Near-ground rocket failed to leave a scorch")
	var mark := budget._scorches.back() as GroundBurnDecalVfx
	if not await _wait_for_scorch(mark):
		return
	_check_slope(mark, terrain)
	AerialExplosionVfx.spawn(self, contact + Vector3.UP * 8.0, RocketBlast.explosion_preset())
	_check(budget._scorches.size() == count + 1, "An airborne hit burned the ground")
	# Two simultaneous marks share one budget. Force a busy render frame
	# followed by one without a tick, independently of the test frame rate.
	var first := GroundBurnDecalVfx.spawn_from_preset(self, contact, preset, 1.0, terrain)
	var second := GroundBurnDecalVfx.spawn_from_preset(self, Vector3.ZERO, preset, 1.0, terrain)
	before = terrain.samples
	budget._process(0.0)
	_check(terrain.samples == before, "Scorch sampled during the initial flash")
	budget._last_scorch_tick = Engine.get_physics_frames() - 1
	budget._process(0.0)
	var sampled := terrain.samples - before
	_check(sampled > 0 and sampled <= DebrisBudget.SCORCH_BATCH * DebrisBudget.SCORCH_TICK_BATCHES,
		"Overlapping impacts exceeded the shared physics-frame allowance or stalled")
	_check(first._mesh.mesh == null and second._mesh.mesh == null, "Partial scorch mesh became visible")
	before = terrain.samples
	budget._process(0.0)
	sampled = terrain.samples - before
	_check(sampled > 0 and sampled <= DebrisBudget.SCORCH_BATCH * DebrisBudget.SCORCH_IDLE_BATCHES,
		"Render-only frame failed to respect the shared scorch budget")
	terrain.free()
	await process_frame
	await process_frame
	_check(not is_instance_valid(second) and not budget.is_processing(), "A pending scorch survived lost terrain")
	for i in DebrisBudget.MAX_SCORCHES + 2:
		GroundBurnDecalVfx.spawn_from_preset(self, Vector3.RIGHT * i, preset)
	await process_frame
	_check(not is_instance_valid(burn), "Oldest mark should be retired")
	_check(budget._scorches.size() == DebrisBudget.MAX_SCORCHES, "Scorch cap failed")


func _check_slope(mark: GroundBurnDecalVfx, terrain: TestDunes) -> void:
	var lift := mark.global_basis.y * GroundBurnDecalVfx.GROUND_LIFT_M
	for vertex: Vector3 in mark._mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		var point := mark._mesh.to_global(vertex) - lift
		if not is_equal_approx(point.y, terrain.sample_height(point.x, point.z)):
			_check(false, "Scorch did not follow the dune slope")
			break
