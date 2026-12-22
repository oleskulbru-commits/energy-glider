extends SceneTree

const RunRandom := preload("res://scripts/game/run_random.gd")
const CrawlerDeathBurstScript := preload("res://scripts/enemies/crawler_death_burst.gd")
const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const LEAPER := preload("res://scenes/enemies/leaper_pill.tscn")
const CHARGER := preload("res://scenes/enemies/crawler/charger_pill.tscn")

const EXPECTED_SHARDS := 4
var _failed := false


class Dune extends TerrainManager:
	func sample_height(x: float, _z: float) -> float:
		return 0.15 * x

	func sample_normal(_x: float, _z: float, _epsilon := 1.0) -> Vector3:
		return Vector3(-0.15, 1, 0).normalized()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var budget := DebrisBudget.new()
	world.add_child(budget)
	var combat_state := RunRandom.combat.state
	var loot_state := RunRandom.loot.state
	CrawlerDeathBurstScript.spawn(self, Transform3D.IDENTITY, Vector3(-2.0, 0.5, 0.0))
	_fail_unless(RunRandom.combat.state == combat_state and RunRandom.loot.state == loot_state,
		"Fracturing a crawler should leave combat and loot alone")
	await create_timer(0.05).timeout
	var bodies := _count_rigid_bodies(get_root())
	_fail_unless(
		bodies == EXPECTED_SHARDS,
		"Death burst should spawn %d rigid shard bodies (got %d)" % [EXPECTED_SHARDS, bodies]
	)
	var dune := Dune.new()
	var families := [
		UpgradeCatalog.FAMILY_RIFLE, UpgradeCatalog.FAMILY_SHOTGUN, UpgradeCatalog.FAMILY_ROCKET,
		UpgradeCatalog.FAMILY_TESLA, UpgradeCatalog.FAMILY_LASER,
	]
	for family in families:
		var pill := CRAWLER.instantiate() as SwarmPill
		world.add_child(pill)
		pill.configure(dune, null)
		var before := budget.goo.active
		pill.take_damage(1, Vector3.RIGHT, false, 0.0, family)
		_fail_unless(budget.goo.active == before + 1, "Missing hit spray from %s" % family)
		pill.take_damage(1, Vector3.RIGHT, false, 0.0, family)
		_fail_unless(budget.goo.active == before + 1, "Stacked sprays on one tick from %s" % family)
		pill.take_damage(9999, Vector3.RIGHT, false, 0.0, family)
		_fail_unless(pill.death_sparks_emitted and budget.goo.active == before + 2,
				"Hit cooldown should not suppress the death burst from %s" % family)
	_fail_unless(budget.sparks.active == 0, "Crawler kills should not emit gold sparks")
	var marks := 0
	for node in world.get_children():
		if node is CrawlerGoo and node._mark.visible:
			marks += 1
			_fail_unless(node.global_basis.y.is_equal_approx(dune.sample_normal(0, 0)),
					"Goo should follow the slope")
	_fail_unless(marks == families.size(), "Only ground kills should leave marks")
	await create_timer(0.4, false).timeout
	_fail_unless(budget.goo.active == marks + 1, "Hit sprays should expire before death bursts")
	var charger := ChargerPill.new()
	world.add_child(charger)
	var target := Node3D.new()
	world.add_child(target)
	target.position = Vector3.RIGHT * 20.0
	charger.configure(dune, target, 0.0)
	charger.take_damage(1)
	_fail_unless(budget.goo.active == marks + 2, "Charger should spray goo")
	var other := SwarmPill.new()
	world.add_child(other)
	other.take_damage(1)
	_fail_unless(budget.goo.active == marks + 2, "Other damage recipients should not spray goo")
	await create_timer(0.17, false).timeout
	charger.take_damage(1)
	_fail_unless(budget.goo.active == marks + 3, "A later hit should spray again")
	combat_state = RunRandom.combat.state
	loot_state = RunRandom.loot.state
	for i in budget.goo.limit:
		CrawlerGoo.spawn_hit(charger, Vector3.UP, 1.0)
	_fail_unless(budget.goo.active == budget.goo.limit / 2, "No space reserved for death bursts")
	for i in budget.goo.limit:
		CrawlerGoo.spawn(world, budget, Vector3.ZERO, Vector3.LEFT, null, 1.0)
	_fail_unless(RunRandom.combat.state == combat_state and RunRandom.loot.state == loot_state,
		"Hit and death sprays shifted gameplay rolls")
	_fail_unless(budget.goo.active == budget.goo.limit, "Splash pool limit failed")
	await create_timer(3.2, false).timeout
	_fail_unless(budget.goo.active == 0, "Goo failed to retire")
	_verify_scaled_sprays(world, dune, target, budget)
	await create_timer(3.2, false).timeout
	_fail_unless(budget.goo.active == 0, "Leaper or charger left an active spray")
	CrawlerGoo.spawn(world, budget, Vector3.ZERO, Vector3.LEFT, null, 1.0)
	for node in world.get_children():
		if node is CrawlerGoo and node.visible:
			_fail_unless(node._drops.visible and not node._mark.visible and
					not node._drops.get_instance_shader_parameter(&"airborne"), "Stale state after reuse")
	current_scene = null
	world.free()
	dune.free()
	if not _failed:
		print("Crawler death burst verified with %d rigid bodies and all weapon families." % bodies)
	quit(int(_failed))


