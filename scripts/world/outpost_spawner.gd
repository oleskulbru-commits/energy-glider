class_name OutpostSpawner
extends Node3D

const UPGRADE_TOWER_SCENE := preload("res://scenes/world/upgrade_tower.tscn")
const BonusTowerPlannerScript := preload("res://scripts/game/bonus_tower_planner.gd")
const RIDGE_RADIUS_M := 30.0
const RIDGE_STEPS := 8

@export var terrain_manager_path: NodePath
## Only the campaign needs the hangar. The title screen also subclasses this spawner.
@export var home_tower_scene: PackedScene
@export var include_home := true
@export var include_bonus := true
## Z-only ridge search. Clamped to hub radius so the westbound line stays inside deposit/night hub.
@export var ridge_sample_radius_m := RIDGE_RADIUS_M
@export var ridge_sample_steps := RIDGE_STEPS


func _ready() -> void:
	call_deferred("_spawn_outposts")


func _spawn_outposts() -> void:
	var terrain := _get_terrain_manager()
	var origin := Vector3.ZERO
	if terrain != null:
		origin = Vector3(terrain.run_origin.x, 0.0, terrain.run_origin.y)

	var planned: Array[Dictionary] = []
	if include_home:
		planned.append({ "pos": origin, "is_home": true, "tower_index": 0 })

	var west_index := 1
	for offset_x in LevelLayout.tower_x_offsets_from_origin():
		var west := origin + Vector3(offset_x, 0.0, 0.0)
		planned.append({
			"pos": west,
			"is_home": false,
			"tower_index": west_index,
			"is_bonus": false,
			"source_level": west_index,
		})
		west_index += 1

	if include_bonus:
		var world_seed := LevelRun.world_seed()
		if world_seed < 0:
			world_seed = 42
			LevelRun.ensure(world_seed)
		for bonus in BonusTowerPlannerScript.plan(world_seed):
			var pos := origin + Vector3(float(bonus.x_offset), 0.0, float(bonus.z_offset))
			planned.append({
				"pos": _bonus_site(pos, terrain),
				"is_home": false,
				"tower_index": int(bonus.tower_index),
				"is_bonus": true,
				"source_level": int(bonus.source_level),
			})

	for entry in planned:
		_spawn_one(
			entry.pos as Vector3,
			terrain,
			bool(entry.is_home),
			int(entry.tower_index),
			bool(entry.get("is_bonus", false)),
			int(entry.get("source_level", 0))
		)


func _bonus_site(pos: Vector3, _terrain: TerrainManager) -> Vector3:
	return pos


func _spawn_one(
	approx: Vector3,
	terrain: TerrainManager,
	is_home: bool,
	tower_index: int,
	is_bonus: bool = false,
	source_level: int = 0
) -> void:
	var placed_xz := Vector2(approx.x, approx.z)
	if not is_home and not is_bonus:
		placed_xz = _pick_ridge_xz(approx, terrain)
	var scene := UPGRADE_TOWER_SCENE
	if is_home:
		# The campaign loads this with the world. Standalone spawners can still create a home.
		if home_tower_scene == null:
			home_tower_scene = load("res://scenes/world/home_tower.tscn")
		scene = home_tower_scene
	var tower := scene.instantiate() as UpgradeTower
	add_child(tower)
	tower.is_home = is_home
	tower.is_bonus = is_bonus
	tower.tower_index = tower_index
	tower.source_level = source_level if source_level > 0 else tower_index
	if terrain != null:
		tower.terrain_manager_path = tower.get_path_to(terrain)
		if terrain.relay_horizon != null:
			var horizon := tower.get_node("OutpostVisual/Horizon") as MeshInstance3D
			horizon.material_overlay = terrain.relay_horizon
	tower.global_position = Vector3(placed_xz.x, 0.0, placed_xz.y)
	tower.snap_to_terrain()


## Pick a high ridge near the planned spot, but keep X fixed and Z within hub reach.
## LevelProgress advances on planned west X — shifting X made the objective lag behind the mesh.
## Hub checks use full XZ distance; Z snap beyond HUB_RADIUS_M would miss deposit/night/hub UI.
func _pick_ridge_xz(approx: Vector3, terrain: TerrainManager) -> Vector2:
	return ridge_xz(approx, terrain, ridge_sample_radius_m, ridge_sample_steps)


static func ridge_xz(approx: Vector3, terrain: TerrainManager,
		search_radius := RIDGE_RADIUS_M, samples := RIDGE_STEPS) -> Vector2:
	var best := Vector2(approx.x, approx.z)
	if terrain == null:
		return best
	var radius := minf(search_radius, AntennaState.HUB_RADIUS_M)
	var best_h := terrain.sample_height(approx.x, approx.z)
	var steps := maxi(samples, 1)
	for i in steps:
		var t := 0.0
		if steps > 1:
			t = (float(i) / float(steps - 1)) * 2.0 - 1.0
		var z := approx.z + t * radius
		var h := terrain.sample_height(approx.x, z)
		if h > best_h:
			best_h = h
			best = Vector2(approx.x, z)
	return best


func _get_terrain_manager() -> TerrainManager:
	if terrain_manager_path != NodePath():
		return get_node_or_null(terrain_manager_path) as TerrainManager
	return get_parent().get_node_or_null("TerrainManager") as TerrainManager
