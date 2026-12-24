extends Node3D

const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")
const TOWER_CLEARANCE := 115.0
const STREAM_RADIUS := 550.0
const UNLOAD_RADIUS := 650.0
const TEST_IN_NORMAL_PLAY := true
## Mouth sits west of spawn so a short westbound ride enters the tunnel.
const PREVIEW_WEST_M := 70.0
const PREVIEW_LENGTH_M := 120.0
const PREVIEW_Z_M := 0.0

@onready var _terrain: TerrainManager = $"../TerrainManager"
@onready var _board: GliderPlayer = $"../PlayerRig/Glider"
@onready var _director: EonDirector = $"../EonDirector"
var _plans := {}
var _live := {}
var _last_position := Vector2.INF
var _wind_time := 0.0
var _preview: Tunnel


func _ready() -> void:
	set_physics_process(false)
	_director.attempt_started.connect(_begin_recovery)
	_director.eon_collected.connect(_end_recovery)
	_director.player_died.connect(_end_recovery.unbind(1))
	if TEST_IN_NORMAL_PLAY:
		_spawn_preview()


func _spawn_preview() -> void:
	var start := _terrain.run_origin + Vector2(-PREVIEW_WEST_M, PREVIEW_Z_M)
	var finish := start + Vector2(-PREVIEW_LENGTH_M, 0.0)
	var route := Tunnel.Route.new(start, finish)
	_preview = Tunnel.new()
	_preview.name = "OpeningWindTunnel"
	add_child(_preview)
	_preview.build(_terrain, route)


func _begin_recovery() -> void:
	if _director.is_rescuing_eon():
		_last_position = Vector2.INF
		set_physics_process(true)


func _end_recovery() -> void:
	if not is_physics_processing():
		return
	set_physics_process(false)
	for tunnel in _live.values():
		tunnel.fade_out()
	_live.clear()
	_board.clear_wind_momentum()


func _physics_process(delta: float) -> void:
	# Run time keeps advancing for unloaded routes, but pauses with gameplay.
	_wind_time += delta
	var pos := Vector2(_board.global_position.x, _board.global_position.z)
	if pos.distance_squared_to(_last_position) >= 20.0 * 20.0:
		_last_position = pos
		refresh(pos)
	for route in _live:
		_live[route].update_gust(route, _wind_time)


func refresh(pos: Vector2) -> void:
	var west := _terrain.run_origin.x - pos.x
	var wanted := {}
	var east_edge := 0.0
	for offset in LevelRun.tower_x_offsets_from_origin():
		var west_edge := -offset
		if east_edge > west + UNLOAD_RADIUS:
			break
		if west_edge >= west - UNLOAD_RADIUS:
			if not _plans.has(offset):
				_plans[offset] = plan_segment(_terrain, east_edge, west_edge)
			for route: Tunnel.Route in _plans[offset]:
				var nearest := Geometry2D.get_closest_point_to_segment(pos, route.start, route.finish)
				var radius := UNLOAD_RADIUS if _live.has(route) else STREAM_RADIUS
				if pos.distance_squared_to(nearest) > radius * radius:
					continue
				wanted[route] = true
				if not _live.has(route):
					var tunnel := Tunnel.new()
					add_child(tunnel)
					tunnel.build(_terrain, route)
					tunnel.update_gust(route, _wind_time)
					_live[route] = tunnel
		east_edge = west_edge
	for route in _live.keys():
		if not wanted.has(route):
			_live[route].queue_free()
			_live.erase(route)


static func _size_multiplier(roll: int) -> float:
	# Percentile bands: 65% standard, then 20%, 10%, 4%, and 1%.
	if roll < 65:
		return 1.0
	if roll < 85:
		return 1.5
	if roll < 95:
		return 2.0
	if roll < 99:
		return 2.5
	return 3.0


static func _length(rng: RandomNumberGenerator) -> float:
	var roll := rng.randf()
	if roll < 0.35:
		return rng.randf_range(60, 90)
	if roll < 0.85:
		return rng.randf_range(100, 150)
	return rng.randf_range(180, 250)


