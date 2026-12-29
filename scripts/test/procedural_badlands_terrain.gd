extends "res://scripts/test/badlands_terrain.gd"

const Field := preload("res://scripts/test/procedural_badlands_height.gd")
const Plan := preload("res://scripts/test/procedural_badlands_plan.gd")
const MAP_WIDTH := 2560.0

var _crossing: Plan
var _passes: Field.Passes
var surveying := false:
	set(value):
		if value == surveying:
			return
		surveying = value
		for chunk in _active_chunks.values():
			_set_map_visibility(chunk)


class SeededScatter extends Scatter:
	func _place_landmarks(bounds: Rect2) -> void:
		var section := (_field as Field).plan_at(bounds.get_center().y)
		_place_arch(bounds, section.arch)
		for mesa in section.mesas:
			var at := mesa.lip - mesa.direction * 0.55 * mesa.cap
			at += mesa.direction.orthogonal() * signf(mesa.lip.y) * (mesa.half_width + 32.0)
			if bounds.has_point(at):
				_cluster(at, _rng.randi_range(Rocks.PILLAR, Rocks.RUBBLE - 1), 0.93, mesa.direction.angle())

	func _clear(p: Vector2, radius: float) -> bool:
		var field := _field as Field
		return field.passes.clear_for_rock(p, radius) and field.plan_at(p.y).clear_for_rock(p, radius)


func layout() -> Plan:
	return _crossing


func _prewarm_height_cache() -> void:
	# Plan once before launching chunk jobs. Workers read the same layout
	# and keep their own height, triangle and neighbouring section caches.
	var field := Field.new(world_seed)
	field.width_scale = width_scale
	_crossing = field.plan_at(0.0)
	# The survey reaches into both neighbouring sections. Their jumps
	# must stay intact even where a side valley crosses the seam.
	var mesas: Array[Plan.Mesa] = []
	var arches: Array[Vector2] = []
	for z in [-Plan.SPAN, 0.0, Plan.SPAN]:
		var section := field.plan_at(z)
		mesas.append_array(section.mesas)
		arches.append(section.arch)
	_passes = Field.Passes.new(400, 2112, field.relief_at, _crossing.wash_distance, mesas, arches)
	_passes.grade_outlets(_new_field, _crossing.routes.offset(2112))
	super._prewarm_height_cache()


func course_ready() -> bool:
	return _resident == _cliff_window() and super.course_ready()


func _new_field() -> Heights:
	var field := Field.new(world_seed)
	field.width_scale = width_scale
	field._plans[0] = _crossing
	field.passes = _passes
	return field


func _new_scatter() -> Scatter:
	return SeededScatter.new()


func _has_cliffs(key: Vector2i) -> bool:
	return key.x >= BASIN.position.x and key.x < BASIN.end.x


func _cliff_window() -> Rect2i:
	if surveying:
		var viewport := get_viewport().get_visible_rect().size
		var rows := ceili(0.5 * MAP_WIDTH * viewport.y / maxf(1.0, viewport.x) / CHUNK_SIZE)
		return Rect2i(-10, -rows, 11, 2 * rows)
	# Keep the approach skyline visible as in the six-plateau course, but
	# slide the window north/south with the player instead of ending it.
	var window := BASIN
	window.position.y += roundi(_get_track_position().z / CHUNK_SIZE)
	return window


func _update_streaming() -> void:
	var window := _cliff_window()
	if window != _resident:
		_resident = window
		_request_cliff_window()
	super._update_streaming()
	if _distant_dunes:
		_distant_dunes.visible = not surveying


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if _has_cliffs(payload.chunk_key):
		chunk.tree_exiting.connect(_forget_chunk.bind(payload.chunk_key))
		if surveying:
			_set_map_visibility(chunk)
	return chunk


func _forget_chunk(key: Vector2i) -> void:
	(_height_sampler as Field).cliff_grids.erase(key)


func _set_map_visibility(chunk: Node3D) -> void:
	# The overhead camera sits above the normal rock draw distance.
	for rocks in chunk.get_children():
		if rocks is MultiMeshInstance3D:
			if surveying:
				rocks.set_meta("flight_range", rocks.visibility_range_end)
				rocks.visibility_range_end = 0.0
			elif rocks.has_meta("flight_range"):
				rocks.visibility_range_end = rocks.get_meta("flight_range")
				rocks.remove_meta("flight_range")
