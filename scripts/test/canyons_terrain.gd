extends "res://scripts/test/badlands_terrain.gd"

## F6 only. Reuse Badlands' worker pipeline, full-resolution cliff collisions,
## material inputs and boulder meshes. The channel owns the rock exclusions.
const Field := preload("res://scripts/test/canyons_height.gd")
const Plan := preload("res://scripts/test/canyons_plan.gd")
const CliffRocks := preload("res://scripts/test/canyons_rocks.gd")
const BankScatter := preload("res://scripts/test/canyons_scatter.gd")
const MAP_WIDTH := 2560.0
const HAZE_COLOR := Color("c79991")
const HAZE_DENSITY := 0.00108
const AERIAL_PERSPECTIVE := 0.30
const HORIZON_OPACITY := 0.92
const CANYON_TILES := {
	"eroded_color": preload("res://assets/materials/canyons/eroded_sandstone_cliff_veikdej_color.res"),
	"eroded_surface": preload("res://assets/materials/canyons/eroded_sandstone_cliff_veikdej_surface.res"),
	"scree_color": preload("res://assets/materials/canyons/rocky_sand_vdzffgs_color.res"),
	"scree_surface": preload("res://assets/materials/canyons/rocky_sand_vdzffgs_surface.res"),
}

var surveying := false
var plan: Plan
var cliff_detail := true
var _cliff_surface: ShaderMaterial
var _wall_eye := Vector2.INF


func _prewarm_height_cache() -> void:
	_rocks = CliffRocks.new()
	plan = Plan.new(world_seed, width_scale)
	super._prewarm_height_cache()


func _new_field() -> Heights:
	var field := Field.new(world_seed)
	field.width_scale = width_scale
	field._plans[0] = plan
	return field


func plan_at(z: float) -> Plan:
	return (_height_sampler as Field).plan_at(z)


func _new_scatter() -> Scatter:
	var cliffs := _rocks as CliffRocks
	return BankScatter.new(cliffs.footprints, cliffs.feature_boxes)


func _setup_ground_material() -> void:
	_setup_surface(preload("res://shaders/test/canyons.gdshader"))
	_surface.set_shader_parameter("sediment_mask", weathering_mask)
	var offset := campaign_band.anchor_m if campaign_band else 0.0
	_surface.set_shader_parameter("region_edges", plan.region_edges + Vector3.ONE * offset)
	_surface.set_shader_parameter("reverse_middle", plan.reverse_middle)
	_surface.set_shader_parameter("entry_skyline_center", -offset - 256.0)
	_surface.set_shader_parameter("exit_skyline_center", snappedf(plan.towers[-1].x, 16.0) + 256.0 - offset)
	_apply_sandstone(_surface)
	for channel: String in CANYON_TILES:
		_surface.set_shader_parameter(channel, CANYON_TILES[channel])
	_surface.set_shader_parameter("weathered", cliff_detail)
	_cliff_surface = _surface.duplicate()
	_cliff_surface.set_shader_parameter("cliff_overlay", true)
	# Bridges cut across empty sky and cannot be represented by a height
	# field. Keep one shared-mesh instance per span, with collision streamed
	# only by its owning tile. No duplicate as the player approaches.
	for span in plan.spans:
		var roof := MeshInstance3D.new()
		roof.name = "CanyonSpan_%d" % roundi(span.west)
		roof.mesh = _rocks.mesh_for(CliffRocks.ROOF + span.kind, _cliff_surface)
		roof.transform = span.placement()
		roof.visibility_range_end = 2500.0
		roof.set_instance_shader_parameter("overhead_span", true)
		add_child(roof)


func _make_rock_material() -> ShaderMaterial:
	var material := _cliff_surface.duplicate() as ShaderMaterial
	material.set_shader_parameter("loose_rock", true)
	return material


func _ground_color(sampler: Heights, point: Vector3) -> Color:
	var color := super._ground_color(sampler, point)
	# The worker already has the plan for this stretch. Bake a gravel mask
	# into blue so both channels, including neighbouring sections, stay clear.
	if color.r > 0.0 and point.y < 48.0:
		var section := (sampler as Field).plan_at(point.z)
		var west := -point.x
		var reach := section.reach_at(west)
		var pair := reach.lines(west)
		var across := point.z - section.offset
		var edge := reach.bank_distance(west, across, pair)
		color.b = smoothstep(-8.0, -1.0, edge) * (1.0 - smoothstep(2.0, 14.0, edge))
		if reach.region != Plan.Region.PREVIEW:
			# Scoured stone shows on the outside of hard turns. Alpha stores
			# diffuse sky access beneath bridges, separate from sun shadows.
			color.g = smoothstep(1.5, 6.5, reach.bank_rise(west, across - pair.x)) * smoothstep(-19.0, -6.0, edge)
			var span := reach.span
			if span:
				var depth := absf(west - span.west) / span.length
				var side := absf(point.z - span.z) / span.radius
				color.a = 1.0 - (1.0 - smoothstep(0.16, 0.63, depth)) * (1.0 - smoothstep(0.55, 0.92, side))
	return color


