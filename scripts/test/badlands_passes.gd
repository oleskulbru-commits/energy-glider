extends RefCounted

const Heights := preload("res://scripts/test/badlands_height.gd")

## An outlet for each valley, including ones formed incidentally by the rock
## noise. Search once in world space. The workers only read the finished maps.
const STEP := 16
const HALF_WIDTH := 1152
const ROWS := 2 * HALF_WIDTH / STEP + 1
const RISE := 1.5  # Metres of uphill per step, before the gentle base grade.
const RADIUS := 15.0
const SAMPLE := STEP / 2
const SAMPLES := 2 * HALF_WIDTH / SAMPLE + 1
const MAX_RISE := SAMPLE * 0.20
# Even on the densest (2 m) mesh, opposite displacements of 14 cm
# leave the steepest outlet below the board's 35% uphill grade.
const DETAIL := 0.14
const PAD := 6
const STRIDE := SAMPLES + 2 * PAD
const UNTOUCHED := 200.0
const LANE := 1
const CUT := 2


class Survey:
	var first: int
	var columns: int
	var ground := PackedFloat32Array()
	var bank := PackedFloat32Array()
	var cost := PackedFloat32Array()
	var downstream := PackedInt32Array()
	var reserved := PackedByteArray()

	func _init(start: int, finish: int, relief: Callable, wash: Callable) -> void:
		first = start
		columns = (finish - start) / STEP + 1
		ground.resize(columns * ROWS)
		bank.resize(ground.size())
		cost.resize(ground.size())
		cost.fill(INF)
		downstream.resize(ground.size())
		downstream.fill(-1)
		reserved.resize(ground.size())
		for i in ground.size():
			var p := point(i)
			ground[i] = relief.call(p)
			if wash.call(p) <= STEP * 0.5:
				cost[i] = 0.0

	func point(i: int) -> Vector2:
		return Vector2(-first - (i / ROWS) * STEP, (i % ROWS) * STEP - HALF_WIDTH)

	func protect(mesas: Array, arches: Array) -> void:
		# Do not solve a blockage by cutting away a jump or by routing
		# through an arch pier. Leave the runout beyond each landing free.
		for mesa in mesas:
			var a: Vector2 = mesa.lip - mesa.direction * (mesa.foot - 38.0)
			var b: Vector2 = mesa.lip + mesa.direction * (mesa.gap + 220.0 if mesa.gap > 0.0 else 35.0)
			var length := a.distance_to(b)
			var bounds := Rect2(a, Vector2.ZERO).expand(b).grow(36.0)
			for x in range(maxi(0, floori((-bounds.end.x - first) / STEP)),
					mini(columns, ceili((-bounds.position.x - first) / STEP) + 1)):
				for row in range(maxi(0, floori((bounds.position.y + HALF_WIDTH) / STEP)),
						mini(ROWS, ceili((bounds.end.y + HALF_WIDTH) / STEP) + 1)):
					var i := x * ROWS + row
					var p := point(i)
					var along := (p - a).dot(mesa.direction)
					if along > 0 and along < length and absf((p - a).cross(mesa.direction)) < 34:
						reserved[i] = 1
		for arch in arches:
			var center := roundi((-arch.x - first) / STEP)
			for x in range(maxi(0, center - 1), mini(columns, center + 2)):
				for row in ROWS:
					if absf(row * STEP - HALF_WIDTH - arch.y) < 39.0:
						reserved[x * ROWS + row] = 1

	func find_outlets() -> void:
		# Work back from the washes. Forward, diagonal and both sideways
		# moves are legal, so a detour can skirt a mesa without a U-turn.
		for x in range(columns - 1, -1, -1):
			var lo := x * ROWS
			var hi := lo + ROWS - 1
			for i in range(lo, hi + 1):
				var high := maxf(ground[maxi(lo, i - 1)], ground[mini(hi, i + 1)])
				if x > 0:
					high = maxf(high, ground[i - ROWS])
				if x + 1 < columns:
					high = maxf(high, ground[i + ROWS])
				bank[i] = maxf(ground[i], high)
				if reserved[i]:
					cost[i] = INF
				elif x + 1 < columns and cost[i] > 0.0:
					for k in range(maxi(lo, i - 1), mini(hi, i + 1) + 1):
						try_step(i, k + ROWS, 1.0 if k == i else 1.3)
			for i in range(lo + 1, hi + 1):
				try_step(i, i - 1, 1.5)
			for i in range(hi - 1, lo - 1, -1):
				try_step(i, i + 1, 1.5)

	func try_step(i: int, j: int, length: float) -> void:
		if reserved[i] or cost[j] >= cost[i]:
			return
		# Prefer natural saddles and wide turns over lowering a cliff.
		var cut := maxf(0.0, ground[j] - ground[i] - RISE)
		var narrow := maxf(0.0, bank[j] - ground[j] - 6.0)
		var via := cost[j] + cut + narrow * 0.013 + length * 0.07
		if via < cost[i]:
			cost[i] = via
			downstream[i] = j

	func floor_limits() -> PackedFloat32Array:
		var limit := PackedFloat32Array()
		limit.resize(ground.size())
		limit.fill(INF)
		for i in ground.size():
			# Include the valley floor and broad upper terraces. A point
			# halfway up a cliff face does not need its own escape route.
			if cost[i] == INF or (ground[i] > 1.3 and bank[i] - ground[i] > 2.6):
				continue
			var height := ground[i]
			var j := i
			while j >= 0 and limit[j] > height:
				limit[j] = height
				j = downstream[j]
				if j >= 0:
					height = minf(height + RISE, ground[j])
		return limit


