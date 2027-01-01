class_name EnemyStreamSpawner
extends Node3D

## Spawns crawlers, chargers, leapers, and (from level 5) flying combat drones ahead of the glider.
## New game waits for the first E.O.N. pickup. Try Again keeps spawning even
## before the E.O.N. is collected again.

const ChargerPillScene := preload("res://scenes/enemies/crawler/charger_pill.tscn")
const LeaperPillScene := preload("res://scenes/enemies/leaper_pill.tscn")
const LeaperPillScript := preload("res://scripts/enemies/leaper_pill.gd")
const LaserDroneScene := preload("res://scenes/enemies/rebel_drones/laser_drone.tscn")
const MissileDroneScene := preload("res://scenes/enemies/rebel_drones/missile_drone.tscn")
const MachineGunDroneScene := preload("res://scenes/enemies/rebel_drones/machine_gun_drone.tscn")
const MachineGunDroneScript := preload("res://scripts/enemies/machine_gun_drone.gd")
const SwarmPillScript := preload("res://scripts/enemies/swarm_pill.gd")
const CombatDroneScript := preload("res://scripts/enemies/combat_drone.gd")
const EonDirectorScript := preload("res://scripts/game/eon_director.gd")
const LevelRunScript := preload("res://scripts/game/level_run.gd")
const NightScarabScene := preload("res://scenes/enemies/night_scarab.tscn")
const NightScarabScript := preload("res://scripts/enemies/night_scarab.gd")

const SPAWN_GRACE_SEC := 3.0
const DAWN_SPAWN_GRACE_SEC := 2.0
## Chargers unlock after crossing tower 3 (level 4+).
const CHARGER_MIN_LEVEL := 4
const CHARGER_CAP_MIN := 4
const CHARGER_CAP_MAX := 19
## Let the full 70-frame climb finish where the original 35-frame climb did.
const CHARGER_CLIMB_SEC := 70.0 / 30.0
const CHARGER_LEAD_SEC := CHARGER_CLIMB_SEC - 35.0 / 30.0
## Slightly tighter approaches at speed offset the time spent emerging in a live slot.
const CHARGER_CRUISE_SPREAD_SCALE := 0.94
## Leapers unlock after leaving level 1. Live cap is ~1/3 of crawlers.
const LEAPER_MIN_LEVEL := 2
## Drones unlock after crossing tower 4 (level 5+).
const DRONE_MIN_LEVEL := CombatDroneScript.DRONE_MIN_LEVEL
## Dev/test: machine gun drone on level 1, 400 m ahead (full align → charge flow).
const SPAWN_TEST_DRONE := false
const TEST_DRONE_AHEAD_M := CombatDroneScript.SPAWN_AHEAD_M

@export var player_rig_path: NodePath
@export var terrain_manager_path: NodePath
@export var eon_director_path: NodePath

@export var spawn_interval_sec := 0.35
@export var spawns_per_tick_max := 2

enum DroneType { LASER, MISSILE, MACHINE_GUN }

class DroneSpawnSlot:
	var drone_type: int = DroneType.MISSILE
	var threshold := 0.0

	func _init(type: int, thresh: float) -> void:
		drone_type = type
		threshold = thresh


var _rig: PlayerRig
var _terrain: TerrainManager
var _director: EonDirectorScript
var _rng := RandomNumberGenerator.new()
var _spawn_cooldown := 0.0
var _grace_left := 0.0
var _active: Array[Node] = []
var _active_drones: Array[Node] = []
var _drone_level := 0
var _drones_spawned_in_level := 0
var _drone_spawn_plan: Array = []
var _test_mg_drone_spawned := false
var _ground_skip_type := 0
# Loading once when the spawner is created avoids an empty PackedScene when
# the crawler's own dependencies load this script first.
var _crawler_scene: PackedScene = load("res://scenes/enemies/crawler/swarm_pill.tscn")
var _ground_reserve: Dictionary[PackedScene, Array] = {}
var _last_prepare_tick := -1


func _ready() -> void:
	_ground_reserve[_crawler_scene] = []
	_ground_reserve[ChargerPillScene] = []
	_ground_reserve[LeaperPillScene] = []
	set_process(false)
	add_to_group("enemy_stream_spawner")
	_rng.randomize()
	if player_rig_path != NodePath():
		_rig = get_node_or_null(player_rig_path) as PlayerRig
	if terrain_manager_path != NodePath():
		_terrain = get_node_or_null(terrain_manager_path) as TerrainManager
	if eon_director_path != NodePath():
		_director = get_node_or_null(eon_director_path) as EonDirectorScript
	call_deferred("_connect_signals")


