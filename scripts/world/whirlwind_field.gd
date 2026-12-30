extends Node3D

const Storm := preload("res://scripts/vfx/whirlwind.gd")
const Sand := preload("res://scripts/world/quicksand_field.gd")
const LOOKAHEAD := 1150.0
const MIN_LEAD := 230.0
const EON_CLEARANCE := 240.0
const Reflection := preload("res://scripts/world/false_reflection.gd")
const Jump := TerrainManager.JumpDune

@onready var terrain: TerrainManager = $"../TerrainManager"
@onready var director: EonDirector = $"../EonDirector"
@onready var rider: GliderPlayer = $"../PlayerRig/Glider"
@onready var sand: Sand = $"../QuicksandField"

class Encounter:
	var first: float
	var last: float
	var count: int
	var layout_seed: int

var pending: Array[Encounter] = []
var live: Array[Storm] = []
var recovering := false
var storm_active := false
var destination := Vector2.ZERO


func _ready() -> void:
	set_physics_process(false)
	director.attempt_started.connect(_begin)
	director.eon_collected.connect(_begin)
	director.player_died.connect(_clear.unbind(1))


func _clear() -> void:
	set_physics_process(false)
	pending.clear()
	for storm in live:
		storm.disperse()
	live.clear()


func _begin() -> void:
	_clear()
	recovering = director.is_rescuing_eon()
	if not recovering and not director.is_run_active():
		return
	var stone := director.get_eon_position()
	destination = Vector2(stone.x, stone.z)
	var origin := terrain.run_origin.x
	var start := origin - rider.global_position.x
	var finish := origin - stone.x if recovering else LevelRun.journey_length_m()
	var attempt := director.retry_count if recovering else 0
	pending = plan(LevelRun.tower_x_offsets_from_origin(), start, finish, recovering,
			hash([terrain.world_seed, "whirlwinds", recovering, attempt]))
	set_physics_process(true)


static func roll_count(roll: float, rescue: bool, rng: RandomNumberGenerator) -> int:
	if not rescue:
		return 1 if roll < 0.10 else 0
	if roll < 1.0 / 3.0:
		return rng.randi_range(3, 7)
	return 1 if roll < 1.0 / 3.0 + 0.05 else 0


static func plan(towers: Array[float], start: float, finish: float, rescue: bool, weather_seed: int) -> Array[Encounter]:
	var result: Array[Encounter] = []
	var rng := RandomNumberGenerator.new()
	var east := 0.0
	for offset in towers:
		var west := -offset
		if east >= finish:
			break
		var low := maxf(east + 170.0, start + MIN_LEAD)
		var high := minf(west - 170.0, finish - EON_CLEARANCE)
		east = west
		if high < low:
			continue
		# Independent per-level draws keep later weather stable across streaming.
		rng.seed = hash([weather_seed, offset])
		var count := roll_count(rng.randf(), rescue, rng)
		if count == 0 or (count > 1 and high - low < 75.0 * (count - 1)):
			continue
		var event := Encounter.new()
		var span := minf(high - low, 165.0 * (count - 1))
		event.first = rng.randf_range(low, high - span)
		event.last = event.first + span
		event.count = count
		event.layout_seed = rng.randi()
		result.append(event)
	return result


func clear_for_sandstorm() -> void:
	storm_active = true
	for storm in live:
		storm.disperse()
	live.clear()


func _physics_process(_delta: float) -> void:
	if rider.is_run_ended() or rider.freeze or not rider.is_piloted():
		return
	var pos := Vector2(rider.global_position.x, rider.global_position.z)
	var west := terrain.run_origin.x - pos.x
	while not pending.is_empty() and pending[0].first <= west + LOOKAHEAD:
		var event: Encounter = pending.pop_front()
		if not storm_active and event.first - west >= MIN_LEAD:
			_spawn(event, pos)
	for i in range(live.size() - 1, -1, -1):
		var storm := live[i]
		var center := Vector2(storm.global_position.x,storm.global_position.z)
		if storm.anchor.x - pos.x > 950.0 or storm.anchor.distance_to(pos) > 2350.0 or (
				terrain.causeway and terrain.causeway.near_recovery(center,storm.pull_radius())):
			storm.disperse()
			live.remove_at(i)


func _spawn(event: Encounter, pos: Vector2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = event.layout_seed
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	for i in event.count:
		var fraction := float(i) / maxi(1, event.count - 1)
		var x := terrain.run_origin.x - lerpf(event.first, event.last, fraction)
		var z := terrain.run_origin.y
		if recovering:
			# Aim the initial spread down the actual return line, then leave it alone.
			var along := (pos.x - x) / maxf(1.0, pos.x - destination.x)
			z = lerpf(pos.y, destination.y, along) + side * rng.randf_range(40.0, 165.0)
		else:
			z += side * rng.randf_range(420.0, 900.0)
		var diameter: int = Storm.DIAMETERS[rng.randi_range(0, Storm.DIAMETERS.size() - 1)]
		var storm := Storm.new()
		storm.configure(terrain, sand, Vector2(x, z), diameter, rng.randi())
		if recovering:
			# Keep the future reward lane clear before the ramp starts rising.
			for site in $"../MirageField".sites:
				if site.consumed or not Jump.has_clearance(director, site.center.x):
					continue
				var lane := Reflection.reward_lane(terrain.world_seed, site.center) - 1
				var lip := Vector2(site.center.x - Jump.APPROACH - Jump.LENGTH,
						site.center.y + lane * Reflection.SPACING)
				storm.reserve_jump(lip)
		add_child(storm)
		live.append(storm)
		side = -side
