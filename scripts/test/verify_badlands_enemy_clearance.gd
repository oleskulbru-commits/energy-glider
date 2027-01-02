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
	# A wall anchored across the seam can extend onto a finished tile.
	var neighbor := Node3D.new()
	field.add_child(neighbor)
	field._active_chunks[Vector2i(0, 1)] = neighbor
	neighbor.set_meta("collision_pending", true)
	stream.rider.global_position.z += 106.0
	stream._try_spawn_next_drone_slot(5)
	_check(stream._active_drones.is_empty() and stream._drones_spawned_in_level == 0
			and rolls == stream._rng.state, "Spawned before the adjacent cliff was ready")
	stream.rider.global_position.z -= 106.0
	neighbor.set_meta("collision_pending", false)
	field._active_chunks[Vector2i(0, -1)] = neighbor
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
	_check_flight(stream, neighbor)
	_check_cover(stream, rock)
	_check_guards(terrain, rock)
	terrain.queue_free()
	await process_frame
	print("Badlands enemy clearance ", "failed" if failed else "passed")
	quit(1 if failed else 0)


func _check_flight(stream: Wave, neighbor: Node3D) -> void:
	var step := 1.0 / 60.0
	var space := stream.get_world_3d().direct_space_state
	var probe := PhysicsShapeQueryParameters3D.new()
	var hull := SphereShape3D.new()
	hull.radius = CombatDrone.HULL_RADIUS_M
	probe.shape = hull
	probe.collision_mask = 1
	stream.rider.global_position = ROCK + Vector3(400, 0, -60)
	for drone: CombatDrone in stream._active_drones:
		var gun := drone as MachineGunDrone
		drone.global_position = ROCK + Vector3(-25, 8, 0)
		drone.repel_from_shield(drone.global_position + Vector3.LEFT)
		drone._physics_process(step)
		_check(drone.global_position.x <= ROCK.x - 24.8, "Shield knocked a drone into rock")
		drone._shield_velocity = Vector3.ZERO
		# A stalled unit must also recover when a mesh streams around it.
		drone.global_position = ROCK + Vector3.UP * 8.0
		drone._stun_left = 0.2
		drone._physics_process(step)
		_check(drone.global_position.y >= 37.9, "Stunned drone remained buried")
		drone._stun_left = 0.0
		# Both endpoints are clear, but a single step would tunnel through the cliff.
		drone.global_position = ROCK + Vector3(-40, 8, 0)
		drone._advance_flight(Vector3.RIGHT * 68.0, step)
		_check(drone.global_position.x < ROCK.x - 24.0, "Drone skipped through a whole cliff")
		drone.global_position = ROCK + Vector3(0, 8, 60)
		drone._snap_to_cruise_height(true)
		if gun:
			gun._phase = MachineGunDrone.FlyPhase.ALIGN
			gun._hold_x = ROCK.x
		neighbor.set_meta("collision_pending", true)
		var waiting := drone.global_position
		drone._advance_flight(Vector3.FORWARD, step)
		_check(drone.global_position == waiting, "Drone entered an unfinished cliff")
		neighbor.set_meta("collision_pending", false)
		for tick in 200:
			var start := drone.global_position
			if gun:
				gun._physics_process(step)
			else:
				drone._advance_flight(Vector3.FORWARD * 0.9, step)
			probe.transform = Transform3D(Basis.IDENTITY, start)
			probe.motion = drone.global_position - start
			_check(probe.motion.y <= CombatDrone.CLIFF_CLIMB_MPS * step + 0.001,
					"Drone jumped up the face instead of climbing")
			_check(space.cast_motion(probe)[0] == 1.0, "Drone crossed rock between frames")
			if drone.global_position.z <= ROCK.z - 40.0:
				break
		_check(drone.global_position.z <= ROCK.z - 40.0, "Drone stalled at a cliff")


