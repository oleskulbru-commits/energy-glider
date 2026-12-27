extends Node3D

## Temporary starting-area preview. Coordinates are metres west and north.
const Tear := preload("res://scripts/world/rift_tear.gd")
const Geology := preload("res://scripts/world/rift_geology.gd")
const EXTENT := 500
const STEP := 4
const TRIGGER_X := -52.0
const ROWS := 10
const ROW_LENGTH := 80
const LENGTH := ROWS * ROW_LENGTH
const MIN_SPEED := 15.0
const CLOSE_CHANCE := 0.50
const MAX_OFFSET := 12.0
# Two-metre board plus half a metre of clearance at each end.
const FALL_RADIUS := 1.5

@onready var terrain: TerrainManager = $"../TerrainManager"
@onready var _board: GliderPlayer = $"../PlayerRig/Glider"
var _tears: Array[Tear] = []
var _start: int
var _started := false
var _rock := ShaderMaterial.new()
var _rng := RandomNumberGenerator.new()
var _cut_cells := PackedByteArray()


func _ready() -> void:
	_board.rift_field = self
	_rng.seed = hash([terrain.world_seed, "rift_swarm"])
	_rock.shader = preload("res://shaders/rift_rock.gdshader")
	var close := _rng.randf() < CLOSE_CHANCE
	_start = 12 if close else 156
	terrain.preparing_chunk_visuals.connect(_cut_patch)
	_plan(close, _rng.randf() < 0.35)


func _reserve(area: Rect2i) -> bool:
	# Leave the original terrain and sinkhole cutouts intact where they overlap.
	for site in $"../QuicksandField".sites.values():
		var reach := ceili(site.radius * 1.125 / STEP) * STEP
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


func fall_gap_at(pos: Vector3) -> Vector3:
	var center := gap_at(pos)
	if center == Vector3.INF:
		return Vector3.INF
	# Check around the rider so diagonal cracks and tapering tips can support the board.
	for i in 12:
		var offset := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 12.0) * FALL_RADIUS
		if gap_at(pos + offset) == Vector3.INF:
			return Vector3.INF
	return center


func safe_drop(pos: Vector3) -> Vector3:
	if gap_at(pos) == Vector3.INF:
		return pos
	for radius in range(2, 81, 2):
		for i in 16:
			var direction := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 16.0)
			var point := pos + direction * radius
			if gap_at(point) == Vector3.INF and gap_at(point - direction) == Vector3.INF:
				return point
	return pos


func _cell_index(west: int, z: int) -> int:
	return ((west - _start) / STEP) * (2 * EXTENT / STEP) + (z + EXTENT) / STEP


func _plan(close: bool, simultaneous: bool) -> void:
	_cut_cells.resize((LENGTH / STEP) * (2 * EXTENT / STEP))
	_cut_cells.fill(0)
	# Vary the boundaries between tears so no straight lane is always safe.
	var west := _start
	var delay := 0.0
	for row in ROWS:
		var wave_start := delay
		var end := _start + (row + 1) * ROW_LENGTH
		if row < ROWS - 1:
			end += STEP * _rng.randi_range(-2, 2)
		var flanks := close and row == 0
		var leading := not close and row == 0
		var divide := _rng.randi_range(6, 12) * STEP * (-1 if _rng.randf() < 0.5 else 1)
		var south := -STEP * _rng.randi_range(48, 62)
		var north := STEP * _rng.randi_range(48, 62)
		var edges := [south, -STEP * _rng.randi_range(23, 29), 0 if flanks else divide,
				STEP * _rng.randi_range(23, 29), north]
		# Open up adjoining lanes for independent fractures to share the same sand.
		var paired := row > 0 and _rng.randf() < 0.62
		var long_cut := row >= 2 and _rng.randf() < 0.18
		if long_cut:
			edges = [south, -148, 148, north]
		elif paired or leading or (not flanks and row != 1 and _rng.randf() < 0.35):
			edges.remove_at(2)
		# Begin each wave in the inner lanes, then spread to the outskirts.
		var order := [1, 2, 0, 3] if edges.size() == 5 else [1, 0, 2]
		for j: int in order:
			var area := Rect2i(west, edges[j], end - west, edges[j + 1] - edges[j])
			var flank := (2 * int(j) - 3) if flanks and j in [1, 2] else 0
			var intersect := (paired and j == 1) or (row > 0 and _rng.randf() < 0.18)
			var across := ((leading or long_cut or paired) and j == 1) or (flank == 0 and (row == 1 or _rng.randf() < 0.55))
			var reverse := flank == 0 and _rng.randf() < 0.5
			if not _add_tear(area, across, reverse, delay, flank, intersect, simultaneous):
				continue
			if not simultaneous and flank != -1:
				delay += _rng.randf_range(0.28, 0.65)
		# Flank ruptures share the row's timing so steering wide cannot outrun
		# the wave. Offset the seams independently on each side.
		for side in [-1, 1]:
			var inner := north if side == 1 else -south
			var split := STEP * _rng.randi_range(80, 98)
			for outer in [split, EXTENT]:
				var z := inner if side == 1 else -int(outer)
				var area := Rect2i(west, z, end - west, outer - inner)
				var start := 0.0 if simultaneous else wave_start + _rng.randf_range(0.18, 1.15)
				_add_tear(area, _rng.randf() < 0.8, _rng.randf() < 0.5, start, 0, _rng.randf() < 0.25, simultaneous)
				inner = outer
		west = end


func _add_tear(area: Rect2i, across: bool, reverse: bool, delay: float, flank: int,
		intersect: bool, simultaneous: bool) -> bool:
	if not _reserve(area):
		return false
	var tear := Tear.new()
	add_child(tear)
	tear.prepare(area, terrain, _rock, _rng, across, reverse, delay, flank, intersect, simultaneous)
	_tears.append(tear)
	return true


func _process(delta: float) -> void:
	if not _started:
		if _board.global_position.x > TRIGGER_X or -_board.velocity.x < MIN_SPEED:
			return
		if _start < -TRIGGER_X:
			_tears[0].start_beside(_board.global_position)
			_tears[1].start_beside(_board.global_position)
		else:
			_tears[0].start_ahead(_board.global_position, _board.velocity, _rng.randf_range(-MAX_OFFSET, MAX_OFFSET))
		var geology := Geology.new()
		add_child(geology)
		for tear in _tears:
			tear.schedule_eruptions(geology)
		geology.launch()
		_started = true
	var finished := true
	for tear in _tears:
		if not tear.advance(delta):
			finished = false
	if finished:
		set_process(false)


func _cut_patch(key: Vector2i, arrays: Array, _chunk: Node3D) -> void:
	var lateral_chunks := ceili(float(EXTENT) / ChunkBuilder.CHUNK_SIZE)
	if key.x < floori(float(-_start - LENGTH) / ChunkBuilder.CHUNK_SIZE) or key.x >= 0 or key.y < -lateral_chunks or key.y >= lateral_chunks:
		return
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var kept := PackedInt32Array()
	for i in range(0, indices.size(), 6):
		var corner := vertices[indices[i]]
		if corner.x >= -_start - LENGTH and corner.x < -_start and corner.z >= -EXTENT and corner.z < EXTENT:
			# A mesh cell's minimum X is its western edge.
			if _cut_cells[_cell_index(-roundi(corner.x) - STEP, roundi(corner.z))]:
				continue
		kept.append_array(indices.slice(i, i + 6))
	arrays[Mesh.ARRAY_INDEX] = kept



