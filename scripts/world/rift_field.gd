extends Node3D

const Field := preload("res://scripts/world/rift_preview.gd")
const Mirage := preload("res://scripts/world/mirage_field.gd")
const LOOKAHEAD := 1400.0
const TOWER_MARGIN := 80.0
const EON_MARGIN := 240.0
const FALL_RADIUS := 1.5
const ENTRY_GRACE_SECONDS := 2.0
const ORIGINAL := &"rift_original_sand"

class Encounter:
	var start: int
	var earliest_trigger: float
	var tier: int
	var layout_seed: int

@onready var terrain: TerrainManager = $"../TerrainManager"
@onready var director: EonDirector = $"../EonDirector"
@onready var rider: GliderPlayer = $"../PlayerRig/Glider"
@onready var mirages: Mirage = $"../MirageField"
var pending: Array[Encounter] = []
var fields: Array[Field] = []
var _grace_left := 0.0


func _ready() -> void:
	rider.rift_field = self
	set_process(false)
	director.attempt_started.connect(_begin)
	director.eon_collected.connect(_clear)
	director.player_died.connect(_after_death_screen.unbind(1))
	terrain.sand_mesh_ready.connect(_cut_surface)


static func difficulty(level: int, roll: int) -> int:
	var thresholds: Vector2i
	if level <= 4:
		thresholds = Vector2i(80, 100)
	elif level <= 8:
		thresholds = Vector2i(55, 90)
	elif level <= 19:
		thresholds = Vector2i(30, 80)
	elif level <= 29:
		thresholds = Vector2i(15, 65)
	else:
		thresholds = Vector2i(10, 50)
	return 1 if roll < thresholds.x else (2 if roll < thresholds.y else 3)


static func plan(towers: Array[float], origin: float, start: float, finish: float,
		weather_seed: int, blocked: Array[Vector2]) -> Array[Encounter]:
	var result: Array[Encounter] = []
	var rng := RandomNumberGenerator.new()
	var east := -origin
	for i in towers.size():
		var west := -origin - towers[i]
		var low := maxf(east + TOWER_MARGIN, start + TOWER_MARGIN)
		var high := minf(west - TOWER_MARGIN, finish - EON_MARGIN) - Field.LENGTH
		east = west
		if low > finish:
			break
		rng.seed = hash([weather_seed, i])
		if high < low or rng.randf() >= 0.25:
			continue
		var slots := PackedInt32Array()
		for x in range(ceili(low / Field.ALIGN) * Field.ALIGN, floori(high) + 1, Field.ALIGN):
			var clear := true
			for zone in blocked:
				if x < zone.y and x + Field.LENGTH > zone.x:
					clear = false
					break
			if clear:
				slots.append(x)
		if slots.is_empty():
			continue
		var event := Encounter.new()
		event.start = slots[rng.randi_range(0, slots.size() - 1)]
		event.earliest_trigger = low
		event.tier = difficulty(i + 1, rng.randi_range(0, 99))
		event.layout_seed = rng.randi()
		result.append(event)
	return result


func _begin() -> void:
	_clear()
	if not director.is_rescuing_eon():
		return
	var blocked: Array[Vector2] = []
	for site in mirages.sites:
		if not site.consumed and TerrainManager.JumpDune.has_clearance(director, site.center.x):
			blocked.append(Vector2(-site.center.x - Mirage.ANNOUNCE, -site.center.x + Mirage.RAMP_END + 100.0))
	pending = plan(LevelRun.tower_x_offsets_from_origin(), terrain.run_origin.x,
			-rider.global_position.x, -director.get_eon_position().x,
			hash([terrain.world_seed, "rifts", director.retry_count]), blocked)
	set_process(not pending.is_empty())


func _after_death_screen() -> void:
	# The director announces the choice before the HUD's next update.
	# Leave one complete frame for the overlay to cover the falling rider.
	await get_tree().process_frame
	await get_tree().process_frame
	if director.awaiting_death_choice:
		_clear()


func _clear() -> void:
	set_process(false)
	_grace_left = 0.0
	pending.clear()
	if fields.is_empty():
		return
	for field in fields:
		field.hide()
		field.process_mode = Node.PROCESS_MODE_DISABLED
		field.queue_free()
	fields.clear()
	for surface in terrain.sand_surfaces().values():
		if surface.has_meta(ORIGINAL):
			surface.mesh = surface.get_meta(ORIGINAL)
			surface.remove_meta(ORIGINAL)
			surface.show()


func crossing() -> bool:
	var west := -rider.global_position.x
	for field in fields:
		if field._started and west >= field._start - 110 and west < field._start + Field.LENGTH:
			return true
	return false


func _process(delta: float) -> void:
	# Death leaves RESCUE immediately, well before the overlay appears.
	if rider.is_run_ended() and rider.get_end_reason() == "death":
		return
	if not director.is_rescuing_eon():
		_clear()
		return
	_grace_left = maxf(0.0, _grace_left - delta)
	if rider.is_run_ended() or rider.freeze or not rider.is_piloted():
		return
	var west := -rider.global_position.x
	while not pending.is_empty() and pending[0].start <= west + LOOKAHEAD:
		var event: Encounter = pending.pop_front()
		if west >= event.start + Field.LENGTH:
			continue
		var field := Field.new()
		field.setup(event.start, event.tier, event.layout_seed, event.earliest_trigger)
		fields.append(field)
		add_child(field)
	var blocked := mirages.trial_active() or GliderPlayer.Sandstorm.at(rider) != null
	for field in fields:
		if not field.built:
			continue
		if not field.visible:
			var surfaces := terrain.sand_surfaces()
			field.show()
			for key in surfaces:
				if field.touches(key):
					_cut_surface(key, surfaces[key])
		if not blocked and not field.settled:
			var was_started := field._started
			field.advance(delta)
			if not was_started and field._started:
				_grace_left = ENTRY_GRACE_SECONDS


func _cut_surface(key: Vector2i, surface: MeshInstance3D) -> void:
	var arrays: Array = []
	for field in fields:
		if not field.visible or not field.touches(key):
			continue
		if arrays.is_empty():
			if not surface.has_meta(ORIGINAL):
				surface.set_meta(ORIGINAL, surface.mesh)
			var original: ArrayMesh = surface.get_meta(ORIGINAL)
			arrays = original.surface_get_arrays(0)
		field.cut_patch(key, arrays)
	if arrays.is_empty():
		return
	surface.visible = not arrays[Mesh.ARRAY_INDEX].is_empty()
	if surface.visible:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		surface.mesh = mesh


func gap_at(pos: Vector3) -> Vector3:
	for field in fields:
		if field._started and -pos.x >= field._start and -pos.x < field._start + Field.LENGTH:
			return field.gap_at(pos)
	return Vector3.INF


func has_entry_grace() -> bool:
	return not is_zero_approx(_grace_left)


func fall_gap_at(pos: Vector3) -> Vector3:
	if has_entry_grace():
		return Vector3.INF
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
