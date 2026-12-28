extends Node3D

## One recovery encounter. Coordinates are metres west and north.
const Tear := preload("res://scripts/world/rift_tear.gd")
const Geology := preload("res://scripts/world/rift_geology.gd")
const EXTENT := 504
const STEP := 4
const ALIGN := 8
const ROWS := 10
const ROW_LENGTH := 80
const LENGTH := ROWS * ROW_LENGTH
const MIN_SPEED := 15.0
const CLOSE_CHANCE := 0.75
var difficulty: int = 1
const MAX_OFFSET := 12.0
const UPDATE_BUDGET_US := 3000
var _due: Array[Tear] = []
const LEAD := 50.0
const Sound := preload("res://scripts/world/rift_sound.gd")
var _sound := Sound.new()
var _waves: Array[Geology] = []
var _wave_starts: Array[int] = []
var _wave_ends: Array[int] = []
var _next_wave := 0
var _active_count := 0
var _prepared := 2

@onready var terrain: TerrainManager = $"../../TerrainManager"
@onready var _board: GliderPlayer = $"../../PlayerRig/Glider"
var _tears: Array[Tear] = []
var _start: int
var _trigger_x: float
var _close: bool
var built := false
var settled := false
var _sources: Array[Tear] = []
var _started := false
var _rock := ShaderMaterial.new()
var _rng := RandomNumberGenerator.new()
var _cut_cells := PackedByteArray()


func setup(start: int, tier: int, layout_seed: int, earliest_trigger: float) -> void:
	_start = start
	difficulty = tier
	_rng.seed = layout_seed
	_close = _rng.randf() < CLOSE_CHANCE
	_trigger_x = -maxf(earliest_trigger, _start + (40.0 if _close else -104.0))


func _ready() -> void:
	hide()
	set_process(false)
	_rock.shader = preload("res://shaders/rift_rock.gdshader")
	add_child(_sound)
	_sound.set_process(false)
	await _plan(_close, _rng.randf() < 0.35)
	_prepared = _sources.size()
	built = true


func _new_wave() -> Geology:
	var wave := Geology.new()
	add_child(wave)
	wave.set_process(false)
	return wave


func _reserve(area: Rect2i) -> bool:
	# Leave the original terrain and sinkhole cutouts intact where they overlap.
	for site in $"../../QuicksandField".sites.values():
		var reach := ceili(site.radius * 1.125 / STEP) * STEP + 8
		var center := Vector2i(-site.center.x, site.center.y)
		if area.intersects(Rect2i(center - Vector2i.ONE * reach, Vector2i.ONE * reach * 2)):
			return false
	for x in range(area.position.x, area.end.x, STEP):
		for z in range(area.position.y, area.end.y, STEP):
			_cut_cells[_cell_index(x, z)] = _tears.size() + 1
	return true


func gap_at(pos: Vector3) -> Vector3:
	var west := -pos.x
	if not _started or west < _start or west >= _start + LENGTH or absf(pos.z) >= EXTENT:
		return Vector3.INF
	var index := _cut_cells[_cell_index(floori(west), floori(pos.z))] - 1
	return _tears[index].gap_at(pos) if index >= 0 else Vector3.INF


func _cell_index(west: int, z: int) -> int:
	return ((west - _start) / STEP) * (2 * EXTENT / STEP) + (z + EXTENT) / STEP


