extends "res://scripts/test/badlands_combat_spawner.gd"

const Preview := preload("res://scripts/test/fractured_combat.gd")
const Terrain := preload("res://scripts/test/fractured_combat_terrain.gd")

@onready var ground: Terrain = $"../TerrainManager"


func _should_spawn(run_ended: bool) -> bool:
	return super._should_spawn(run_ended) and (_get_glider() as Preview.Board).fall_depth <= 0.0


func _cull_active(night_hunt: bool) -> void:
	super._cull_active(night_hunt)
	# Retire enemies that followed the terrain into a crevasse. They
	# shouldn't travel along the floor or use up the next wave's slots.
	for i in range(_active.size() - 1, -1, -1):
		var p: Vector3 = _active[i].global_position
		if p.y < ground.lip_height(p.x, p.z) - Terrain.OPEN_DROP:
			_active[i].queue_free()
			_active.remove_at(i)


func _has_footing(p: Vector3) -> bool:
	if p.y < ground.lip_height(p.x, p.z) - Terrain.OPEN_DROP:
		return false
	var point := Vector2(p.x, p.z)
	for ramp in ground.course.crossing(-p.x).ramps:
		if point.distance_squared_to(ramp.lip) < 100.0 or point.distance_squared_to(ramp.target) < 100.0:
			return false
	return super._has_footing(p)


func _spawn_one(track: Node3D, ahead: Vector2, spread: float, speed: float,
		level: int, scene: PackedScene) -> void:
	if scene != LeaperPillScene:
		super._spawn_one(track, ahead, spread, speed, level, scene)
		return
	var facing := _facing_xz()
	for attempt in MAX_TRIES:
		var offset := spawn_offset_along_facing(ahead.x, ahead.y, spread, _rng, facing)
		var p := _ground_candidate(track.global_position, offset)
		p.y = ground.sample_height(p.x, p.z)
		if not _has_footing(p):
			continue
		var unit := scene.instantiate() as LeaperPill
		unit.set_script(Preview.PlateLeaper)
		add_child(unit)
		unit.global_position = p
		unit.configure(ground, track, speed)
		_apply_enemy_scaling(unit, level)
		_active.append(unit)
		return


func _drone_spawn_position(track: Node3D) -> Vector3:
	var p := super._drone_spawn_position(track)
	p.y = maxf(p.y, ground.lip_height(p.x, p.z) + CombatDrone.CRUISE_HEIGHT_M)
	return p


func _spawn_machine_gun_drone(track: Node3D, level: int) -> void:
	var drone := MachineGunDroneScene.instantiate() as MachineGunDrone
	drone.set_script(Preview.PlateDrone)
	add_child(drone)
	drone.global_position = _machine_gun_drone_spawn_position(track, CombatDrone.spawn_ahead_m())
	drone.configure(ground, track, CombatDrone.move_speed_for_drone_level(level))
	_apply_enemy_scaling(drone, level)
	_active_drones.append(drone)