var _origin: Vector2
var _length: int
var _ceiling := PackedFloat32Array()
var _lanes := PackedByteArray()
var _surface: Array[PackedFloat32Array] = []
var _fill := PackedFloat32Array()


func _init(start: int, finish: int, relief: Callable, wash: Callable, mesas: Array, arches: Array) -> void:
	var grid := Survey.new(start, finish, relief, wash)
	grid.protect(mesas, arches)
	grid.find_outlets()
	var limit := grid.floor_limits()
	# Pad beyond the survey so even the outermost cuts blend back into rock.
	_origin = Vector2(start, -HALF_WIDTH) - Vector2.ONE * PAD * SAMPLE
	_length = (grid.columns - 1) * 2 + 1 + 2 * PAD
	_ceiling.resize(_length * STRIDE)
	_ceiling.fill(UNTOUCHED)
	_lanes.resize(limit.size())
	for i in limit.size():
		if limit[i] == INF:
			continue
		var j := grid.downstream[i]
		# Keep through traffic clear of boulders, including the natural
		# approaches on either side of a cut. Leave room for rocks in bays.
		if j >= 0 and grid.downstream[j] >= 0:
				_lanes[grid.downstream[j]] |= LANE
		if grid.ground[i] > limit[i] + 0.85:
			_open(i, limit[i])
		elif j >= 0 and maxf(grid.bank[i], grid.bank[j]) > limit[i] + 3.0:
			# A thin rib can fit entirely between two survey points.
			var middle: float = relief.call(grid.point(i).lerp(grid.point(j), 0.5))
			if middle > limit[i] + RISE:
				_open(i, limit[i])


## Survey the finished ground, including dunes, banks and the first pass's
## cuts. Each worker gets its own noise generators and terrain caches.
func grade_outlets(make_field: Callable, exit_z: float, shape_ridges := Callable()) -> void:
	var columns := _length - 2 * PAD
	var workers := clampi(OS.get_processor_count() - 1, 1, 8)
	var fields: Array[DuneHeight] = []
	var strips: Array[PackedFloat32Array] = []
	strips.resize(workers)
	for i in workers:
		fields.append(make_field.call())
	var task := WorkerThreadPool.add_group_task(_sample_strip.bind(fields, strips), workers, workers)
	WorkerThreadPool.wait_for_group_task_completion(task)
	var ground := PackedFloat32Array()
	for strip in strips:
		ground.append_array(strip)
	# Grade the finished rock surface, including the rim of every cap. Keep
	# the original survey for the correction applied to the finer mesh.
	var surface: PackedFloat32Array = shape_ridges.call(ground) if shape_ridges.is_valid() else ground

	# Work east from one exit in the wash at the end of the survey. Keep
	# each 8 m strip west-to-east, including both shared endpoints.
	var exit_row := roundi((exit_z + HALF_WIDTH) / SAMPLE)
	var west := PackedFloat32Array()
	_surface.resize(columns - 1)
	for col in range(columns - 1, -1, -1):
		var lo := col * SAMPLES
		var floor_y := _grade_column(surface.slice(lo, lo + SAMPLES), west, MAX_RISE, exit_row)
		if not west.is_empty():
			var x := -_origin.x - (PAD + col + 0.5) * SAMPLE
			var chunk := floori(x / ChunkBuilder.CHUNK_SIZE)
			var steps := (ChunkBuilder.verts_per_side_for_chunk(chunk) - 1) / (ChunkBuilder.COLLISION_VERTS_PER_SIDE - 1)
			_surface[col] = _grade_strip(west, floor_y, steps)
		for row in SAMPLES:
			if floor_y[row] > surface[lo + row]:
				_lanes[roundi(col * 0.5) * ROWS + roundi(row * 0.5)] |= LANE
			ground[lo + row] = floor_y[row] - ground[lo + row]
		west = floor_y
	_fill = ground