func _connect_signals() -> void:
	var glider := _get_glider()
	if glider != null and not glider.run_ended.is_connected(_on_run_ended):
		glider.run_ended.connect(_on_run_ended)
	if _director != null and _director.has_signal("run_started"):
		if not _director.run_started.is_connected(_on_run_started):
			_director.run_started.connect(_on_run_started)
	if _director != null and _director.has_signal("attempt_started"):
		if not _director.attempt_started.is_connected(_on_run_started):
			_director.attempt_started.connect(_on_run_started)


func _on_run_started() -> void:
	_grace_left = SPAWN_GRACE_SEC
	set_process(true)


func _on_run_ended() -> void:
	clear_stream()
	_grace_left = 0.0


func _exit_tree() -> void:
	_clear_ground_reserve()


# Only build an unused scene on a render frame without a physics step.
# Detached units have no active body, _ready, random rolls or animation.
func _process(_delta: float) -> void:
	var tick := Engine.get_physics_frames()
	if tick != _last_prepare_tick:
		_last_prepare_tick = tick
		return
	var level := _current_level()
	var limit := mini(spawns_per_tick_max, 2)
	for scene: PackedScene in _ground_reserve:
		if scene == ChargerPillScene and level < CHARGER_MIN_LEVEL:
			continue
		if scene == LeaperPillScene and level < LEAPER_MIN_LEVEL:
			continue
		var reserve: Array = _ground_reserve[scene]
		if reserve.size() < limit:
			reserve.append(scene.instantiate())
			return
	set_process(false)


func _take_ground_actor(scene: PackedScene) -> SwarmPillScript:
	if _ground_reserve.has(scene):
		set_process(true)
		var reserve: Array = _ground_reserve[scene]
		if not reserve.is_empty():
			return reserve.pop_back() as SwarmPillScript
	# A busy renderer may have no spare frames. Never postpone a spawn.
	return scene.instantiate() as SwarmPillScript


func _clear_ground_reserve() -> void:
	set_process(false)
	_last_prepare_tick = -1
	for reserve: Array in _ground_reserve.values():
		for unit: Node in reserve:
			unit.free()
		reserve.clear()


func _physics_process(delta: float) -> void:
	_spawn_cooldown = maxf(_spawn_cooldown - delta, 0.0)
	if _grace_left > 0.0:
		_grace_left = maxf(_grace_left - delta, 0.0)

	var glider := _get_glider()
	var run_ended := glider == null or glider.is_run_ended()
	var night_hunt := should_spawn_boss_night_scarabs(_clock_is_night(), _has_living_boss(), run_ended)
	_cull_active(night_hunt)
	if night_hunt:
		_tick_boss_night_scarabs()
		return

	if not _should_spawn(run_ended):
		return

	var level := _current_level()
	_try_spawn_test_mg_drone(level)
	_try_spawn_drones(level)
	# Drones have their own schedule. Only count ground enemies when a
	# ground slot can actually be filled.
	if _spawn_cooldown > 0.0:
		return

	var track := _track_body()
	if track == null:
		return
	var crawler_cap := SwarmPillScript.active_cap_for_level(level)
	var charger_cap := charger_cap_for_level(level)
	var leaper_cap := leaper_cap_for_level(level)
	var alive := _ground_counts()
	var forward_speed := 0.0
	var outgoing: ChargerPill
	if charger_cap > 0:
		var facing := _facing_xz()
		forward_speed = _forward_speed(track, facing)
		if alive.y == charger_cap and forward_speed > 0.0:
			outgoing = _outgoing_charger(track.global_position, facing, forward_speed)
	var spawns := ground_spawns_this_tick(
		alive.x,
		crawler_cap,
		alive.y - int(outgoing != null),
		charger_cap,
		spawns_per_tick_max,
		alive.z,
		leaper_cap,
		_ground_skip_type
	)
	if spawns == Vector3i.ZERO:
		return

	var ahead := SwarmPillScript.ahead_range_for_level(level)
	var spread := SwarmPillScript.z_spread_for_level(level)
	var speed := SwarmPillScript.move_speed_for_level(level)
	for _i in spawns.x:
		_spawn_one(track, ahead, spread, speed, level, _crawler_scene)
	for _i in spawns.y:
		var before := _active.size()
		var charger_ahead := charger_ahead_range(ahead, forward_speed)
		var charger_spread := charger_spread_for_speed(spread, forward_speed)
		_spawn_one(track, charger_ahead, charger_spread, speed, level, ChargerPillScene)
		# Terrain can reject a spawn. Only hand off the slot after a successful placement.
		if outgoing != null and _active.size() > before:
			_active.erase(outgoing)
			outgoing.queue_free()
	var leaper_ahead := LeaperPillScript.spawn_ahead_range()
	for _i in spawns.z:
		_spawn_one(
			track,
			leaper_ahead,
			spread,
			LeaperPillScript.MOVE_SPEED,
			level,
			LeaperPillScene
		)

	_ground_skip_type = (_ground_skip_type + 1) % 3
	_spawn_cooldown = spawn_interval_sec