func _add_formations(chunk: Node3D, batches: Dictionary, collision_faces: PackedVector3Array) -> void:
	# The height field already provides solid walls. Adding collision for
	# overlapping faces would make the glider probes disagree with the mesh.
	var walls: Node3D
	for id: int in batches.keys():
		if id < CliffRocks.FIRST:
			continue
		var placements: Array[Transform3D] = []
		placements.assign(batches[id])
		if id >= CliffRocks.ROOF:
			for placement in placements:
				(_rocks as CliffRocks).append_roof_collision(id, placement, collision_faces)
		else:
			if not walls:
				walls = Node3D.new()
				walls.name = "CliffDetail"
				walls.visible = cliff_detail
				chunk.add_child(walls)
			var faces := Talus.instances(_rocks.mesh_for(id, _cliff_surface), placements)
			faces.name = "Wall_%02d" % id
			faces.visibility_range_end = 480.0 if id >= CliffRocks.SLIDE else 1250.0
			walls.add_child(faces)
		batches.erase(id)
	if not batches.is_empty():
		super._add_formations(chunk, batches, collision_faces)


func toggle_cliff_detail() -> void:
	cliff_detail = not cliff_detail
	for material: ShaderMaterial in [_surface, _cliff_surface, _rock_material]:
		if material:
			material.set_shader_parameter("weathered", cliff_detail)
	_refresh_walls()


# The shader retracts each decorative ledge at 465 m in XZ. A full tile of
# collapsed meshes still costs vertex work in the camera and shadow passes.
# Keep 47 m spare for camera snapping (23 m) and the fitted ledge offsets.
# A 3D range would incorrectly remove high cliffs directly above the wash.
func _walls_visible(key: Vector2i) -> bool:
	if not cliff_detail or _wall_eye == Vector2.INF:
		return cliff_detail
	var corner := Vector2(key) * CHUNK_SIZE
	var nearest := _wall_eye.clamp(corner, corner + Vector2.ONE * CHUNK_SIZE)
	return _wall_eye.distance_squared_to(nearest) <= 512.0 * 512.0


func _refresh_walls() -> void:
	for key: Vector2i in _active_chunks:
		var walls := _active_chunks[key].get_node_or_null("CliffDetail") as Node3D
		if walls:
			walls.visible = _walls_visible(key)


func _has_cliffs(key: Vector2i) -> bool:
	return key.x >= BASIN.position.x and key.x < BASIN.end.x


func _cliff_window() -> Rect2i:
	if surveying:
		var size := get_viewport().get_visible_rect().size
		var rows := ceili(0.5 * MAP_WIDTH * size.y / maxf(1.0, size.x) / CHUNK_SIZE)
		return Rect2i(-10, -rows, 11, rows * 2)
	var window := BASIN
	window.position.y += roundi(_get_track_position().z / CHUNK_SIZE)
	return window


func _update_streaming() -> void:
	var window := _cliff_window()
	var update_horizon := _distant_dunes == null or _resident != window
	if _resident != window:
		_resident = window
		_request_cliff_window()
	super._update_streaming()
	if _distant_dunes:
		_distant_dunes.visible = not surveying
		if update_horizon and not surveying:
			# Keep the distant sand below the visible wash, including when
			# looking down from a ledge. Leave one grid cell at the boundary.
			var half := Vector2(window.size) * CHUNK_SIZE * 0.5
			var center := Vector2(window.position) * CHUNK_SIZE + half
			var radius := half - Vector2.ONE * DistantDunes.CELL_M
			var horizon := _distant_dunes.material_override as ShaderMaterial
			horizon.set_shader_parameter("resident_basin", Vector4(center.x, center.y, radius.x, radius.y))


func course_ready() -> bool:
	return _resident == _cliff_window() and _collision_pending.is_empty() and super.course_ready()


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if _has_cliffs(payload.chunk_key):
		chunk.tree_exiting.connect(_forget_chunk.bind(payload.chunk_key))
		var walls := chunk.get_node_or_null("CliffDetail") as Node3D
		if walls:
			walls.visible = _walls_visible(payload.chunk_key)
	return chunk


func _forget_chunk(key: Vector2i) -> void:
	(_height_sampler as Field).cliff_grids.erase(key)