static func _bend(rng: RandomNumberGenerator, length: float) -> float:
	if length < 180.0 or rng.randf() < 0.5:
		return 0.0
	return length * rng.randf_range(0.065, 0.085) * (-1 if rng.randf() < 0.5 else 1)


static func _choose_route(terrain: TerrainManager, rng: RandomNumberGenerator,
		west: float, length: float) -> Tunnel.Route:
	var roll := rng.randf()
	var diagonal := roll >= 0.7 and roll < 0.9
	var eastbound := roll >= 0.9
	var bend := _bend(rng, length)
	var best: Tunnel.Route
	var best_score := INF
	# Favor lower corridors without forcing every tunnel into the same valley.
	for trial in 3:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var lateral := rng.randf_range(15.0, 120.0) * side
		var angle := deg_to_rad(rng.randf_range(19, 32)) if diagonal else 0.0
		var start := terrain.run_origin + Vector2(-west, lateral)
		var finish := start + Vector2(-cos(angle), -side * sin(angle)) * length
		var candidate := Tunnel.Route.new(finish, start, bend) if eastbound else Tunnel.Route.new(start, finish, bend)
		var score := 0.0
		for t in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var point := candidate.point_at(t)
			score += terrain.sample_height(point.x, point.y)
		if score < best_score:
			best = candidate
			best_score = score
	return best


static func plan_segment(terrain: TerrainManager, east: float, west: float) -> Array[Tunnel.Route]:
	# Independent seeds keep layout stable when streaming in reverse or retrying.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([terrain.world_seed, int(east), "wind"])
	var routes: Array[Tunnel.Route] = []
	var span := west - east
	var count := maxi(1, roundi(span / 285.0))
	# Reserve space for every route, including short links. Distribute spare
	# distance among independent gusts instead of squeezing out the chains.
	var lengths: Array[float] = []
	var gaps: Array[float] = []
	var chain_size := 0
	var groups := 0
	var spare := span - 2.0 * TOWER_CLEARANCE
	for i in count:
		var linked := i > 0 and chain_size < 3 and rng.randf() < 0.2
		chain_size = chain_size + 1 if linked else 1
		if not linked:
			groups += 1
		var gap := rng.randf_range(50.0, 90.0) if linked else 0.0
		gaps.append(gap)
		spare -= gap if linked or i == 0 else 90.0
		var length := _length(rng)
		if length > spare - (count - i - 1) * 150.0:
			length = 60.0
		lengths.append(length)
		spare -= length

	var cursor := east + TOWER_CLEARANCE
	var share := spare / groups
	var previous_jitter := 0.0
	var first := 0
	while first < count:
		var end := first + 1
		while end < count and gaps[end] > 0.0:
			end += 1
		var jitter := rng.randf_range(-0.25, 0.25) * share
		cursor += (share * 0.5 if first == 0 else 90.0 + share) + jitter - previous_jitter
		previous_jitter = jitter
		var route := _choose_route(terrain, rng, cursor, lengths[first])
		var reverse := route.finish.x > route.start.x
		var largest := 1.0
		for i in range(first, end):
			if i > first:
				var edge := route.start if reverse else route.finish
				var approach := route.start.direction_to(route.finish) * (-1.0 if reverse else 1.0)
				var heading := approach.slerp(Vector2.LEFT, 0.5).rotated(rng.randf_range(-0.08, 0.08))
				var start := edge + heading * gaps[i]
				var finish := start + Vector2.LEFT * lengths[i]
				var bend := _bend(rng, lengths[i])
				route = Tunnel.Route.new(finish, start, bend) if reverse else Tunnel.Route.new(start, finish, bend)
			route.size_multiplier = _size_multiplier(rng.randi_range(0, 99))
			largest = maxf(largest, route.size_multiplier)
			routes.append(route)
			cursor += lengths[i] + gaps[i]
		# Start the next gust downstream, including on eastbound chains.
		var gust := Tunnel.Gust.new(rng, largest)
		for i in range(first, end):
			routes[i].gust = gust
			routes[i].delay = 3.0 * (end - 1 - i if reverse else i - first)
		first = end
	return routes
