extends "res://scripts/test/badlands_terrain.gd"

## Campaign and F6 reuse Badlands' worker pipeline, full-resolution cliff collisions,
## material inputs and boulder meshes. The channel owns the rock exclusions.
const Field := preload("res://scripts/test/canyons_height.gd")
const Plan := preload("res://scripts/test/canyons_plan.gd")
const CliffRocks := preload("res://scripts/test/canyons_rocks.gd")
const LightBake := preload("res://scripts/test/canyons_light.gd")
const Indirect := preload("res://scripts/world/canyon_indirect.gd")
const Shadows := preload("res://scripts/world/terrain_shadows.gd")
const EnemyLight := preload("res://scripts/world/terrain_enemy_light.gd")
const SPANS: LightBake = preload("res://resources/meshes/canyons/spans.res")
const SPIRES := preload("res://resources/meshes/canyons/spires.res")
const BANKS := preload("res://resources/meshes/canyons/banks.res")
const BankScatter := preload("res://scripts/test/canyons_scatter.gd")
const MAP_WIDTH := 2560.0
const HAZE_COLOR := Color("95665b")
const HAZE_DENSITY := 0.00108
const AERIAL_PERSPECTIVE := 0.14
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
var _reservoirs: Dictionary[int, Vector3] = {}
var _indirect: Indirect
var _shadows: Shadows
var _wall_eye := Vector2.INF
var _crossings: Dictionary[Plan.Span, ArrayMesh] = {}


func _prewarm_height_cache() -> void:
	_rocks = CliffRocks.new(BANKS.transfer)
	plan = Plan.new(world_seed, width_scale)
	super._prewarm_height_cache()


func _new_field() -> Heights:
	var field := Field.new(world_seed)
	field.width_scale = width_scale
	field._plans[0] = plan
	return field


func plan_at(z: float) -> Plan:
	return (_height_sampler as Field).plan_at(z)


func camera_landscape(point: Vector3) -> Vector3:
	if not plan:
		return Vector3.ZERO
	var room := -plan_at(point.z).bank_distance(-point.x, point.z)
	return Vector3(0, lerpf(1.0, 0.25, smoothstep(12.0, 72.0, room)), 0)


static func _shelter(reach: Plan.Reach, point: Vector3) -> float:
	if reach is Plan.SpireRun:
		return SPIRES.shelter(reach, point)
	return SPANS.shelter(reach.span, point) if reach.span else 0.0


func sample_tower_ground(point: Vector3) -> Vector4:
	var reach := plan_at(point.z).reach_at(-point.x)
	var rock := Vector3(0.68, 0.25, 0.115) * (1.0 - 0.86 * _shelter(reach, point))
	return Vector4(rock.x, rock.y, rock.z, region_at(point))


func sample_rider_bounce(point: Vector3, clearance: float) -> Vector4:
	if not _indirect:
		return Vector4.ZERO
	var warm := _indirect.sandstone_fill()
	if warm.x <= 0.0:
		return Vector4.ZERO
	var weight := region_at(point)
	if campaign_band:
		weight *= campaign_band.influence(point.x)
	weight *= 1.0 - smoothstep(24.0, 95.0, point.y)
	if weight <= 0.0:
		return Vector4.ZERO

	var section := plan_at(point.z)
	var west := -point.x
	var reach := section.reach_at(west)
	var lanes := reach.lines(west)
	var across := point.z - section.offset
	# A broad gradient of the same banks as the terrain keeps the warm side
	# continuous when the short cut rejoins the wide channel.
	var left := reach.bank_distance(west, across - 5.0, lanes)
	var right := reach.bank_distance(west, across + 5.0, lanes)
	var bank := smoothstep(-20.0, 5.0, maxf(left, right))
	var side := clampf((right - left) / 10.0, -1.0, 1.0) * bank
	var cover := _shelter(reach, point)
	var pool := Indirect.shaft_exposure(_surface, point + global_position)
	var low := 1.0 - smoothstep(1.0, 14.0, clearance)
	warm *= weight * (1.0 - 0.86 * cover) * (0.16 * bank + low * (0.23 + 0.62 * pool))
	return Vector4(warm.x, warm.y, warm.z, side)


func _new_scatter() -> Scatter:
	return BankScatter.new(_rocks as CliffRocks, remnants.spillway_aprons)


