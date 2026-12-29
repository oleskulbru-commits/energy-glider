class_name CrawlerDeathBurst
extends Node3D

## One-shot fractured crawler shards driven by physics.

const RunRandom := preload("res://scripts/game/run_random.gd")
const FRACTURED_SCENE := preload(
	"res://assets/3dmodels/enemies/crawler/crawler_fractured_v001.glb"
)
const DebrisBudgetScript := preload("res://scripts/game/debris_budget.gd")
const SceneUtilScript := preload("res://scripts/util/scene_util.gd")
const CrawlerDebrisSandScript := preload("res://scripts/enemies/crawler_debris_sand.gd")
const Goo := preload("res://scripts/vfx/crawler_goo.gd")
const ShardBlood := preload("res://scripts/vfx/shard_blood.gd")
const CameraImpactShakeScript := preload("res://scripts/player/camera_impact_shake.gd")
const UpgradeCatalogScript := preload("res://scripts/game/upgrade_catalog.gd")

const LIFETIME_SEC := 3.0
const IMPULSE_MIN := 5.0
const IMPULSE_MAX := 16.0
const UP_IMPULSE := 4.0
const TORQUE_MAX := 10.0
const MIN_MESH_VOLUME := 0.00008
# Measure at crawler scale so the same legs and torso pieces bleed on chargers.
const MIN_BLEED_LENGTH_M := 1.1

class Piece:
	var transform: Transform3D
	var mesh: Mesh
	var shape: Shape3D
	var bleeds: bool
	var surfaces: Array[Material] = []


static var _pieces: Array[Piece] = []


## Extract immutable resources once, before combat. Never keep scene nodes alive.
static func warmup() -> void:
	Goo.warmup()
	if not _pieces.is_empty():
		return
	var model := FRACTURED_SCENE.instantiate() as Node3D
	model.scale = Vector3.ONE
	_cache_pieces(model, Transform3D.IDENTITY)
	model.free()


static func _cache_pieces(node: Node, parent_transform: Transform3D) -> void:
	var local := parent_transform
	if node is Node3D:
		local *= node.transform
	if node is MeshInstance3D and node.mesh != null and _is_shard_mesh_name(node.name):
		var part := Piece.new()
		part.mesh = node.mesh
		part.transform = local
		var bounds := local * part.mesh.get_aabb()
		part.bleeds = bounds.get_longest_axis_size() * CrawlerScaleUtil.death_burst_scale() >= MIN_BLEED_LENGTH_M
		part.shape = part.mesh.create_convex_shape(true, false)
		if part.shape == null:
			part.shape = part.mesh.create_trimesh_shape()
		for i in node.get_surface_override_material_count():
			part.surfaces.append(node.get_surface_override_material(i))
		_pieces.append(part)
	for child in node.get_children():
		_cache_pieces(child, local)


static func spawn(
	tree: SceneTree,
	xf: Transform3D,
	hit_pos: Vector3,
	scale: float = CrawlerScaleUtil.death_burst_scale(),
	terrain: TerrainManager = null,
	weapon_family: StringName = &"",
	max_shards: int = 4,
	priority: DebrisBudgetScript.Priority = DebrisBudgetScript.Priority.DEATH_BURST,
	shell: Material = null
) -> void:
	if tree == null:
		return
	var parent := SceneUtilScript.world_parent(tree)
	if parent == null:
		return
	var budget := DebrisBudgetScript.find_in_tree(tree)
	var size := scale / CrawlerScaleUtil.death_burst_scale()
	warmup()
	var count := mini(max_shards, _pieces.size())
	if budget != null:
		count = budget.request_spawn(count, priority)
	if count > 0:
		var pieces: Array[Piece] = _pieces.duplicate()
		var wrapper := CrawlerDeathBurst.new()
		parent.add_child(wrapper)
		wrapper.global_transform = xf
		var sand := UpgradeCatalogScript.weapon_causes_debris_sand(weapon_family)
		# Sample only the pieces we can show, without replacement.
		for i in count:
			var index := RunRandom.effects.randi_range(i, pieces.size() - 1)
			var piece: Piece = pieces[index]
			pieces[index] = pieces[i]
			var body := wrapper._spawn_shard(piece, hit_pos, scale, sand, terrain, shell)
			if not body:
				continue
			if budget:
				budget.register(body, priority)
			if piece.bleeds:
				_spray_from_shard(parent, body, piece.mesh.get_aabb(), size, budget)
		wrapper._schedule_cleanup()
	Goo.spawn(parent, budget, xf.origin, hit_pos, terrain, size)
	CameraImpactShakeScript.request(tree, xf.origin, 0.25, 15.0)


static func _spray_from_shard(
	parent: Node, body: RigidBody3D, bounds: AABB, size: float, budget: DebrisBudget
) -> void:
	var pool := budget.shard_blood if budget else null
	var spray: ShardBlood
	if pool:
		spray = pool.acquire(parent, ShardBlood.new) as ShardBlood
	else:
		spray = ShardBlood.new()
		parent.add_child(spray)
	if spray:
		spray.start(body, bounds, size, pool)


static func _is_shard_mesh_name(name: String) -> bool:
	if name.begins_with("Crawler_Fractured_cell") or name.begins_with("Crawler_Pieces"):
		return true
	# Fractured export: Crawler_Model_001, Crawler_Model_002, ... (not living Crawler_Model).
	return name.begins_with("Crawler_Model_")


func _spawn_shard(
	part: Piece, hit_pos: Vector3, size: float, sand: bool, terrain: TerrainManager, shell: Material
) -> RigidBody3D:
	if part.mesh.get_aabb().size.length_squared() < MIN_MESH_VOLUME:
		return null
	var body := DebrisBudgetScript.create_body()
	body.continuous_cd = true
	if sand:
		body.contact_monitor = true
		body.max_contacts_reported = 1

	var visual := MeshInstance3D.new()
	visual.mesh = part.mesh
	for i in part.surfaces.size():
		if part.surfaces[i] != null:
			visual.set_surface_override_material(i, part.surfaces[i])
	# Fractured pieces keep the living shell's UVs. Both sizes share the cached meshes.
	if shell:
		visual.set_surface_override_material(0, shell)
	body.add_child(visual)
	var collision := CollisionShape3D.new()
	collision.shape = part.shape
	body.add_child(collision)
	body.transform = part.transform.scaled(Vector3.ONE * size)
	add_child(body)
	_apply_burst_impulse(body, hit_pos)
	if sand:
		CrawlerDebrisSandScript.attach(body, terrain)
	return body


func _apply_burst_impulse(body: RigidBody3D, hit_pos: Vector3) -> void:
	var rng := RunRandom.effects
	var origin := hit_pos
	if origin == Vector3.ZERO:
		origin = body.global_position
	var dir := body.global_position - origin
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		dir = Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))
	dir = dir.normalized()
	var strength := rng.randf_range(IMPULSE_MIN, IMPULSE_MAX)
	var impulse := dir * strength + Vector3.UP * UP_IMPULSE
	body.apply_central_impulse(impulse)
	body.apply_torque_impulse(
		Vector3(
			rng.randf_range(-TORQUE_MAX, TORQUE_MAX),
			rng.randf_range(-TORQUE_MAX, TORQUE_MAX),
			rng.randf_range(-TORQUE_MAX, TORQUE_MAX)
		)
	)


func _schedule_cleanup() -> void:
	var timer := get_tree().create_timer(LIFETIME_SEC)
	timer.timeout.connect(queue_free)