# A ridge can pinch off a ledge halfway between two open columns. Solve
# each intermediate mesh column as well. A passable westward step stays
# passable because its linear interpolation already meets the grade.
func _grade_strip(west: PackedFloat32Array, east: PackedFloat32Array, steps: int) -> PackedFloat32Array:
	var strip := west.duplicate()
	var next := west
	var ground := PackedFloat32Array()
	ground.resize(SAMPLES)
	for k in range(1, steps):
		var t := float(k) / steps
		for row in SAMPLES:
			ground[row] = lerpf(west[row], east[row], t)
		next = _grade_column(ground, next, MAX_RISE / steps)
		strip.append_array(next)
	strip.append_array(east)
	return strip


func _grade_column(ground: PackedFloat32Array, west: PackedFloat32Array,
		rise: float, exit_row := -1) -> PackedFloat32Array:
	var floor_y := ground.duplicate()
	var side := PackedInt32Array()
	side.resize(SAMPLES)
	# First choose the lower of the two lateral spill heights. Allowing
	# uphill here would let two neighbours point back at each other.
	for i in SAMPLES:
		if west.is_empty() and i == exit_row:
			continue
		var needed := west[i] - rise if not west.is_empty() else INF
		if i > 0 and needed > ground[i] and floor_y[i - 1] < needed:
			needed = floor_y[i - 1]
			side[i] = -1
		floor_y[i] = maxf(ground[i], needed)
	for i in range(SAMPLES - 2, -1, -1):
		if floor_y[i] > ground[i] and floor_y[i + 1] < floor_y[i]:
			floor_y[i] = maxf(ground[i], floor_y[i + 1])
			side[i] = 1
	# Grade back down from the chosen outlets. Only raise trapped ground.
	for i in range(1, SAMPLES):
		if side[i] == -1:
			floor_y[i] = maxf(ground[i], floor_y[i - 1] - MAX_RISE)
	for i in range(SAMPLES - 2, -1, -1):
		if side[i] == 1:
			floor_y[i] = maxf(ground[i], floor_y[i + 1] - MAX_RISE)
	return floor_y


func _sample_strip(index: int, fields: Array[DuneHeight], strips: Array[PackedFloat32Array]) -> void:
	var columns := _length - 2 * PAD
	var first := columns * index / fields.size()
	var end := columns * (index + 1) / fields.size()
	# Use local heights with the same biome coverage as the mesh. Apply the
	# shared crossing grade once, after fitting the outlets.
	var field := fields[index] as Heights
	var strip := PackedFloat32Array()
	strip.resize((end - first) * SAMPLES)
	for col in range(first, end):
		var x := -_origin.x - (PAD + col) * SAMPLE
		for row in SAMPLES:
			strip[(col - first) * SAMPLES + row] = field._terrain_height(x, row * SAMPLE - HALF_WIDTH)
	strips[index] = strip


func surface_height(p: Vector2, natural: float) -> float:
	if _surface.is_empty():
		return natural
	var grid := (Vector2(-p.x, p.y) - _origin) / SAMPLE - Vector2.ONE * PAD
	var last := Vector2(_length - 2 * PAD - 1, SAMPLES - 1)
	var edge := grid.clamp(Vector2.ZERO, last)
	var cell := edge.floor().min(last - Vector2.ONE)
	var i := int(cell.x) * SAMPLES + int(cell.y)
	var f := edge - cell
	var fill := lerpf(lerpf(_fill[i], _fill[i + 1], f.y),
			lerpf(_fill[i + SAMPLES], _fill[i + SAMPLES + 1], f.y), f.x)
	if edge != grid:
		return natural + fill * (1.0 - smoothstep(0.0, PAD, grid.distance_to(edge)))

	# A narrow rib between survey points can still block an otherwise
	# valid path. Bound the fine mesh against the graded surface, keeping
	# extra relief inside steep banks where a rider can descend sideways.
	var strip := _surface[int(cell.x)]
	var steps := strip.size() / SAMPLES - 1
	var along := (1.0 - f.x) * steps
	var k := mini(floori(along), steps - 1)
	var j := k * SAMPLES + int(cell.y)
	var a := lerpf(strip[j], strip[j + SAMPLES], along - k)
	var b := lerpf(strip[j + 1], strip[j + SAMPLES + 1], along - k)
	var level := lerpf(a, b, f.y)
	var detail := DETAIL
	if f.y > 0.0 and f.y < 1.0 and absf(a - b) > MAX_RISE + 0.01:
		detail += absf(a - b) / SAMPLE
	return clampf(natural + fill, level - detail, level + detail)