static func _forward_speed(track: Node3D, facing: Vector3) -> float:
	var velocity := Vector3.ZERO
	if track is RigidBody3D:
		velocity = track.linear_velocity
	elif track is CharacterBody3D:
		velocity = track.velocity
	return maxf(velocity.dot(facing), 0.0)


static func charger_ahead_range(ahead: Vector2, forward_speed: float) -> Vector2:
	var band := ahead + Vector2.ONE * forward_speed * CHARGER_LEAD_SEC
	# With speed upgrades even the original climb could finish behind the rider.
	band.x = maxf(band.x, forward_speed * CHARGER_CLIMB_SEC)
	band.y = maxf(band.y, band.x)
	return band


static func charger_spread_for_speed(spread: float, forward_speed: float) -> float:
	var cruise := clampf(forward_speed / GliderPhysics.FLAT_MAX_SPEED, 0.0, 1.0)
	return spread * lerpf(1.0, CHARGER_CRUISE_SPREAD_SCALE, cruise)


# At the cap, start the next climb when a passed charger will cross the
# normal despawn boundary during the lead time. Keep visible pursuers.
func _outgoing_charger(origin: Vector3, facing: Vector3, forward_speed: float) -> ChargerPill:
	var future := origin + facing * forward_speed * CHARGER_LEAD_SEC
	var margin := SwarmPillScript.BEHIND_MARGIN_M * 0.5
	for unit in _active:
		var charger := unit as ChargerPill
		if charger == null:
			continue
		var pos := charger.global_position
		if pos.x - origin.x < margin or (origin - pos).dot(facing) < margin:
			continue
		if not SwarmPillScript.should_despawn_enemy(future, facing, pos + charger.velocity * CHARGER_LEAD_SEC):
			continue
		var camera := get_viewport().get_camera_3d()
		if camera == null or camera.is_position_behind(pos):
			return charger
	return null


func clear_stream() -> void:
	_clear_ground_reserve()
	for node in _active:
		if node != null and is_instance_valid(node):
			node.queue_free()
	_active.clear()
	for node in _active_drones:
		if node != null and is_instance_valid(node):
			node.queue_free()
	_active_drones.clear()
	_reset_drone_spawn_state()


func reset_after_dawn() -> void:
	clear_stream()
	_grace_left = DAWN_SPAWN_GRACE_SEC
	_spawn_cooldown = 0.0
	set_process(true)


func _reset_drone_spawn_state() -> void:
	_drone_level = 0
	_drones_spawned_in_level = 0
	_drone_spawn_plan.clear()
	_test_mg_drone_spawned = false


static func drone_spawn_thresholds_from_plan(plan: Array) -> Array[float]:
	var thresholds: Array[float] = []
	for slot in plan:
		if slot is DroneSpawnSlot:
			thresholds.append(slot.threshold)
	return thresholds


static func build_drone_spawn_plan(level: int, rng: RandomNumberGenerator) -> Array:
	var budget := CombatDroneScript.drone_cap_for_level(level)
	if budget <= 0 or rng == null:
		return []
	var spread := rng.randf()
	var cluster_center := rng.randf_range(0.18, 0.82)
	var thresholds := build_drone_spawn_thresholds(budget, spread, cluster_center, rng)
	var plan: Array = []
	for i in budget:
		plan.append(DroneSpawnSlot.new(roll_drone_type(rng), thresholds[i]))
	return plan


