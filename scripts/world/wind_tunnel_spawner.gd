extends Node3D

const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")
const TOWER_CLEARANCE := 115.0
const STREAM_RADIUS := 550.0
const UNLOAD_RADIUS := 650.0

@onready var _terrain: TerrainManager = $"../TerrainManager"
@onready var _board: GliderPlayer = $"../PlayerRig/Glider"
var _plans := {}
var _live := {}
var _last_position := Vector2.INF


func _process(_delta: float) -> void:
	var pos := Vector2(_board.global_position.x, _board.global_position.z)
	if pos.distance_squared_to(_last_position) < 20.0 * 20.0:
		return
	_last_position = pos
	refresh(pos)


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
	var count := maxi(1, roundi((west - east) / 590.0))
	var spacing := (west - east) / count
	var starts: Array[float] = []
	for i in count:
		var anchor := east + (i + 0.5) * spacing - 70.0
		starts.append(clampf(anchor + rng.randf_range(-80, 80), east + TOWER_CLEARANCE, west - TOWER_CLEARANCE - 250))
	for i in count:
		var route := _choose_route(terrain, rng, starts[i], _length(rng))
		routes.append(route)
		var next := starts[i + 1] if i + 1 < count else INF
		var limit := minf(west - TOWER_CLEARANCE, next - 100.0)
		# Build links westward. Eastbound chains are ridden in reverse order.
		for link in 2:
			if rng.randf() >= 0.2:
				break
			var reverse := route.finish.x > route.start.x
			var edge := route.start if reverse else route.finish
			var gap := rng.randf_range(50, 90)
			var approach := route.start.direction_to(route.finish) * (-1.0 if reverse else 1.0)
			var start := edge + approach.slerp(Vector2.LEFT, 0.5).rotated(rng.randf_range(-0.08, 0.08)) * gap
			var distance := terrain.run_origin.x - start.x
			var available := limit - distance
			if distance > next - 250.0 or available < 60.0:
				break
			var length := _length(rng)
			if length > available:
				length = rng.randf_range(60, minf(90.0, available))
			var finish := start + Vector2.LEFT * length
			var bend := _bend(rng, length)
			route = Tunnel.Route.new(finish, start, bend) if reverse else Tunnel.Route.new(start, finish, bend)
			routes.append(route)
	# Roll after placement so changing size weights never moves a seeded route.
	for route in routes:
		route.size_multiplier = _size_multiplier(rng.randi_range(0, 99))
	return routes