func _check_cover(stream: Wave, rock: Node3D) -> void:
	var laser := stream._active_drones[0] as LaserDrone
	var missile := stream._active_drones[1] as MissileDrone
	var gun := stream._active_drones[2] as MachineGunDrone
	var sight := laser.get_node("LaserOptics/TargetingBeam") as MeshInstance3D
	var rider := stream.rider
	var step := 1.0 / 60.0
	# The drone is in Badlands, the rider just across the boundary in Dunes.
	rider.global_position = ROCK + Vector3(60, 1, 0)
	laser.global_position = ROCK + Vector3(0, 8, 0)
	laser._update_weapons(step)
	_check(not laser._telegraph_armed, "Laser acquired from inside a hollow cliff")
	laser.reset_garrison_weapons()
	laser.global_position = ROCK + Vector3(-60, 8, 0)
	laser._update_weapons(step)
	_check(not laser._telegraph_armed and not sight.visible and not laser._ground_reticle_active,
			"Laser acquired the rider through a cliff")
	laser.reset_garrison_weapons()
	# The hull sees over the lip, but the cannon hangs below it.
	laser.global_position.y = 30.15
	rider.global_position.y = 30.15
	_check(WeaponTargeting.has_line_of_sight(laser.global_position, rider),
			"Expected the center ray to clear the lip")
	laser._update_weapons(step)
	_check(not laser._telegraph_armed, "The targeting beam would cut through the lip")
	laser.reset_garrison_weapons()
	laser.global_position.y = 8.0
	rider.global_position = ROCK + Vector3(-120, 1, 0)
	rock.set_meta("collision_pending", true)
	laser._update_weapons(step)
	_check(not laser._telegraph_armed, "Laser acquired through unfinished terrain")
	rock.set_meta("collision_pending", false)
	laser._update_weapons(step)
	_check(laser._telegraph_armed and sight.visible and laser._ground_reticle_active,
			"Laser failed to lock on clear sand")
	laser._telegraph_elapsed = LaserDrone.TELEGRAPH_TOTAL_SEC - step * 0.5
	rider.global_position = ROCK + Vector3(60, 1, 0)
	laser._update_weapons(step)
	_check(not laser._has_fired_blast and not laser._active_blast and not laser._telegraph_armed
			and laser._telegraph_cue == &"" and not laser._ground_reticle_active and not sight.visible,
			"Cover on the firing tick did not cancel the laser and its warnings")
	rider.global_position = ROCK + Vector3(-120, 1, 0)
	laser._update_weapons(step)
	_check(laser._telegraph_armed and is_equal_approx(laser._telegraph_elapsed, step),
			"Laser kept its old countdown after losing the rider")
	laser._stun_left = 0.1
	laser._update_weapons(step)
	_check(laser._telegraph_armed, "An unobstructed stun cancelled the countdown")
	rider.global_position = ROCK + Vector3(60, 1, 0)
	laser._update_weapons(step)
	_check(not laser._telegraph_armed, "A stunned laser kept a hidden lock")
	laser._stun_left = 0.0
	laser.reset_garrison_weapons()

	# Shoot across the corner of the same cliff, inside missile range.
	missile.global_position = ROCK + Vector3(0, 8, 27)
	missile._cooldown_left = 0.0
	rider.global_position = ROCK + Vector3(27, 1, 0)
	missile._update_weapons(step)
	_check(not missile._firing_hail, "Missile drone locked through a cliff")
	rider.global_position = ROCK + Vector3(27, 1, 27)
	missile._update_weapons(step)
	_check(missile._firing_hail, "Clear missile lock was rejected")
	rider.global_position = ROCK + Vector3(27, 1, 0)
	missile._update_weapons(step)
	_check(not missile._firing_hail and missile._pending_offsets.is_empty()
			and missile._hail_rockets_fired == 0, "Missile salvo continued through cover")

	gun._phase = MachineGunDrone.FlyPhase.ALIGN
	gun._hold_x = ROCK.x - 50.0
	gun.global_position = ROCK + Vector3(-50, 8, 0)
	gun._physics_process(step)
	_check(not gun._lock_announced and gun._spin_left == 0.0,
			"Machine gun locked or spun up through cover")
	rider.global_position = ROCK + Vector3(-80, 1, 0)
	gun._update_weapons(step)
	_check(gun._spin_left > 0.0, "Machine gun did not spin up after clearing the cliff")
	rider.global_position = ROCK + Vector3(27, 1, 0)
	gun._update_weapons(step)
	_check(gun._spin_left == 0.0 and not gun._burst_playing, "Machine gun kept firing through cover")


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
