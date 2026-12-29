extends SceneTree

## Run with --headless --fixed-fps 60 --script res://scripts/test/verify_badlands_enemy_clearance.gd
## One rebased campaign tile with a hollow, 30 m high rock over flat sand.
const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
const Stream := preload("res://scripts/enemies/campaign_spawner.gd")
const ROCK := Vector3(-800, 0, 128)

class FlatCampaign extends Campaign:
	func _ready() -> void:
		set_process(false)

	func sample_height(_x: float, _z: float) -> float:
		return 0.0

	func sample_normal(_x: float, _z: float, _epsilon := 1.0) -> Vector3:
		return Vector3.UP

class Tile extends Campaign.Badlands:
	func _ready() -> void:
		set_process(false)

class Wave extends Stream:
	var rider: Node3D

	func _track_body() -> Node3D:
		return rider

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _run() -> void:
	var terrain := FlatCampaign.new()
	root.add_child(terrain)
	var field := Tile.new()
	field.position.x = -1024.0
	terrain.add_child(field)
	terrain._columns[-4] = field
	var rock := StaticBody3D.new()
	field.add_child(rock)
	rock.global_position = ROCK + Vector3.UP * 14.0
	var shape := CollisionShape3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(40, 32, 40)
	shape.shape = mesh.create_trimesh_shape()
	rock.add_child(shape)
	field._active_chunks[Vector2i.ZERO] = rock
	rock.set_meta("collision_pending", true)
	var stream := Wave.new()
	stream.rider = Node3D.new()
	terrain.add_child(stream.rider)
	terrain.add_child(stream)
	stream.set_physics_process(false)
	stream._terrain = terrain
	await physics_frame

	# A queued wave must survive the collision handoff without skipping or
	# duplicating any type, including a gunner with a different flight path.
	stream.rider.global_position = ROCK + Vector3.RIGHT * CombatDrone.SPAWN_AHEAD_M
	for kind in [Stream.DroneType.LASER, Stream.DroneType.MISSILE, Stream.DroneType.MACHINE_GUN]:
		stream._drone_spawn_plan.append(Stream.DroneSpawnSlot.new(kind, 0.0))
	var rolls := stream._rng.state
	stream._try_spawn_next_drone_slot(5)
	_check(stream._active_drones.is_empty() and stream._drones_spawned_in_level == 0
			and rolls == stream._rng.state, "Spawned or consumed a slot on an unfinished chunk")
	rock.set_meta("collision_pending", false)
	stream._try_spawn_next_drone_slot(5)
	_check(stream._active_drones.size() == 3 and stream._drones_spawned_in_level == 3,
			"Deferred wave did not spawn in full")
	for drone: CombatDrone in stream._active_drones:
		_check(drone.global_position.y >= 37.9, "Drone was configured below the cliff top")
		if drone is MachineGunDrone:
			drone._phase = MachineGunDrone.FlyPhase.CHARGE
		drone.global_position = ROCK + Vector3(22, 8, 0)
		drone._snap_to_cruise_height(false, 1.0 / 60.0)
		_check(drone.global_position.y > 33.0, "Drone flank entered rock with the center in open air")
		drone.global_position = ROCK + Vector3(0, 0, 60)
		drone._snap_to_cruise_height(true, 0.0)
		_check(is_equal_approx(drone.global_position.y, CombatDrone.CRUISE_HEIGHT_M),
				"Open sand changed the normal cruise height")

	# The rider is still in Dunes but the next spawn is in Badlands.
	stream.rider.global_position = ROCK + Vector3.RIGHT * 60.0
	for scene in [stream._crawler_scene, Stream.ChargerPillScene, Stream.LeaperPillScene]:
		stream._spawn_one(stream.rider, Vector2(60, 60), 0.0, 8.0, 5, scene)
	stream._spawn_night_scarab(stream.rider, Vector2(60, 60), 0.0)
	_check(stream._active.is_empty(), "Buried ground spawn across a biome boundary")
	stream.rider.global_position.z += 60.0
	stream._spawn_one(stream.rider, Vector2(60, 60), 0.0, 8.0, 5, stream._crawler_scene)
	_check(stream._active.size() == 1, "Clear sand rejected a crawler")
	_check_guards(terrain, rock)
	terrain.queue_free()
	await process_frame
	print("Badlands enemy clearance ", "failed" if failed else "passed")
	quit(1 if failed else 0)


func _check_guards(terrain: TerrainManager, rock: Node3D) -> void:
	# The first guard's ring position is inside the rock for every radius.
	var tower := UpgradeTower.new()
	tower.is_bonus = true
	tower.source_level = 4
	tower.tower_index = BonusTowerPlanner.index_for_level(4)
	tower.position = ROCK + Vector3.LEFT * 36.0
	terrain.add_child(tower)
	var guards := BonusTowerGarrison.new()
	guards._terrain = terrain
	terrain.add_child(guards)
	var camp := {"spawned": false, "cleared": false, "units": []}
	rock.set_meta("collision_pending", true)
	guards._spawn_camp(tower, camp)
	_check(not camp.spawned and not camp.cleared and camp.units.is_empty(), "Partially loaded garrison")
	rock.set_meta("collision_pending", false)
	guards._spawn_camp(tower, camp)
	_check(camp.spawned and camp.units.size() >= 6, "Blocked guard reduced the camp size")
	for guard: SwarmPill in camp.units:
		var offset := guard.global_position - ROCK
		_check(absf(offset.x) > 20.0 or absf(offset.z) > 20.0, "Guard placed inside a cliff")