func _verify_scaled_sprays(world: Node3D, dune: Dune, target: Node3D, budget: DebrisBudget) -> void:
	var largest := CrawlerGoo.STAIN_DIAMETER_M * ChargerPill.CRAWLER_VISUAL_SCALE_MULT
	_fail_unless(CrawlerGoo.STAIN.get_width() >= roundi(largest * 24.0),
			"The charger stain needs enough source detail at full spread")
	_fail_unless(ProjectSettings.get_setting("rendering/textures/decals/filter") ==
			RenderingServer.DECAL_FILTER_NEAREST, "Stains should use nearest filtering")
	for scene in [CHARGER, LEAPER]:
		var pill := scene.instantiate() as SwarmPill
		world.add_child(pill)
		pill.configure(dune, target, 0.0)
		var size := LeaperPill.LEAPER_SIZE_MULT if pill is LeaperPill else ChargerPill.CRAWLER_VISUAL_SCALE_MULT
		var before := budget.goo.active
		pill.take_damage(1, Vector3.ZERO, false, 0.0, UpgradeCatalog.FAMILY_LASER)
		pill.take_damage(1)
		_fail_unless(budget.goo.active == before + 1, "Expected a single hit spray")
		pill._physics_process(0.13)
		pill.take_damage(1)
		_fail_unless(budget.goo.active == before + 2, "Hit spray cooldown did not clear")
		pill.take_damage(9999, Vector3.RIGHT, false, 0.0, UpgradeCatalog.FAMILY_SHOTGUN)
		_fail_unless(pill.death_sparks_emitted and budget.goo.active == before + 3,
				"Death burst should replace generic kill sparks")
		var hits := 0
		var kills := 0
		for effect in world.get_children():
			if not effect is CrawlerGoo or not effect.visible:
				continue
			if is_equal_approx(effect._drops.scale.x, size * 0.59) and not effect._mark.visible:
				hits += 1
			if is_equal_approx(effect._drops.scale.x, size) and effect._mark.visible:
				kills += 1
				var diameter := CrawlerGoo.STAIN_DIAMETER_M * size
				_fail_unless(is_equal_approx(effect._diameter, diameter),
						"Rounding the texture size should not change the stain footprint")
				_fail_unless(effect._mark.texture_albedo.get_width() == roundi(diameter * 24.0),
						"Stains should follow the same 24 texels per metre as the spray")
		_fail_unless(hits == 2 and kills == 1, "Spray scale did not match %s" % scene.resource_path)
	var jumper := LEAPER.instantiate() as LeaperPill
	world.add_child(jumper)
	jumper.configure(dune, target)
	jumper.leap_state = LeaperPill.LeapState.LEAP
	jumper.position.y = 8.0
	var torso := jumper.hit_center()
	jumper.take_damage(9999)
	var found := false
	for effect in world.get_children():
		if effect is CrawlerGoo and effect.visible and effect._drops.get_instance_shader_parameter(&"airborne"):
			found = effect.global_position.is_equal_approx(torso) and not effect._mark.visible
	_fail_unless(found, "Mid-leap deaths should burst at the torso with no ground mark")


func _count_rigid_bodies(node: Node) -> int:
	var count := 0
	if node is RigidBody3D:
		count += 1
	for child in node.get_children():
		count += _count_rigid_bodies(child)
	return count


func _fail_unless(condition: bool, message: String) -> void:
	if condition:
		return
	push_error(message)
	_failed = true
