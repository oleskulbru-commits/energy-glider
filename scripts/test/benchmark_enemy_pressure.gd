extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/benchmark_enemy_pressure.gd
## Straight, unarmed runs isolate ground pressure from dodging, terrain and drones.
## Load the game first so the spawner resolves its enemy scenes in campaign order.
const WORLD := preload("res://scenes/main.tscn")
const CampaignStream := preload("res://scripts/enemies/campaign_spawner.gd")
const RUN_SECONDS := [22, 22, 60, 30, 30]


class FlatGround extends TerrainManager:
	func _ready() -> void:
		set_process(false)

	func sample_height(_x: float, _z: float) -> float:
		return 0.0

	func sample_normal(_x: float, _z: float, _epsilon := 1.0) -> Vector3:
		return Vector3.UP


class DamageCounter extends Node:
	var damage := 0

	func take_damage(amount: int, _hit_direction := Vector3.ZERO, _charger_hit := false) -> void:
		damage += amount


class Wave extends CampaignStream:
	var rider: CharacterBody3D
	var tower: int
	var jumps := RandomNumberGenerator.new()

	func _track_body() -> Node3D:
		return rider

	func _should_spawn(_ended: bool) -> bool:
		return true

	func _try_spawn_drones(_level: int) -> void:
		pass

	func _current_level() -> int:
		return tower

	func _spawn_one(track: Node3D, ahead: Vector2, spread: float, speed: float,
			level: int, scene: PackedScene) -> void:
		var before := _active.size()
		super._spawn_one(track, ahead, spread, speed, level, scene)
		if _active.size() > before and _active.back() is LeaperPill:
			# Each leaper randomizes its own range and derives its flight time in _ready.
			# Reproduce both values without consuming any placement rolls.
			var leaper := _active.back() as LeaperPill
			leaper._jump_range_m = jumps.randf_range(LeaperPill.LEAP_RANGE_MIN_M, LeaperPill.LEAP_RANGE_MAX_M)
			leaper._leap_sec = LeaperPill.leap_sec_for_range(leaper._jump_range_m)


var _terrain := FlatGround.new()
var _health := DamageCounter.new()
var _rider := CharacterBody3D.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(_terrain)
	_health.add_to_group("player_health")
	root.add_child(_health)
	_rider.collision_mask = 0
	_rider.collision_layer = 0
	root.add_child(_rider)
	var total := Vector3i.ZERO
	var runs := 0
	print("tower,seed,speed,seconds,charger_contacts,ground_damage,charger_ticks_in_range")
	for batch in RUN_SECONDS.size():
		for tower in range(5, 9):
			var run_seed := tower * 1235500669 + batch * 76547
			for speed in [GliderPhysics.FLAT_MAX_SPEED, GliderPhysics.BOOST_MAX_SURF_SPEED]:
				var result := await _measure(tower, run_seed, speed, RUN_SECONDS[batch])
				print("%d,%d,%.2f,%d,%d,%d,%d" % [tower, run_seed, speed, RUN_SECONDS[batch],
					result.x, result.y, result.z])
				total += result
				runs += 1
	print("%d runs, %d charger contacts, %d ground damage, %d charger ticks in range" %
		[runs, total.x, total.y, total.z])
	await create_timer(1.0).timeout
	quit()


func _measure(tower: int, run_seed: int, speed: float, seconds: int) -> Vector3i:
	_rider.position = Vector3.UP * GliderPhysics.BASE_HEIGHT
	_rider.velocity = Vector3.LEFT * speed
	_health.damage = 0
	var wave := Wave.new()
	wave.tower = tower
	wave.rider = _rider
	wave._terrain = _terrain
	root.add_child(wave)
	wave._rng.seed = run_seed
	wave.jumps.seed = run_seed + 1
	var contacts := {}
	var in_range := 0
	var physics_hz := Engine.physics_ticks_per_second
	await physics_frame
	for tick in seconds * physics_hz:
		_rider.position.x = -tick * speed / physics_hz
		await physics_frame
		for unit in wave._active:
			if not is_instance_valid(unit) or unit.is_queued_for_deletion():
				continue
			if not unit is ChargerPill or unit._is_spawn_active():
				continue
			if unit._in_contact:
				contacts[unit.get_instance_id()] = true
			if unit.position.distance_to(_rider.position) < ChargerPill.AGGRO_RANGE_M:
				in_range += 1
	var result := Vector3i(contacts.size(), _health.damage, in_range)
	wave.set_physics_process(false)
	wave.queue_free()
	await process_frame
	await process_frame
	return result