func _plan(close: bool, simultaneous: bool) -> void:
	var tuning: Dictionary = Tear.LEVELS[difficulty - 1]
	_cut_cells.resize((LENGTH / STEP) * (2 * EXTENT / STEP))
	_cut_cells.fill(0)
	# Vary the boundaries between tears so no straight lane is always safe.
	var west := _start
	for row in ROWS:
		var delay := 0.0
		_waves.append(_new_wave())
		_wave_starts.append(west)
		var end := _start + (row + 1) * ROW_LENGTH
		if row < ROWS - 1:
			end += ALIGN * _rng.randi_range(-1, 1)
		var flanks := close and row == 0
		var leading := not close and row == 0
		var divide := _rng.randi_range(3, 6) * ALIGN * (-1 if _rng.randf() < 0.5 else 1)
		var south := -ALIGN * _rng.randi_range(24, 31)
		var north := ALIGN * _rng.randi_range(24, 31)
		var edges := [south, -ALIGN * _rng.randi_range(12, 14), 0 if flanks else divide,
				ALIGN * _rng.randi_range(12, 14), north]
		# Open up adjoining lanes for independent fractures to share the same sand.
		var paired: bool = row > 0 and _rng.randf() < tuning.paired
		var long_cut := row >= 2 and _rng.randf() < 0.18
		if long_cut:
			edges = [south, -152, 152, north]
		elif paired or leading or (not flanks and row != 1 and _rng.randf() < 0.35):
			edges.remove_at(2)
		# Begin each wave in the inner lanes, then spread to the outskirts.
		var order := [1, 2, 0, 3] if edges.size() == 5 else [1, 0, 2]
		for j: int in order:
			var area := Rect2i(west, edges[j], end - west, edges[j + 1] - edges[j])
			var flank := (2 * int(j) - 3) if flanks and j in [1, 2] else 0
			var intersect: bool = (paired and j == 1) or (row > 0 and _rng.randf() < tuning.crossing)
			var across := ((leading or long_cut or paired) and j == 1) or (flank == 0 and (row == 1 or _rng.randf() < 0.55))
			var reverse := flank == 0 and _rng.randf() < 0.5
			if not _add_tear(area, across, reverse, delay, flank, intersect, simultaneous):
				continue
			if flank != 0 or (leading and j == 1):
				_sources.append(_tears.back())
			await get_tree().process_frame
			if not simultaneous and flank != -1:
				delay += _rng.randf_range(0.28, 0.65)
		# Flank ruptures share the row's timing so steering wide cannot outrun
		# the wave. Offset the seams independently on each side.
		for side in [-1, 1]:
			var inner := north if side == 1 else -south
			var split := ALIGN * _rng.randi_range(40, 49)
			for outer in [split, EXTENT]:
				var z := inner if side == 1 else -int(outer)
				var area := Rect2i(west, z, end - west, outer - inner)
				var start := 0.0 if simultaneous else _rng.randf_range(0.18, 1.15)
				_add_tear(area, _rng.randf() < 0.8, _rng.randf() < 0.5, start, 0, _rng.randf() < tuning.outer, simultaneous)
				await get_tree().process_frame
				inner = outer
		_wave_ends.append(_tears.size())
		west = end


func _add_tear(area: Rect2i, across: bool, reverse: bool, delay: float, flank: int,
		intersect: bool, simultaneous: bool) -> bool:
	if not _reserve(area):
		return false
	var tear := Tear.new()
	tear.difficulty = difficulty
	add_child(tear)
	tear.prepare(area, terrain, _rock, _rng, across, reverse, delay, flank, intersect, simultaneous)
	_tears.append(tear)
	return true


