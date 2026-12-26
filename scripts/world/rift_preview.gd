extends Node3D

## Temporary starting-area preview. Coordinates are metres west and north.
const Tear := preload("res://scripts/world/rift_tear.gd")
const EXTENT := 200
const STEP := 4
const TRIGGER_X := -52.0
const ROWS := 10
const ROW_LENGTH := 80
const LENGTH := ROWS * ROW_LENGTH
const MIN_SPEED := 15.0
const CLOSE_CHANCE := 0.50
const MAX_OFFSET := 12.0

@onready var terrain: TerrainManager = $"../TerrainManager"
@onready var _board: GliderPlayer = $"../PlayerRig/Glider"
var _tears: Array[Tear] = []
var _start: int
var _started := false
var _rock := ShaderMaterial.new()
var _rng := RandomNumberGenerator.new()
var _cut_cells := PackedByteArray()


func _ready() -> void:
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
			_cut_cells[_cell_index(x, z)] = 1
	return true


func _cell_index(west: int, z: int) -> int:
	return ((west - _start) / STEP) * (2 * EXTENT / STEP) + (z + EXTENT) / STEP


func _plan(close: bool, simultaneous: bool) -> void:
	_cut_cells.resize((LENGTH / STEP) * (2 * EXTENT / STEP))
	_cut_cells.fill(0)
	# Vary the boundaries between tears so no straight lane is always safe.
	var west := _start
	var delay := 0.0
	for row in ROWS:
		var end := _start + (row + 1) * ROW_LENGTH
		if row < ROWS - 1:
			end += STEP * _rng.randi_range(-2, 2)
		var flanks := close and row == 0
		var leading := not close and row == 0
		var divide := _rng.randi_range(6, 12) * STEP * (-1 if _rng.randf() < 0.5 else 1)
		var edges := [-EXTENT, -STEP * _rng.randi_range(23, 29), 0 if flanks else divide,
				STEP * _rng.randi_range(23, 29), EXTENT]
		if leading or (not flanks and row != 1 and _rng.randf() < 0.35):
			edges.remove_at(2)
		# Begin each wave in the inner lanes, then spread to the outskirts.
		var order := [1, 2, 0, 3] if edges.size() == 5 else [1, 0, 2]
		for j: int in order:
			var area := Rect2i(west, edges[j], end - west, edges[j + 1] - edges[j])
			if not _reserve(area):
				continue
			var tear := Tear.new()
			add_child(tear)
			var flank := (2 * int(j) - 3) if flanks and j in [1, 2] else 0
			var across := (leading and j == 1) or (flank == 0 and (row == 1 or _rng.randf() < 0.55))
			var reverse := flank == 0 and _rng.randf() < 0.5
			tear.prepare(area, terrain, _rock, _rng, across, reverse, delay, flank)
			_tears.append(tear)
			if not simultaneous and flank != -1:
				delay += _rng.randf_range(0.28, 0.65)
		west = end


func _process(delta: float) -> void:
	if not _started:
		if _board.global_position.x > TRIGGER_X or -_board.velocity.x < MIN_SPEED:
			return
		if _start < -TRIGGER_X:
			_tears[0].start_beside(_board.global_position)
			_tears[1].start_beside(_board.global_position)
		else:
			_tears[0].start_ahead(_board.global_position, _board.velocity, _rng.randf_range(-MAX_OFFSET, MAX_OFFSET))
		_started = true
	var finished := true
	for tear in _tears:
		if not tear.advance(delta):
			finished = false
	if finished:
		set_process(false)


func _cut_patch(key: Vector2i, arrays: Array, _chunk: Node3D) -> void:
	if key.x < floori(float(-_start - LENGTH) / ChunkBuilder.CHUNK_SIZE) or key.x >= 0 or key.y not in [-1, 0]:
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



