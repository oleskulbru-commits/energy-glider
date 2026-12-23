class_name DroneDeathBurst
extends Node3D

## Body + weapon module physics debris when a combat drone dies.

const RunRandom := preload("res://scripts/game/run_random.gd")
const DebrisBudgetScript := preload("res://scripts/game/debris_budget.gd")
const SceneUtilScript := preload("res://scripts/util/scene_util.gd")
const CrawlerDebrisSandScript := preload("res://scripts/enemies/crawler_debris_sand.gd")
const DroneDebrisThrusterVfxScript := preload("res://scripts/enemies/drone_debris_thruster_vfx.gd")
const DroneDebrisSparkVfxScript := preload("res://scripts/enemies/drone_debris_spark_vfx.gd")
const DroneDebrisFlameVfxScript := preload("res://scripts/enemies/drone_debris_flame_vfx.gd")
const DroneDamageSparkVfxScript := preload("res://scripts/vfx/drone_damage_spark_vfx.gd")
const SandParticleVfxScript := preload("res://scripts/vfx/sand_particle_vfx.gd")
const CameraImpactShakeScript := preload("res://scripts/player/camera_impact_shake.gd")

const BODY_PIECE_PATH := NodePath("Body/Body")
const WEAPON_PIECE_PATH := NodePath("Body/CSGCylinder3D/Weapon_Pivot/WeaponModule")

const LIFETIME_SEC := 3.0
const IMPULSE_MIN := 3.0
const IMPULSE_MAX := 10.0
const UP_IMPULSE := 2.5
const TORQUE_MAX := 8.0
const MIN_MESH_VOLUME := 0.00008

const DEBRIS_COLLISION_LAYER := 1
const DEBRIS_COLLISION_MASK := 1

var _terrain: TerrainManager
var _spark_color: Color = DroneDamageSparkVfxScript.DEFAULT_EMBER_COLOR
var _budget: DebrisBudgetScript


static func spawn(
	tree: SceneTree,
	drone_xf: Transform3D,
	visual: Node3D,
	hit_pos: Vector3,
	terrain: TerrainManager = null,
	spark_color: Color = DroneDamageSparkVfxScript.DEFAULT_EMBER_COLOR
) -> Node3D:
	if tree == null or visual == null:
		return null
	var parent := SceneUtilScript.world_parent(tree)
	if parent == null:
		return null
	var wrapper = load("res://scripts/enemies/drone_death_burst.gd").new()
	parent.add_child(wrapper)
	wrapper.global_transform = drone_xf
	wrapper._terrain = terrain
	wrapper._spark_color = spark_color
	wrapper._budget = DebrisBudgetScript.find_in_tree(tree)
	wrapper._spawn_pieces(visual, hit_pos)
	CameraImpactShakeScript.request(tree, drone_xf.origin, 0.25, 15.0)
	wrapper._schedule_cleanup()
	return wrapper


func get_debris_bodies() -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	for child in get_children():
		if child is RigidBody3D:
			out.append(child as RigidBody3D)
	return out


func _spawn_pieces(visual: Node3D, hit_pos: Vector3) -> void:
	var body_piece := visual.get_node_or_null(BODY_PIECE_PATH) as Node3D
	var weapon_piece := visual.get_node_or_null(WEAPON_PIECE_PATH) as Node3D
	if body_piece != null:
		_promote_piece(body_piece, hit_pos)
	if weapon_piece != null:
		_promote_piece(weapon_piece, hit_pos)
	if get_child_count() == 0:
		push_warning("DroneDeathBurst: no debris pieces spawned from visual")


func _promote_piece(piece_root: Node3D, hit_pos: Vector3) -> void:
	var thruster_streaks := piece_root.find_child("ThrusterStreaks", true, false) as Node3D
	var hover_streaks := piece_root.find_child("HoverStreaks", true, false) as Node3D
	if hover_streaks != null:
		hover_streaks.visible = false

	var mesh_entries := _collect_mesh_entries(piece_root)
	if mesh_entries.is_empty():
		return
	if _budget != null and _budget.request_spawn(1, DebrisBudgetScript.Priority.DEATH_BURST) <= 0:
		return

	var body := RigidBody3D.new()
	body.collision_layer = DEBRIS_COLLISION_LAYER
	body.collision_mask = DEBRIS_COLLISION_MASK
	body.gravity_scale = 1.0
	body.continuous_cd = true
	body.contact_monitor = true
	body.max_contacts_reported = 1
	add_child(body)
	body.global_transform = piece_root.global_transform

	for entry in mesh_entries:
		var mesh_inst: MeshInstance3D = entry.inst
		var mesh: Mesh = mesh_inst.mesh
		if mesh == null:
			continue
		if mesh.get_aabb().size.length_squared() < MIN_MESH_VOLUME:
			continue
		var copy := _duplicate_mesh(mesh_inst)
		copy.transform = entry.local_xf
		body.add_child(copy)
		var collision := _collision_for_mesh(mesh)
		collision.transform = entry.local_xf
		body.add_child(collision)

	if body.get_child_count() == 0:
		body.queue_free()
		return
	if _budget != null:
		_budget.register(body, DebrisBudgetScript.Priority.DEATH_BURST)

	if thruster_streaks != null:
		thruster_streaks.reparent(body, true)
		DroneDebrisThrusterVfxScript.attach(body, thruster_streaks)

	DroneDebrisSparkVfxScript.attach(body, _spark_color)
	DroneDebrisFlameVfxScript.attach(body, 1.0)

	_apply_burst_impulse(body, hit_pos)
	CrawlerDebrisSandScript.attach(body, _terrain, SandParticleVfxScript.BurstPreset.DEATH)


func _collect_mesh_entries(piece_root: Node3D) -> Array:
	var out: Array = []
	_collect_mesh_entries_recursive(piece_root, piece_root, out)
	return out


func _collect_mesh_entries_recursive(node: Node, piece_root: Node3D, out: Array) -> void:
	if node is MeshInstance3D:
		var mesh_inst := node as MeshInstance3D
		if mesh_inst.mesh != null and not _should_skip_debris_mesh(mesh_inst, piece_root):
			out.append({
				"inst": mesh_inst,
				"local_xf": piece_root.global_transform.affine_inverse() * mesh_inst.global_transform,
			})
	for child in node.get_children():
		_collect_mesh_entries_recursive(child, piece_root, out)


func _should_skip_debris_mesh(mesh_inst: MeshInstance3D, piece_root: Node3D) -> bool:
	var node: Node = mesh_inst
	while node != null and node != piece_root:
		var node_name := node.name
		if node_name == "ThrusterStreaks" or node_name == "HoverStreaks":
			return true
		if node is OmniLight3D:
			return true
		node = node.get_parent()
	return false


func _duplicate_mesh(source: MeshInstance3D) -> MeshInstance3D:
	var copy := MeshInstance3D.new()
	copy.mesh = source.mesh
	for surface_idx in source.get_surface_override_material_count():
		var mat := source.get_surface_override_material(surface_idx)
		if mat != null:
			copy.set_surface_override_material(surface_idx, mat)
	if source.material_override != null:
		copy.material_override = source.material_override
	return copy


func _collision_for_mesh(mesh: Mesh) -> CollisionShape3D:
	var shape_node := CollisionShape3D.new()
	var shape: Shape3D = mesh.create_convex_shape(true, false)
	if shape == null:
		shape = mesh.create_trimesh_shape()
	shape_node.shape = shape
	return shape_node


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