func advance(delta: float) -> void:
	# Spread preparation over frames even after a fast entry.
	for i in 2:
		if _prepared >= _tears.size():
			break
		_waves[_wave_ends.bsearch(_prepared, false)].prepare(_tears[_prepared])
		_prepared += 1
	if not _started:
		if _board.global_position.x > _trigger_x or -_board.velocity.x < MIN_SPEED:
			return
		if -_board.global_position.x >= _start + LENGTH:
			return
		# Anchor a short runway once, including late triggers near a patch seam.
		var entry := Vector2(-_board.global_position.x, _board.global_position.z)
		var motion := Vector2(-_board.velocity.x, _board.velocity.z)
		var exit := entry + (motion * 0.5).limit_length(24.0)
		for tear in _tears:
			if tear.distance_to_area(entry) <= entry.distance_to(exit) + 10.0:
				tear.protect_entry(entry, exit)
		for row in ROWS:
			var end := _wave_starts[row + 1] if row + 1 < ROWS else _start + LENGTH
			if end >= entry.x - 4.0 and _wave_starts[row] <= exit.x + 4.0:
				_waves[row].protect_entry(entry, exit)
		for source in _sources:
			if _close:
				source.start_beside(_board.global_position)
			else:
				source.start_ahead(_board.global_position, _board.velocity, _rng.randf_range(-MAX_OFFSET, MAX_OFFSET))
			_waves[0].prepare(source)
		_started = true
	var deadline := Time.get_ticks_usec() + UPDATE_BUDGET_US
	var rider := Vector2(-_board.global_position.x, _board.global_position.z)
	_due.clear()
	# Only release new rows on westward progress. Once released they run
	# on real time, even when braking or riding back through the field.
	while _next_wave < ROWS:
		var lead := 20.0 if _close and _next_wave == 1 else LEAD
		if _next_wave > 0 and rider.x + lead < _wave_starts[_next_wave]:
			break
		_active_count = _wave_ends[_next_wave]
		while _prepared < _active_count:
			_waves[_next_wave].prepare(_tears[_prepared])
			_prepared += 1
		_waves[_next_wave].launch(_sound)
		_next_wave += 1
	var finished := _next_wave == ROWS
	for i in _active_count:
		var tear := _tears[i]
		if tear.finished:
			continue
		tear.pending += delta
		var distance := tear.distance_to_area(rider)
		if distance <= 100.0:
			tear.advance()
		else:
			var interval := 0.05 if distance <= 250.0 else (0.125 if distance <= 450.0 else 1.0 / 3.0)
			tear.priority = tear.pending / interval
			if tear.priority >= 1.0:
				_due.append(tear)
		finished = finished and tear.finished
	# Soft budget: nearby collision always stays current. Overdue work carries
	# its elapsed time forward, so distant openings catch up without replay.
	_due.sort_custom(func(a: Tear, b: Tear) -> bool: return a.priority > b.priority)
	for tear in _due:
		if Time.get_ticks_usec() >= deadline:
			break
		tear.advance()
	if finished:
		settled = true


func touches(key: Vector2i) -> bool:
	var bounds := Rect2(-_start - LENGTH, -EXTENT, LENGTH, 2 * EXTENT)
	return bounds.intersects(Rect2(Vector2(key) * ChunkBuilder.CHUNK_SIZE, Vector2.ONE * ChunkBuilder.CHUNK_SIZE), true)


func _occupied(west: int, z: int) -> bool:
	return west >= _start and west < _start + LENGTH and z >= -EXTENT and z < EXTENT and _cut_cells[_cell_index(west, z)] != 0


func cut_patch(key: Vector2i, arrays: Array) -> void:
	# All three densities share 8 m boundaries (2, 3 or 4 cells).
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var pitch := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var cells := (pitch - 1) / 32
	var kept := PackedInt32Array()
	var run := 0
	for i in range(0, indices.size(), 6):
		var corner := indices[i]
		var west := -key.x * 256 - (corner % pitch / cells + 1) * ALIGN
		var z := key.y * 256 + (corner / pitch / cells) * ALIGN
		if _occupied(west, z):
			if i > run:
				kept.append_array(indices.slice(run, i))
			run = i + 6
	kept.append_array(indices.slice(run))
	# Match the straight segments on the tear perimeter, including the
	# uncut neighbour when the boundary falls exactly on a chunk seam.
	for row in 33:
		for col in 33:
			var west := -key.x * 256 - col * ALIGN
			var z := key.y * 256 + row * ALIGN
			var base := (row * pitch + col) * cells
			if row < 32 and _occupied(west, z) != _occupied(west - ALIGN, z):
				for j in range(1, cells):
					vertices[base + j * pitch].y = lerpf(vertices[base].y, vertices[base + cells * pitch].y, float(j) / cells)
			if col < 32 and _occupied(west - ALIGN, z) != _occupied(west - ALIGN, z - ALIGN):
				for j in range(1, cells):
					vertices[base + j].y = lerpf(vertices[base].y, vertices[base + cells].y, float(j) / cells)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = kept