static func roll_drone_type(rng: RandomNumberGenerator) -> int:
	if rng == null:
		return DroneType.MISSILE
	var roll := rng.randf()
	if roll < 1.0 / 3.0:
		return DroneType.LASER
	if roll < 2.0 / 3.0:
		return DroneType.MISSILE
	return DroneType.MACHINE_GUN


static func count_laser_slots(plan: Array) -> int:
	return count_drone_type_slots(plan, DroneType.LASER)


static func count_drone_type_slots(plan: Array, drone_type: int) -> int:
	var count := 0
	for slot in plan:
		if slot is DroneSpawnSlot and slot.drone_type == drone_type:
			count += 1
	return count


static func collect_due_drone_spawns(
	plan: Array,
	cursor: int,
	player_x: float,
	level: int
) -> Dictionary:
	var thresholds := drone_spawn_thresholds_from_plan(plan)
	var spawns: Array = []
	var next_cursor := cursor
	while next_cursor < plan.size():
		if not drone_spawn_progress_allows(player_x, level, next_cursor, thresholds):
			break
		spawns.append(plan[next_cursor])
		next_cursor += 1
	return {
		"cursor": next_cursor,
		"spawns": spawns,
	}


func _should_spawn(run_ended: bool) -> bool:
	var run_active := _director != null and _director.is_run_active()
	var bootstrapped := _director != null and _director.has_collected_eon()
	if not should_spawn_stream(run_active, bootstrapped, run_ended, _boss_blocks_stream()):
		return false
	if _grace_left > 0.0:
		return false
	return true


func _boss_blocks_stream() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var boss_dir := tree.get_first_node_in_group("boss_director")
	return boss_dir != null and boss_dir.has_method("is_blocking_stream") and bool(boss_dir.call("is_blocking_stream"))


func _clock_is_night() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var cycle := tree.get_first_node_in_group("day_night_cycle")
	return cycle != null and cycle.has_method("is_night") and bool(cycle.call("is_night"))


func _has_living_boss() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var boss_dir := tree.get_first_node_in_group("boss_director")
	return boss_dir != null and boss_dir.has_method("has_living_boss") and bool(boss_dir.call("has_living_boss"))


static func should_spawn_boss_night_scarabs(
	clock_night: bool,
	has_living_boss: bool,
	run_ended: bool
) -> bool:
	return clock_night and has_living_boss and not run_ended


func _tick_boss_night_scarabs() -> void:
	if _spawn_cooldown > 0.0:
		return
	var track := _track_body()
	if track == null:
		return
	var need := NightScarabScript.STREAM_CAP - _active.size()
	if need <= 0:
		return
	var level := _current_level()
	var ahead := Vector2(NightScarabScript.STREAM_AHEAD_MIN_M, NightScarabScript.STREAM_AHEAD_MAX_M)
	var spread := SwarmPillScript.z_spread_for_level(level)
	var n := mini(spawns_per_tick_max, need)
	for _i in n:
		_spawn_night_scarab(track, ahead, spread)
	_spawn_cooldown = spawn_interval_sec


func _spawn_night_scarab(track: Node3D, ahead: Vector2, spread: float) -> void:
	var offset := spawn_offset_along_facing(ahead.x, ahead.y, spread, _rng, _facing_xz())
	var pos := track.global_position + Vector3(offset.x, 0.0, offset.y)
	if _terrain:
		pos.y = _terrain.sample_height(pos.x, pos.z)
		var cliffs := _terrain.formation_clearance_at(pos.x)
		if cliffs and not cliffs.open_ground(pos):
			return  # The next stream tick fills vacant slots.
	var scarab: NightScarabScript = NightScarabScene.instantiate() as NightScarabScript
	add_child(scarab)
	scarab.global_position = pos
	scarab.configure(_terrain, track, NightScarabScript.NIGHT_MOVE_SPEED)
	scarab.unshackle()
	scarab.apply_night_speed()
	scarab.mark_stream_hunter()
	_active.append(scarab)


static func should_spawn_stream(
	run_active: bool,
	run_bootstrapped: bool,
	run_ended: bool,
	boss_blocks_stream: bool = false
) -> bool:
	if run_ended or boss_blocks_stream:
		return false
	return run_active or run_bootstrapped


