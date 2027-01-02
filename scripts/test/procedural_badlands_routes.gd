extends RefCounted

## Find low ground between towers before placing ramps or rocks.
## Each column is one westward step. A route can move at most two cells
## sideways per step, so even the widest detours have room to turn.
const STEP := 50.0
const LATERAL := 30.0
# Default to the short course, with the middle tower 46 m off the axis.
var _start := 250.0
var _columns := 41
var _center := 12
var _rows := 2 * _center + 1
var _tower_columns := PackedInt32Array([20])

var primary: PackedFloat32Array
var alternate: PackedFloat32Array


func _init(rng: RandomNumberGenerator, ground: Callable, barriers: PackedFloat32Array,
		towers: Array[Vector2] = [], departure_m := 0.0) -> void:
	var long_course := not towers.is_empty()
	if long_course:
		_start = 0.0
		_center = 15
		_rows = 2 * _center + 1
		_tower_columns.clear()
		for tower in towers:
			_tower_columns.append(roundi(-tower.x / STEP))
		_columns = _tower_columns[-1] + roundi(1000.0 / STEP) + 1
	var cost := PackedFloat32Array()
	cost.resize(_columns * _rows)
	var bias := 0.075 if long_course else rng.randf_range(0.02, 0.16)
	var exit_column := -1
	for i in _columns:
		var west := _start + i * STEP
		var at_tower := i in _tower_columns
		if at_tower:
			exit_column = i + ceili(departure_m / STEP)
		for j in _rows:
			var z := (j - _center) * LATERAL
			var index := i * _rows + j
			# Keep the wash off tower foundations on both courses.
			if (i <= 1 or i >= _columns - 2) and j != _center:
				cost[index] = INF
			elif at_tower and long_course and absi(j - _center) != 1:
				cost[index] = INF
			elif at_tower and not long_course and j != _center and j != _center + 3:
				cost[index] = INF
			elif not at_tower and i <= exit_column:
				# Both washes rejoin the launch line before turning toward
				# the next pass. A pad alone can stop against a cliff.
				cost[index] = 0.0 if j == _center else INF
			else:
				var rise: float = ground.call(Vector2(-west, z))
				cost[index] = rise * 0.21 + bias * absf(z) / LATERAL
				for barrier in barriers:
					if absf(west - barrier) < 85.0 and absf(z) < 89.0:
						cost[index] += 65.0
	var turn_cost := 0.81 if long_course else rng.randf_range(0.32, 1.1)
	primary = _trace(cost, turn_cost)

	# Choose the ridges to route around. The terrain cost decides
	# how early it opens and where it becomes cheaper to rejoin.
	# Use the preview's fork positions on the eight-tower course.
	var forks := 0b1101101001011 if long_course else rng.randi_range(1, 3)
	for leg in barriers.size():
		if (forks & (1 << (leg % 13))) == 0:
			continue
		var span := rng.randf_range(145.0, 375.0) if long_course else rng.randf_range(125.0, 370.0)
		for i in _columns:
			var distance := absf(_start + i * STEP - barriers[leg])
			if distance > span:
				continue
			for j in _rows:
				var z := (j - _center) * LATERAL
				var separation := absf(z - primary[i])
				var penalty := 1.0 - smoothstep(0.0, span, distance)
				cost[i * _rows + j] += penalty * maxf(0.0, 14.0 - separation * 0.06)
				if distance < 60.0 and z * primary[i] >= 0.0:
					cost[i * _rows + j] += 90.0
	alternate = _trace(cost, turn_cost)


func _trace(cost: PackedFloat32Array, turn_cost: float) -> PackedFloat32Array:
	# Dynamic programming on a westbound grid. A short, steep crossing
	# can lose to a longer route that follows the edge of a mesa.
	var total := cost.duplicate()
	var previous := PackedInt32Array()
	previous.resize(total.size())
	for i in range(1, _columns):
		for j in _rows:
			var index := i * _rows + j
			var best := INF
			for k in range(maxi(0, j - 2), mini(_rows, j + 3)):
				var score := total[(i - 1) * _rows + k] + turn_cost * (j - k) * (j - k)
				if score < best:
					best = score
					previous[index] = k
			total[index] += best
	var path := PackedFloat32Array()
	path.resize(_columns)
	var row := _center
	for i in range(_columns - 1, -1, -1):
		path[i] = (row - _center) * LATERAL
		row = previous[i * _rows + row]

	# Round the grid corners into banks, retaining the tower clearances.
	for pass_index in 3:
		var prior := path.duplicate()
		for i in range(1, _columns - 1):
			if i not in _tower_columns:
				path[i] = (prior[i - 1] + 2.0 * prior[i] + prior[i + 1]) * 0.25
	return path


func offset(west: float, outside := false) -> float:
	var path := alternate if outside else primary
	var t := (west - _start) / STEP
	if t <= 0.0 or t >= _columns - 1:
		return 0.0
	var i := floori(t)
	return cubic_interpolate(path[i], path[i + 1], path[maxi(0, i - 1)], path[mini(_columns - 1, i + 2)], t - i)
