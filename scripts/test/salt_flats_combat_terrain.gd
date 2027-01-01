extends "res://scripts/test/salt_flats_terrain.gd"

const Plan := preload("res://scripts/test/salt_flats_combat_plan.gd")
const CourseField := preload("res://scripts/test/salt_flats_combat_height.gd")
var plan: Plan


func biome_location(point: Vector3) -> PackedStringArray:
	return PackedStringArray(["Salt Flats", plan.region(-point.x)]) if plan else PackedStringArray()


func _prewarm_height_cache() -> void:
	plan = Plan.new(layout_seed(), preview_offsets(), world_stretch)
	_waterworks = plan.works
	_rock_sites = plan.rocks
	_height_sampler = _new_field()
	_resident = Rect2i()


func _new_field() -> Heights:
	return CourseField.new(layout_seed(), plan)


func _request_initial_chunks() -> void:
	# The director chooses the first checkpoint before streaming begins.
	_setup_ground_material()
	_surface.set_shader_parameter("weathered_crust", true)
	# The plan works in local metres. The shader samples the continuous world
	# grid, including when this is a short or repeated visit in the campaign.
	var offset := campaign_band.anchor_m if campaign_band else 0.0
	_surface.set_shader_parameter("region_edges", plan.edges + Vector4.ONE * offset)
	if plan.geography:
		_surface.set_shader_parameter("region_order", plan.geography.targets)
	_surface.set_shader_parameter("region_fade", plan.fade)


func _region_tint(west: float) -> Vector3:
	# These are local metres. Only the shader needs the campaign offset.
	# A repeated final edge in a shortened visit has zero width.
	var targets := plan.geography.targets if plan.geography else Plan.Route.Regions.DEFAULT_TARGETS
	var tint: Vector3 = SaltLight.Indirect.REGIONS[0]
	var previous := tint
	for i in 4:
		var next: Vector3 = SaltLight.Indirect.REGIONS[targets[i]]
		var passed := smoothstep(plan.edges[i] - plan.fade, plan.edges[i] + plan.fade, west)
		tint += (next - previous) * passed
		previous = next
	return tint


func reflection_active(p: Vector3) -> bool:
	return -p.x > 750.0 and p.x > plan.towers[-1].x - 810.0 and absf(p.z) < 640.0


func _has_cliffs(key: Vector2i) -> bool:
	return key.x < 0 and (key.x + 1) * CHUNK_SIZE > plan.towers[-1].x - 830.0 \
			and key.y >= -3 and key.y < 3


func _build_ground(sampler: Heights, key: Vector2i) -> Dictionary:
	# Keep the showcase's 4 m lattice all the way through the gentle pan.
	# No T-junctions or quadrupling the collision cost at the last towers.
	var result := ChunkBuilder._build_mesh(sampler, key.x, key.y, ChunkBuilder.RENDER_VERTS_NEAR)
	result.verts_per_side = ChunkBuilder.RENDER_VERTS_NEAR
	return result


func _update_streaming() -> void:
	var point := _get_track_position()
	var center := _world_to_chunk(point)
	if _distant_dunes == null or _resident.get_center() != center:
		_resident = Rect2i(center - Vector2i(3, 3), Vector2i(7, 7))
		super._update_streaming()
		_request_cliff_window()
	else:
		_distant_dunes.follow(point)
	if _distant_dunes:
		# Keep the fake horizon below the playable lake, even at a chunk edge.
		var horizon := _distant_dunes.material_override as ShaderMaterial
		var radius := 3.0 * CHUNK_SIZE - DistantDunes.CELL_M
		horizon.set_shader_parameter(&"resident_basin", Vector4(point.x, point.z, radius, radius))


func _retire_chunk(key: Vector2i, chunk: Node3D) -> void:
	(_height_sampler as Field).cliff_grids.erase(key)
	super._retire_chunk(key, chunk)