func _current_level() -> int:
	var progress := get_tree().get_first_node_in_group("level_progress")
	if progress != null and progress.has_method("get_current_level"):
		return maxi(int(progress.get_current_level()), 1)
	return 1


static func charger_cap_for_level(level: int) -> int:
	if level < CHARGER_MIN_LEVEL:
		return 0
	var t := clampf(float(level - CHARGER_MIN_LEVEL) / 36.0, 0.0, 1.0)
	return int(roundf(lerpf(float(CHARGER_CAP_MIN), float(CHARGER_CAP_MAX), t)))


static func leaper_cap_for_level(level: int) -> int:
	if level < LEAPER_MIN_LEVEL:
		return 0
	var crawlers := SwarmPillScript.active_cap_for_level(level)
	return int(roundf(float(crawlers) / 3.0))


## Crawlers in x, chargers in y, leapers in z.
## One short → up to tick_max of that type. Two short → one of each.
## Three short → one each for two types, skipping `skip_type` % 3 so none starve.
static func ground_spawns_this_tick(
	crawler_alive: int,
	crawler_cap: int,
	charger_alive: int,
	charger_cap: int,
	tick_max: int,
	leaper_alive: int = 0,
	leaper_cap: int = 0,
	skip_type: int = 0
) -> Vector3i:
	var crawler_need := maxi(crawler_cap - crawler_alive, 0)
	var charger_need := maxi(charger_cap - charger_alive, 0)
	var leaper_need := maxi(leaper_cap - leaper_alive, 0)
	var slots := maxi(tick_max, 0)
	if slots <= 0 or (crawler_need <= 0 and charger_need <= 0 and leaper_need <= 0):
		return Vector3i.ZERO

	var short: Array[int] = []
	if crawler_need > 0:
		short.append(0)
	if charger_need > 0:
		short.append(1)
	if leaper_need > 0:
		short.append(2)

	if short.size() == 1:
		return _ground_spawn_counts(short[0], mini(slots, _ground_need_for(
			short[0], crawler_need, charger_need, leaper_need
		)))

	if short.size() == 2:
		var first := mini(1, slots)
		var second := mini(1, slots - first)
		return (
			_ground_spawn_counts(short[0], first)
			+ _ground_spawn_counts(short[1], second)
		)

	var skip := posmod(skip_type, 3)
	var spawned := 0
	var result := Vector3i.ZERO
	for type_i in 3:
		if type_i == skip:
			continue
		if spawned >= slots:
			break
		result += _ground_spawn_counts(type_i, 1)
		spawned += 1
	return result


static func _ground_need_for(
	type_i: int, crawler_need: int, charger_need: int, leaper_need: int
) -> int:
	match type_i:
		0:
			return crawler_need
		1:
			return charger_need
		_:
			return leaper_need


static func _ground_spawn_counts(type_i: int, count: int) -> Vector3i:
	match type_i:
		0:
			return Vector3i(count, 0, 0)
		1:
			return Vector3i(0, count, 0)
		_:
			return Vector3i(0, 0, count)


func _track_body() -> Node3D:
	if _rig == null:
		return null
	return _rig.get_active_body()


func _get_glider() -> GliderPlayer:
	if _rig == null:
		return null
	return _rig.get_glider()


func _spawn_one(
	track: Node3D,
	ahead: Vector2,
	spread: float,
	speed: float,
	level: int,
	scene: PackedScene
) -> void:
	var offset := spawn_offset_along_facing(ahead.x, ahead.y, spread, _rng, _facing_xz())
	var world_x := track.global_position.x + offset.x
	var world_z := track.global_position.z + offset.y
	var world_y := track.global_position.y
	if _terrain != null:
		world_y = _terrain.sample_height(world_x, world_z)

	var pill := _take_ground_actor(scene)
	add_child(pill)
	pill.global_position = Vector3(world_x, world_y, world_z)
	pill.configure(_terrain, track, speed)
	_apply_enemy_scaling(pill, level)
	_active.append(pill)


func _apply_enemy_scaling(unit: Node, level: int) -> void:
	if unit != null and unit.has_method("apply_level_hp"):
		unit.apply_level_hp(level)
	var bonus := 0.0
	if _director != null:
		bonus = _director.difficulty_bonus()
	if unit != null and unit.has_method("apply_difficulty"):
		unit.apply_difficulty(bonus)