func _scatter_formations(sampler: Heights, key: Vector2i, payload: Dictionary) -> void:
	super._scatter_formations(sampler, key, payload)
	BANKS.stamp(payload.mesh_arrays, payload.formations)
	SPIRES.stamp(payload.mesh_arrays, plan)
	if remnants.tiles.has(key):
		remnants.waterworks(payload, sampler, false)
	# The height grid cannot represent projecting stone or overhangs. Cook
	# one shell per tile on its worker, using the actual instance transforms.
	var kit := _rocks as CliffRocks
	var faces := PackedVector3Array()
	for id: int in payload.formations:
		if not kit.bank_faces.has(id):
			continue
		for pose: Transform3D in payload.formations[id]:
			# High crowns and skyline trim are out of reach above the wash.
			var g := plan.reach_at(-pose.origin.x).grade
			var rise := g.lift(-pose.origin.x) if g else 0.0
			if pose.origin.y <= rise + 48.0:
				faces.append_array(pose * kit.bank_faces[id])
	if not faces.is_empty():
		var shell := ConcavePolygonShape3D.new()
		shell.set_faces(faces)
		payload.bank_shell = shell


func _setup_ground_material() -> void:
	_setup_surface(preload("res://shaders/test/canyons.gdshader"))
	_surface.set_shader_parameter("sediment_mask", weathering_mask)
	var offset := campaign_band.anchor_m if campaign_band else 0.0
	_surface.set_shader_parameter("region_edges", plan.region_edges + Vector4.ONE * offset)
	_surface.set_shader_parameter("interior_slots", plan.interior_slots)
	_surface.set_shader_parameter("entry_skyline_center", -offset - 256.0)
	_surface.set_shader_parameter("exit_skyline_center", snappedf(plan.towers[-1].x, 16.0) + 256.0 - offset)
	_apply_sandstone(_surface)
	for channel: String in CANYON_TILES:
		_surface.set_shader_parameter(channel, CANYON_TILES[channel])
	_surface.set_shader_parameter("weathered", cliff_detail)
	_cliff_surface = _surface.duplicate()
	_cliff_surface.set_shader_parameter("cliff_overlay", true)
	# The clock joins this group on tree entry, before terrain or clock ready.
	if is_inside_tree():
		for clock: DayNightCycle in get_tree().get_nodes_in_group(&"tower_lighting"):
			if clock.get_viewport() == get_viewport():
				_indirect = clock.canyon_light
				_indirect.bind(_surface)
				_indirect.bind(_cliff_surface)
				_shadows = clock.terrain_shadows
				_shadows.bind(_surface, not campaign_band)
				_shadows.bind(_cliff_surface)
				if not campaign_band:
					add_child(EnemyLight.new(self, clock))
				break
	# Bridges cut across empty sky and cannot be represented by a height
	# field. Keep one shared-mesh instance per span, with collision streamed
	# only by its owning tile. No duplicate as the player approaches.
	for span in plan.spans:
		var roof := MeshInstance3D.new()
		roof.name = "CanyonSpan_%d" % roundi(span.west)
		if span.crossing:
			var transfer := SPANS.crossing_transfer[span.crossing.light_profile()]
			_crossings[span] = span.crossing.build_mesh(transfer)
			roof.mesh = _crossings[span]
			roof.material_override = _surface
			# The track continues across the deck. Cloud shadows and other
			# ground projections must cross the join with it.
			roof.layers |= GROUND_LIGHT_MASK
		else:
			roof.mesh = SPANS.meshes[span.kind]
			roof.material_override = _cliff_surface
		roof.transform = span.placement()
		roof.visibility_range_end = 2500.0
		roof.set_instance_shader_parameter("overhead_span", true)
		add_child(roof)


func _make_rock_material() -> ShaderMaterial:
	var material := _cliff_surface.duplicate() as ShaderMaterial
	material.set_shader_parameter("loose_rock", true)
	if _indirect:
		_indirect.bind(material)
		_shadows.bind(material)
	_stone = Talus.build_sandstone(material, BANKS.talus)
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
				color.a = 1.0 - SPANS.shelter(span, point)
	return color


