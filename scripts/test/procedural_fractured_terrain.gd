extends "res://scripts/test/fractured_wasteland_terrain.gd"

const Plan := preload("res://scripts/test/procedural_fractured_plan.gd")
const Field := preload("res://scripts/test/procedural_fractured_height.gd")
const Slabs := preload("res://scripts/test/procedural_fractured_plates.gd")
const Horizon := preload("res://scripts/test/fractured_horizon.gd")
const MAP_WIDTH := 2560.0

var surveying := false
var plan: Plan
var _outcrops := Slabs.Outcrops.new()
var _horizon: Horizon
var _prepared_ranges: Dictionary[int, Horizon.Skyline] = {}


func _prewarm_height_cache() -> void:
	plan = Plan.new(world_seed)
	super._prewarm_height_cache()


func _new_field() -> Heights:
	var field := Field.new(world_seed)
	field.plan = plan
	return field


func _new_plates() -> PlateBuilder:
	return Slabs.new()


func _plate_details(builder: PlateBuilder) -> Dictionary:
	var details := (builder as Slabs).details
	if details.has(Slabs.Outcrops.FORMATIONS):
		var rocks: Slabs.Outcrops.Formations = details[Slabs.Outcrops.FORMATIONS]
		rocks.prepare_surface(0.13)
	return details


func _request_initial_chunks() -> void:
	super._request_initial_chunks()
	_surface.set_shader_parameter("active_faults", true)
	(_plume.material as ShaderMaterial).set_shader_parameter("geothermal", true)
	_outcrops.configure(_surface, Density.WORLD)
	var sun := get_node_or_null("../Sun") as DirectionalLight3D
	if sun:
		set_fault_sun(sun.global_basis.z)
	_apply_sandstone(_outcrops.strata)
	_horizon = _make_horizon(world_seed)
	add_child(_horizon)


func _make_horizon(value: int) -> Horizon:
	var ridge := Horizon.new(value, _surface.get_shader_parameter("weathering"), _prepared_ranges.get(value))
	_prepared_ranges.erase(value)
	return ridge


func set_fault_sun(direction: Vector3) -> void:
	_surface.set_shader_parameter("fault_sun", direction)
	_outcrops._stone.set_shader_parameter("fault_sun", direction)


func set_haze(color: Color, density: float) -> void:
	# The F6 rig holds the sun at the selected time of day.
	var cycle := get_node_or_null("../DayNightCycle") as DayNightCycle
	if cycle and density > 0.0:
		color = color.lerp(Color(0.045, 0.071, 0.15), cycle.get_night_blend())
	super.set_haze(color, density)
	_outcrops.set_atmosphere(Color(color, density))
	if _horizon:
		_horizon.stone.set_shader_parameter("atmosphere", Color(color, density))


func _has_cliffs(key: Vector2i) -> bool:
	return key.x >= BASIN.position.x and key.x < BASIN.end.x


func _cliff_window() -> Rect2i:
	if surveying:
		# Include one extra row for slabs whose centres are off screen.
		var size := get_viewport().get_visible_rect().size
		var rows := 1 + ceili(0.5 * MAP_WIDTH * size.y / maxf(1.0, size.x) / CHUNK_SIZE)
		return Rect2i(-10, -rows, 11, 2 * rows)
	var window := BASIN
	window.position.y += roundi(_get_track_position().z / CHUNK_SIZE)
	return window


func _update_streaming() -> void:
	var window := _cliff_window()
	var update_horizon := _distant_dunes == null or window != _resident
	if window != _resident:
		_resident = window
		_request_cliff_window()
	super._update_streaming()
	if _distant_dunes:
		_distant_dunes.visible = not surveying
		if update_horizon:
			# The normal distant sand starts at -6 m. Sink it under deep
			# fissures inside the resident window, leaving the far dunes intact.
			var half := Vector2(window.size) * CHUNK_SIZE * 0.5
			var center := Vector2(window.position) * CHUNK_SIZE + half
			var radius := half - Vector2.ONE * DistantDunes.CELL_M
			var horizon := _distant_dunes.material_override as ShaderMaterial
			horizon.set_shader_parameter("resident_basin", Vector4(center.x, center.y, radius.x, radius.y))
			horizon.set_shader_parameter("resident_floor", -Slabs.WALL_DEPTH)
	if _horizon:
		if surveying:
			_horizon.hide()
		else:
			if _distant_dunes:
				_horizon.sync_sky(_distant_dunes)
			_horizon.follow(_get_track_position())


func course_ready() -> bool:
	return _resident == _cliff_window() and _collision_pending.is_empty() and super.course_ready()


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	_outcrops.attach(chunk, payload.details, payload.collision_faces)
	for child in chunk.get_children():
		if child is MeshInstance3D and child.mesh == _plume:
			child.visibility_range_end = 410.0
			child.visibility_range_end_margin = 25.0
	if _has_cliffs(payload.chunk_key):
		chunk.tree_exiting.connect(_forget_chunk.bind(payload.chunk_key))
	return chunk


func _forget_chunk(key: Vector2i) -> void:
	(_height_sampler as Field).cliff_grids.erase(key)


func safe_checkpoint(point: Vector3) -> Vector3:
	if lip_height(point.x, point.z) - sample_height(point.x, point.z) <= OPEN_DROP:
		return point
	var p := Vector2(point.x, point.z)
	var nearest := plan.sites[0].p
	for site in plan.sites:
		if p.distance_squared_to(site.p) < p.distance_squared_to(nearest):
			nearest = site.p
	return Vector3(nearest.x, point.y, nearest.y)
