extends Node

const Wall := preload("res://scripts/world/sandstorm_wall.gd")
const QUIET_LEVELS := 5
@export var preview_wrath_at_start := true

@onready var _terrain: TerrainManager = $"../TerrainManager"
@onready var _board: GliderPlayer = $"../PlayerRig/Glider"
@onready var _director: EonDirector = $"../EonDirector"
@onready var _boss: BossDirector = $"../BossDirector"
@onready var _funnels := $"../WhirlwindField"
@onready var _tunnels := $"../WindTunnels"
@onready var _mirages := $"../MirageField"
var _wall: Wall
var _visited := {}
var _last_storm := 0
var _wrath_used := false


func _ready() -> void:
	_director.eon_collected.connect(_on_eon_collected)
	_director.player_died.connect(_on_death.unbind(1))
	$"../DayNightCycle".skipped_to_dawn.connect(_on_time_skip)


func _on_eon_collected() -> void:
	_wrath_used = false


func _on_time_skip() -> void:
	# Release the storm's lighting overrides before dawn is rendered, even while paused.
	if is_instance_valid(_wall):
		_wall.free()


func _on_death() -> void:
	if is_instance_valid(_wall):
		_wall.queue_free()


static func eligible(roll: int, rescue: bool, level: int, last_storm: int) -> bool:
	if last_storm > 0 and absi(level - last_storm) <= QUIET_LEVELS:
		return false
	return roll < (10 if rescue else 5)


static func is_wrath(roll: int, rescue: bool) -> bool:
	return rescue and roll < 20


static func travel_direction(roll: int) -> Vector3:
	# Compass north is +Z. These vectors point away from the source.
	if roll < 50:
		return Vector3.RIGHT
	if roll < 70:
		return Vector3.FORWARD
	if roll < 90:
		return Vector3.BACK
	return Vector3.LEFT


static func predict(start: Vector3, target: Vector3, speed: float, seconds: float) -> Vector3:
	var route := MathUtil.horizontal(target - start)
	return start + (route.normalized() if route.length_squared() > 0.01 else Vector3.LEFT) * speed * seconds


func _physics_process(_delta: float) -> void:
	var rescue := _director.is_rescuing_eon()
	if not rescue and not _director.is_run_active():
		return
	if _board.is_run_ended() or _board.freeze or not _board.is_piloted():
		return
	var origin := _terrain.run_origin
	var start := _board.global_position
	var level := LevelRun.level_at_world_x(start.x, origin.x)
	# Normal travel keeps its history after EON pickup. Each new rescue gets its own rolls.
	var key := Vector2i(level, _director.retry_count if rescue else -1)
	if _visited.has(key):
		return
	_visited[key] = true
	if preview_wrath_at_start and not rescue and level == 1 and _director.retry_count == 0:
		_spawn(start, Vector3.RIGHT, 25.0, 2, true)
		_wrath_used = false # Preview does not consume the next recovery's Wrath.
		return
	if is_instance_valid(_wall) or _boss.has_living_boss():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_terrain.world_seed, "sandstorm", key])
	if not eligible(rng.randi_range(0, 99), rescue, level, _last_storm):
		return
	var target := _director.get_eon_position() if rescue else Vector3(
		origin.x + LevelRun.segment_east_west_x(level).y, 0.0, origin.y)
	var seconds := rng.randf_range(35.0, 55.0)
	var speed := GliderPhysics.cruise_speed_for(_board.get_speed_bonus())
	var direction := travel_direction(rng.randi_range(0, 99)).rotated(
		Vector3.UP, deg_to_rad(rng.randf_range(-20.0, 20.0)))
	# Roll the variant last so established seeds keep their size and approach.
	var size_index := Wall.size_for_roll(rng.randi_range(0, 99))
	var wrath := is_wrath(rng.randi_range(0, 99), rescue)
	_spawn(predict(start, target, speed, seconds), direction, seconds, size_index, wrath)


func _spawn(point: Vector3, direction: Vector3, seconds: float, size_index: int, wrath := false) -> void:
	if _mirages.trial_active():
		return
	_last_storm = LevelRun.level_at_world_x(_board.global_position.x, _terrain.run_origin.x)
	_funnels.clear_for_sandstorm()
	_tunnels.clear_for_sandstorm()
	_wall = Wall.new()
	_wall.name = "Sandstorm"
	_wall.wrath = wrath and not _wrath_used
	if _wall.wrath:
		_wrath_used = true
	_wall.intercept = point
	_wall.lead_seconds = seconds
	_wall.size_index = size_index
	_wall.rotation.y = atan2(-direction.z, direction.x)
	_wall.tree_exited.connect(_on_passed, CONNECT_ONE_SHOT)
	get_parent().add_child(_wall)


func _on_passed() -> void:
	_wall = null
	if is_instance_valid(_funnels):
		_funnels.storm_active = false
	if is_instance_valid(_tunnels):
		_tunnels.storm_active = false