func _open(i: int, height: float) -> void:
	_lanes[i] |= CUT
	var x := (i / ROWS) * 2 + PAD
	var y := (i % ROWS) * 2 + PAD
	for dx in range(1 - PAD, PAD):
		for dy in range(1 - PAD, PAD):
			var d := Vector2(dx, dy).length() * SAMPLE
			var k := (x + dx) * STRIDE + y + dy
			var rim := maxf(d - RADIUS, 0.0)
			_ceiling[k] = minf(_ceiling[k], height + 0.22 * rim * rim)


func height(p: Vector2, relief: float) -> float:
	if relief <= 0.0:
		return relief
	var x := (-p.x - _origin.x) / SAMPLE
	var y := (p.y - _origin.y) / SAMPLE
	if x < 0 or y < 0 or x >= _length - 1 or y >= STRIDE - 1:
		return relief
	var i := floori(x) * STRIDE + floori(y)
	var f := y - floorf(y)
	var a := lerpf(_ceiling[i], _ceiling[i + 1], f)
	var b := lerpf(_ceiling[i + STRIDE], _ceiling[i + STRIDE + 1], f)
	return minf(relief, lerpf(a, b, x - floorf(x)))


# Cap vertices lie on the finer outlet survey. Leave a full step around
# each cut untouched, including the first vertex outside the driving lane.
func on_cut_floor(col: int, row: int) -> bool:
	var reach := ceili(RADIUS / SAMPLE)
	for x in range(maxi(0, (col - reach + 1) / 2), mini(_lanes.size() / ROWS, (col + reach) / 2 + 1)):
		for z in range(maxi(0, (row - reach + 1) / 2), mini(ROWS, (row + reach) / 2 + 1)):
			if _lanes[x * ROWS + z] & CUT and Vector2i(x * 2 - col, z * 2 - row).length_squared() <= reach * reach:
				return true
	return false


func clear_for_rock(p: Vector2, radius: float, cliff_bottom := -INF) -> bool:
	var center := (Vector2(-p.x, p.y) - _origin - Vector2.ONE * PAD * SAMPLE) / STEP
	# Keep a full sample either side of cuts under outcrops. The main riding
	# lines, jumps and arch approaches have their own wider exclusion zones.
	var margin := RADIUS if cliff_bottom == -INF else float(SAMPLE)
	var r := (margin + radius) / STEP
	for x in range(maxi(0, ceili(center.x - r)), mini(_lanes.size() / ROWS, floori(center.x + r) + 1)):
		for y in range(maxi(0, ceili(center.y - r)), mini(ROWS, floori(center.y + r) + 1)):
			if _lanes[x * ROWS + y] and center.distance_squared_to(Vector2(x, y)) < r * r:
				if cliff_bottom == -INF or _blocks_outlet(x, y, cliff_bottom):
					return false
	return true


# Loose boulders can sit on any floor. A cliff spans several elevations,
# including its buried back. Guard cuts and narrow passes at riding height
# without clearing the whole hillside above them.
func _blocks_outlet(x: int, y: int, bottom: float) -> bool:
	var col := 2 * x
	var row := 2 * y
	if col < 2 or col + 2 >= _surface.size() or row < 2 or row + 2 >= SAMPLES:
		return true
	var strip := _surface[col]
	var i := strip.size() - SAMPLES + row
	var ground := strip[i]
	if bottom > ground + 8.0:
		return false
	if _lanes[x * ROWS + y] & CUT:
		return true
	var west := _surface[col + 2]
	var east := _surface[col - 2]
	var across := minf(strip[i - 2], strip[i + 2])
	var along := minf(west[west.size() - SAMPLES + row], east[east.size() - SAMPLES + row])
	return maxf(across, along) > ground + 2.0 * RISE