func _try_spawn_drones(level: int) -> void:
	if level < DRONE_MIN_LEVEL:
		return
	if level != _drone_level:
		_begin_drone_level(level)
	_try_spawn_next_drone_slot(level)


func _begin_drone_level(level: int) -> void:
	_drone_level = level
	_drones_spawned_in_level = 0
	_drone_spawn_plan = build_drone_spawn_plan(level, _rng)


func _try_spawn_next_drone_slot(level: int) -> void:
	if _drones_spawned_in_level >= _drone_spawn_plan.size():
		return
	var track := _track_body()
	if track == null:
		return
	var result := collect_due_drone_spawns(
		_drone_spawn_plan,
		_drones_spawned_in_level,
		track.global_position.x,
		level
	)
	for slot in result.spawns:
		if slot is DroneSpawnSlot:
			var rolls := _rng.state
			if not _spawn_drone_slot(slot, track, level):
				# Keep the slot and lateral roll while the terrain catches up.
				_rng.state = rolls
				return
		_drones_spawned_in_level += 1


func _spawn_drone_slot(slot: DroneSpawnSlot, track: Node3D, level: int) -> bool:
	var world := _machine_gun_drone_spawn_position(track, CombatDroneScript.spawn_ahead_m()) \
			if slot.drone_type == DroneType.MACHINE_GUN else _drone_spawn_position(track)
	world = CombatDroneScript.spawn_site(world, _terrain, track)
	if not world.is_finite():
		return false
	var drone: CombatDroneScript
	match slot.drone_type:
		DroneType.LASER:
			drone = LaserDroneScene.instantiate()
		DroneType.MACHINE_GUN:
			drone = _make_machine_gun_drone()
		_:
			drone = MissileDroneScene.instantiate()
	drone.position = to_local(world)
	add_child(drone)
	drone.configure(_terrain, track, CombatDroneScript.move_speed_for_drone_level(level))
	_apply_enemy_scaling(drone, level)
	_active_drones.append(drone)
	return true


func _roll_drone_spawn_plan(level: int) -> Array:
	return build_drone_spawn_plan(level, _rng)


## spread 0 = all drones near cluster_center; spread 1 = evenly spaced midpoints.
static func build_drone_spawn_thresholds(
	budget: int,
	spread: float,
	cluster_center: float,
	rng: RandomNumberGenerator,
	min_progress: float = 0.08,
	max_progress: float = 0.95
) -> Array[float]:
	var thresholds: Array[float] = []
	if budget <= 0:
		return thresholds
	var t := clampf(spread, 0.0, 1.0)
	var center := clampf(cluster_center, min_progress, max_progress)
	for i in budget:
		var even := (float(i) + 0.5) / float(budget)
		var cluster := center
		if t < 0.999:
			cluster += rng.randf_range(-0.02, 0.02)
		var threshold := lerpf(cluster, even, t)
		thresholds.append(clampf(threshold, min_progress, max_progress))
	thresholds.sort()
	return thresholds


func _roll_drone_spawn_thresholds(budget: int) -> Array[float]:
	if budget <= 0:
		return []
	var spread := _rng.randf()
	var cluster_center := _rng.randf_range(0.18, 0.82)
	return build_drone_spawn_thresholds(budget, spread, cluster_center, _rng)


static func drone_spawn_progress_allows(
	player_x: float,
	level: int,
	spawned: int,
	thresholds: Array[float]
) -> bool:
	if spawned >= thresholds.size():
		return false
	var bounds := LevelRunScript.segment_east_west_x(level)
	var east_x := bounds.x
	var west_x := bounds.y
	var span := east_x - west_x
	if span <= 0.001:
		return spawned == 0
	var progress := clampf((east_x - player_x) / span, 0.0, 1.0)
	return progress >= thresholds[spawned]


func _try_spawn_test_mg_drone(level: int) -> void:
	if not SPAWN_TEST_DRONE:
		return
	if level != 1:
		return
	if _test_mg_drone_spawned:
		return
	var track := _track_body()
	if track == null:
		return
	_spawn_test_mg_drone(track)
	_test_mg_drone_spawned = true