func _add_formations(chunk: Node3D, batches: Dictionary, collision_faces: PackedVector3Array) -> void:
	# Keep the exact upper and lower bridge surfaces in the terrain batch.
	var walls: Node3D
	for id: int in batches.keys():
		if id < CliffRocks.FIRST:
			continue
		var placements: Array[Transform3D] = []
		placements.assign(batches[id])
		if id >= CliffRocks.ROOF:
			for placement in placements:
				var span := plan.reach_at(-placement.origin.x).span
				var mesh := _crossings.get(span, SPANS.meshes[id - CliffRocks.ROOF]) as ArrayMesh
				collision_faces.append_array(placement * mesh.get_faces())
		else:
			if not walls:
				walls = Node3D.new()
				walls.name = "CliffDetail"
				walls.visible = cliff_detail
				chunk.add_child(walls)
			var faces := Talus.instances(_rocks.mesh_for(id, _cliff_surface), placements, _bank_grades(placements))
			if id < CliffRocks.SPLIT:
				# The fitted stone faces continue the terrain across the risers.
				faces.layers |= GROUND_LIGHT_MASK
			faces.name = "Wall_%02d" % id
			faces.visibility_range_end = 480.0 if id >= CliffRocks.SLIDE else 1250.0
			walls.add_child(faces)
		batches.erase(id)
	if not batches.is_empty():
		super._add_formations(chunk, batches, collision_faces)


func _bank_grades(placements: Array[Transform3D]) -> PackedColorArray:
	# Match the wash height used by the ground shader. The slope keeps the
	# return from the sand continuous along a long piece on a descent.
	var grades := PackedColorArray()
	for pose in placements:
		var west := -pose.origin.x
		var grade := plan.reach_at(west).grade
		if grade and grade.rise > 0.0:
			var slope := (grade.lift(west + 5.0) - grade.lift(west - 5.0)) / 10.0
			grades.append(Color(grade.lift(west), slope, 0.0))
		else:
			grades.append(Color.BLACK)
	return grades


func toggle_cliff_detail() -> void:
	cliff_detail = not cliff_detail
	for chunk: Node3D in _active_chunks.values():
		var bank := chunk.get_node_or_null("BankCollision") as StaticBody3D
		if bank:
			bank.collision_layer = 1 if cliff_detail else 0
	for material: ShaderMaterial in [_surface, _cliff_surface, _rock_material]:
		if material:
			material.set_shader_parameter("weathered", cliff_detail)
	_refresh_walls()


# The shader fades each decorative ledge out at 465 m in XZ. A full tile of
# invisible meshes still costs vertex work in the camera and shadow passes.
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


# Cached chunks can re-enter without a new mesh upload. Bind the datum to
# the whole bank material, including the neighbouring tiles on either side.
func track_reservoir(works: Node3D, level: float) -> void:
	works.tree_entered.connect(_show_reservoir.bind(works, level))
	works.tree_exiting.connect(_hide_reservoir.bind(works.get_instance_id()))
	if works.is_inside_tree():
		_show_reservoir(works, level)


func _show_reservoir(works: Node3D, level: float) -> void:
	_reservoirs[works.get_instance_id()] = works.global_position + Vector3.UP * level
	_update_reservoirs()


func _hide_reservoir(id: int) -> void:
	_reservoirs.erase(id)
	_update_reservoirs()


func _update_reservoirs() -> void:
	# Waterworks are spaced at least 2.1 km apart.
	var pools := PackedVector3Array(_reservoirs.values())
	var count := mini(pools.size(), 3)
	pools.resize(3)
	for material: ShaderMaterial in [_surface, _cliff_surface, _rock_material]:
		if material:
			material.set_shader_parameter(&"former_reservoirs", pools)
			material.set_shader_parameter(&"reservoir_count", count)


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if chunk.has_node("Terraforming"):
		track_reservoir(chunk.get_node("Terraforming"), payload.remnant.waterline)
	chunk.get_node("TerrainCollision").add_to_group(&"canyon_solid")
	if payload.has("bank_shell"):
		var bank := StaticBody3D.new()
		bank.name = "BankCollision"
		bank.add_to_group(&"canyon_solid")
		bank.collision_layer = 1 if cliff_detail else 0
		bank.collision_mask = 0
		var shape := CollisionShape3D.new()
		shape.shape = payload.bank_shell
		bank.add_child(shape)
		chunk.add_child(bank)
	if _has_cliffs(payload.chunk_key):
		chunk.tree_exiting.connect(_forget_chunk.bind(payload.chunk_key))
		var walls := chunk.get_node_or_null("CliffDetail") as Node3D
		if walls:
			walls.visible = _walls_visible(payload.chunk_key)
	return chunk


func _forget_chunk(key: Vector2i) -> void:
	(_height_sampler as Field).cliff_grids.erase(key)