func _spawn_test_mg_drone(track: Node3D) -> void:
	var world := _machine_gun_drone_spawn_position(track, TEST_DRONE_AHEAD_M)
	var drone = MachineGunDroneScene.instantiate()
	add_child(drone)
	drone.global_position = world
	(drone as MachineGunDroneScript).configure(_terrain, track, CombatDroneScript.move_speed_for_drone_level(DRONE_MIN_LEVEL))
	_apply_enemy_scaling(drone, DRONE_MIN_LEVEL)
	_active_drones.append(drone)


func _make_machine_gun_drone() -> MachineGunDroneScript:
	return MachineGunDroneScene.instantiate()


func _machine_gun_drone_spawn_position(track: Node3D, ahead_m: float) -> Vector3:
	var facing := _facing_xz()
	var ahead_world := track.global_position + facing * ahead_m
	var world_y := track.global_position.y + CombatDroneScript.CRUISE_HEIGHT_M
	if _terrain != null:
		world_y = _terrain.sample_height(ahead_world.x, track.global_position.z) + CombatDroneScript.CRUISE_HEIGHT_M
	# Far ahead on the lane (X when westbound); same world Z as the player at spawn.
	return Vector3(ahead_world.x, world_y, track.global_position.z)


func _drone_spawn_position(track: Node3D) -> Vector3:
	var facing := _facing_xz()
	var ahead_m := CombatDroneScript.spawn_ahead_m()
	var lateral := _rng.randf_range(-12.0, 12.0)
	var right := Vector3(facing.z, 0.0, -facing.x)
	var world := track.global_position + facing * ahead_m + right * lateral
	var world_y := track.global_position.y + CombatDroneScript.CRUISE_HEIGHT_M
	if _terrain != null:
		world_y = _terrain.sample_height(world.x, world.z) + CombatDroneScript.CRUISE_HEIGHT_M
	return Vector3(world.x, world_y, world.z)


func _facing_xz() -> Vector3:
	var glider := _get_glider()
	if glider == null:
		return Vector3(-1.0, 0.0, 0.0)
	var fwd := MathUtil.yaw_forward(glider.get_yaw())
	if fwd.length_squared() < 0.0001:
		return Vector3(-1.0, 0.0, 0.0)
	return fwd.normalized()


## Ahead + lateral in the player's facing frame → world XZ offset.
static func spawn_offset_along_facing(
	ahead_min_m: float,
	ahead_max_m: float,
	spread_m: float,
	rng: RandomNumberGenerator,
	facing_xz: Vector3
) -> Vector2:
	var fwd := Vector3(facing_xz.x, 0.0, facing_xz.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(-1.0, 0.0, 0.0)
	else:
		fwd = fwd.normalized()
	## +lateral matches westbound +Z when facing −X.
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var ahead_m := rng.randf_range(ahead_min_m, ahead_max_m)
	var lat := rng.randf_range(-spread_m, spread_m)
	var world := fwd * ahead_m + right * lat
	return Vector2(world.x, world.z)


static func crawler_alive_count(
	active_count: int, charger_count: int, leaper_count: int, scarab_count: int = 0
) -> int:
	return maxi(active_count - charger_count - leaper_count - scarab_count, 0)


## Match the crawler, charger, leaper order in ground_spawns_this_tick.
func _ground_counts() -> Vector3i:
	var chargers := 0
	var leapers := 0
	for unit in _active:
		if unit.is_in_group(&"charger_pill"):
			chargers += 1
		elif unit.is_in_group(&"leaper_pill"):
			leapers += 1
	return Vector3i(crawler_alive_count(_active.size(), chargers, leapers), chargers, leapers)


func _cull_active(night_hunt: bool) -> void:
	# Remove casualties and retire the previous wave in one pass. During
	# a boss night only scarabs remain, so the whole array is their count.
	for i in range(_active.size() - 1, -1, -1):
		var unit := _active[i]
		if not is_instance_valid(unit) or unit.is_queued_for_deletion():
			_active.remove_at(i)
		elif unit.is_in_group(&"night_scarab") != night_hunt:
			unit.queue_free()
			_active.remove_at(i)
	for i in range(_active_drones.size() - 1, -1, -1):
		var drone := _active_drones[i]
		if not is_instance_valid(drone) or drone.is_queued_for_deletion():
			_active_drones.remove_at(i)
