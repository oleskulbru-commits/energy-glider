extends "res://scripts/test/badlands_terrain.gd"

const Field := preload("res://scripts/test/salt_flats_height.gd")
const Deposits := preload("res://scripts/test/salt_flats_rocks.gd")
const Ruins := preload("res://scripts/test/salt_flats_ruins.gd")
const SaltLight := preload("res://scripts/test/salt_flats_light.gd")
const EnemyLight := preload("res://scripts/world/terrain_enemy_light.gd")
const LIGHTING: SaltLight = preload("res://resources/meshes/salt_flats/lighting.res")
const WATERWORKS := {
	"BrokenPier": preload("res://resources/meshes/salt_flats/broken_pier.res"),
	"PumpStation": preload("res://resources/meshes/salt_flats/pump_station.res"),
	"EastGauge": preload("res://resources/meshes/salt_flats/east_gauge.res"),
	"WestGauge": preload("res://resources/meshes/salt_flats/west_gauge.res"),
}
const STENCILS := preload("res://assets/materials/salt_flats/waterworks_stencils.res")
const FOOTPRINTS := {
	"BrokenPier": preload("res://resources/meshes/salt_flats/broken_pier_bed.res"),
	"PumpStation": preload("res://resources/meshes/salt_flats/pump_station_bed.res"),
}
const TILES := {
	"salt_color": preload("res://assets/materials/salt_flats/salt_covered_mud_wb2jfbalw_color.res"),
	"salt_surface": preload("res://assets/materials/salt_flats/salt_covered_mud_wb2jfbalw_surface.res"),
	"mud_color": preload("res://assets/materials/salt_flats/dry_cracked_mud_wkfjbcu_color.res"),
	"mud_surface": preload("res://assets/materials/salt_flats/dry_cracked_mud_wkfjbcu_surface.res"),
}
var _deposits := Deposits.new()
var _primitives := Ruins.primitives()
var _enamel: ShaderMaterial
var _waterworks := Ruins.showcase()
var _rock_sites: Array = Deposits.SITES
var _indirect: SaltLight.Indirect
var ponds: Array[ShaderMaterial] = []


class SiteLight:
	var tones := Vector3.ZERO
	var wetness := Vector3.ONE * -1.0


func _new_field() -> Heights:
	return Field.new(world_seed)


func powder_at(position: Vector3) -> float:
	return (_height_sampler as Field).powder_at(position)


func reflection_active(p: Vector3) -> bool:
	return absf(p.x - Field.MIDDLE_X) < 970.0 and absf(p.z) < 580.0


func surface_at(position: Vector3) -> Vector2:
	var field := _height_sampler as Field
	position.y = sample_height(position.x, position.z)
	return field.surface_at(position, field.deposits(position.x, position.z))


func _request_initial_chunks() -> void:
	# Both outer towers are visible across the pan. Keep the actual dunes
	# under them visible even when the board is at the opposite shore.
	_resident = BASIN.grow_individual(1, 0, 1, 0)
	super._request_initial_chunks()


func _setup_ground_material() -> void:
	_setup_surface(preload("res://shaders/test/salt_flats.gdshader"))
	_surface.set_shader_parameter("high_water", Field.HIGH_WATER_M)
	_surface.set_shader_parameter("lake_floor", Field.FLOOR_M)
	for channel: String in TILES:
		_surface.set_shader_parameter(channel, TILES[channel])
	_bind_light(_surface)


func _bind_light(material: ShaderMaterial) -> void:
	if not is_inside_tree():
		return
	if _indirect:
		_indirect.bind(material)
		return
	for clock: DayNightCycle in get_tree().get_nodes_in_group(&"tower_lighting"):
		if clock.get_viewport() == get_viewport():
			_indirect = clock.waterworks_light
			_indirect.bind(material)
			# The campaign runs one sampler shared by every visit.
			if not campaign_band:
				add_child(EnemyLight.new(self, clock))
			break


func _region_tint(_west: float) -> Vector3:
	# The single-pan preview uses only its local minerals.
	return Vector3.ONE


func sample_tower_ground(point: Vector3) -> Vector4:
	var basin := region_at(point)
	var regional := _region_tint(-point.x)
	# Side objectives can sit well up the dunes. Let the open pan cool
	# their sand return without giving them a full brine reflection.
	var shore := Vector3(0.61, 0.51, 0.53) * Vector3.ONE.lerp(regional, 0.6)
	if basin <= 0.0:
		return Vector4(shore.x, shore.y, shore.z, 1.0) if campaign_band else Vector4.ZERO

	# The graded pad is dry for the first 30 m. Include the bed beyond the
	# apron so a mirror lake can reach the underside of the service bays.
	var field := _height_sampler as Field
	var bed := Vector3.ZERO
	for i in 8:
		var direction := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 8.0)
		var near := SaltLight.pigment(SaltLight.sample(field, point + direction * 19.0))
		var far := SaltLight.pigment(SaltLight.sample(field, point + direction * 82.0))
		bed += near.lerp(far, 0.55)
	bed /= 8.0
	var salt := bed * Vector3(0.71, 0.96, 1.22) * regional
	var tint := shore.lerp(salt, basin)
	return Vector4(tint.x, tint.y, tint.z, 1.0 if campaign_band else basin)


func sample_rider_bounce(point: Vector3, clearance: float) -> Vector4:
	if not _indirect or not _indirect.has_daylight() or clearance >= SaltLight.Indirect.MAX_CLEARANCE:
		return Vector4.ZERO
	var key := _world_to_chunk(point)
	var chunk: Node3D = _active_chunks.get(key)
	if not chunk or not chunk.has_meta(&"salt_light"):
		return Vector4.ZERO
	var grid: PackedByteArray = chunk.get_meta(&"salt_light")
	var local := Vector2(point.x, point.z) - Vector2(key) * CHUNK_SIZE
	var fill := _indirect.reflected_light(SaltLight.sample_grid(grid, local), clearance)
	return Vector4(fill.x, fill.y, fill.z, 0.0)


func course_ready() -> bool:
	return _collision_pending.is_empty() and super.course_ready()


func _make_rock_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/test/salt_deposits.gdshader")
	mat.set_shader_parameter("texels_per_metre", Density.WORLD)
	mat.set_shader_parameter("high_water", Field.HIGH_WATER_M)
	for channel in ["salt_color", "salt_surface", "mud_color"]:
		mat.set_shader_parameter(channel, TILES[channel])
	for key in [&"region_edges", &"region_fade", &"region_order"]:
		var value: Variant = _surface.get_shader_parameter(key)
		if value != null:
			mat.set_shader_parameter(key, value)
	_bind_light(mat)
	return mat


func _add_formations(chunk: Node3D, batches: Dictionary, collision_faces: PackedVector3Array) -> void:
	_deposits.add_groups(chunk, batches, _rock_material, collision_faces, LIGHTING)


func track_pond(works: Node3D) -> void:
	var shelf := works.get_node("Mineral deposits") as MeshInstance3D
	var material := shelf.material_override as ShaderMaterial
	works.tree_entered.connect(func(): ponds.append(material))
	works.tree_exiting.connect(func(): ponds.erase(material))
	if works.is_inside_tree():
		ponds.append(material)


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if chunk.has_node("Terraforming"):
		track_pond(chunk.get_node("Terraforming"))
	if not payload.light_grid.is_empty():
		chunk.set_meta(&"salt_light", payload.light_grid)
	for placement: Ruins.Site in payload.ruins:
		if not _enamel:
			_enamel = _rock_material.duplicate()
			_enamel.set_shader_parameter("texels_per_metre", Density.PROP)
			_enamel.set_shader_parameter("industrial", true)
			_enamel.set_shader_parameter("stencils", STENCILS)
			_bind_light(_enamel)
		var site := MeshInstance3D.new()
		site.name = placement.label
		site.transform = payload.ruins[placement]
		site.mesh = WATERWORKS[placement.label]
		site.material_override = _enamel
		var light: SiteLight = payload.pools[placement]
		site.set_instance_shader_parameter(&"bed_tones", light.tones)
		if FOOTPRINTS.has(placement.label):
			site.set_instance_shader_parameter(&"bed_wetness", light.wetness)
			_add_footprint(site, FOOTPRINTS[placement.label])
		chunk.add_child(site)
	return chunk


static func _add_footprint(site: MeshInstance3D, cover: Texture2D) -> void:
	# The pump's intake reaches 43 metres past its pivot. Follow the baked
	# bounds in local space, even when a ramp straddles two terrain chunks.
	var center := site.mesh.get_aabb().get_center()
	var patch := Decal.new()
	patch.name = "SaltBed"
	patch.position = Vector3(center.x, 0.0, center.z)
	patch.size = Vector3(cover.get_width() / Density.WORLD, 4.0, cover.get_height() / Density.WORLD)
	patch.texture_albedo = cover
	patch.cull_mask = TerrainManager.GROUND_LIGHT_MASK
	patch.upper_fade = 0.1
	patch.lower_fade = 0.1
	patch.normal_fade = 0.5
	patch.distance_fade_enabled = true
	patch.distance_fade_begin = 90.0
	patch.distance_fade_length = 60.0
	site.add_child(patch)


# Sample the water table once on the chunk worker. Flat jump pads can
# stay dry while a neighbouring channel colours just one side of the steel.
static func _pool_light(field: Field, pose: Transform3D) -> SiteLight:
	# Sample off the edges of the level approach as well as on the pad.
	const OFFSETS := [Vector3(-9, 0, 9), Vector3(-24, -49, -68), Vector3(24, 49, 68)]
	var light := SiteLight.new()
	light.wetness = Vector3.ZERO
	for band in 3:
		var dry := 0.0
		for z: float in [-9.0, 8.0, 25.0]:
			for i in 3:
				var p := pose * Vector3(OFFSETS[band][i], 0.0, z)
				p.y = field.graded_height(p.x, p.z)
				var soil := field.deposits(p.x, p.z)
				var pool := field.surface_at(p, soil).x
				var wet := smoothstep(0.28, 0.66, pool)
				light.wetness[band] += wet
				dry += SaltLight.bed(p, soil, 0.0) * (1.0 - wet)
		# A sparse patch of red sand must not cancel out a blue channel.
		light.tones[band] = dry / maxf(0.001, 9.0 - light.wetness[band])
	light.wetness /= 9.0
	return light


func _update_streaming() -> void:
	var first := _distant_dunes == null
	super._update_streaming()
	if first and _distant_dunes:
		# Confine the horizon cutout to chunks kept resident by the course.
		var radius := Vector2(_resident.size) * CHUNK_SIZE * 0.5 - Vector2.ONE * DistantDunes.CELL_M
		var horizon := _distant_dunes.material_override as ShaderMaterial
		horizon.set_shader_parameter("resident_basin", Vector4(Heights.MIDDLE_X, 0.0, radius.x, radius.y))


# The prevailing wind has left long tails behind the old waterworks. Use the
# same absolute positions on both sides of a chunk boundary, including the pier.
static func _drifts(point: Vector2, sites: Array[Ruins.Site]) -> float:
	const DOWNWIND := Vector2(0.88, 0.47)
	var deposit := 0.0
	for site in sites:
		var offset := point - site.point
		if offset.length_squared() > 1024.0:
			continue
		var scale := 0.52 if site.label.ends_with("Gauge") else 1.0
		var along := offset.dot(DOWNWIND) / scale
		var across := absf(offset.cross(DOWNWIND)) / scale
		var tail := smoothstep(-4.0, 3.0, along) * (1.0 - smoothstep(5.0, 30.0, along))
		deposit = maxf(deposit, tail * (1.0 - smoothstep(0.0, 7.2, across)))
	return deposit


func _build_chunk_async(key: Vector2i) -> void:
	var field := _worker_field() as Field
	var result := _build_ground(field, key)
	var arrays: Array = result.mesh_arrays
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	var faces: PackedVector3Array
	var groups := {}
	var ruins := {}
	var pools := {}
	var light_grid := PackedByteArray()
	if _has_cliffs(key):
		field.cliff_grids[key] = vertices
		groups = Deposits.scatter(field, key, world_seed, _rock_sites)
		var extent := Rect2(Vector2(key) * CHUNK_SIZE, Vector2.ONE * CHUNK_SIZE).grow(32.0)
		var nearby: Array[Ruins.Site] = []
		for site in _waterworks:
			if extent.has_point(site.point):
				nearby.append(site)
		var conditions := PackedVector2Array()
		conditions.resize(vertices.size())
		var drifts := PackedVector2Array()
		drifts.resize(vertices.size())
		for i in vertices.size():
			var p := vertices[i]
			colors[i] = field.deposits(p.x, p.z)
			if campaign_band:
				colors[i].r *= campaign_band.influence(p.x)
			conditions[i] = field.surface_at(p, colors[i])
			if not nearby.is_empty():
				drifts[i] = Vector2(_drifts(Vector2(p.x, p.z), nearby), 0.0)
		LIGHTING.prepare(groups, field, vertices, colors, conditions, drifts)
		# Region boundaries run across the pan. Resolve them once per
		# column on the worker, reusing the ground's moisture and cover.
		var tints := PackedVector3Array()
		for col in roundi(sqrt(vertices.size())):
			tints.append(_region_tint(-vertices[col].x))
		light_grid = SaltLight.bake_grid(vertices, colors, conditions, drifts, tints)
		arrays[Mesh.ARRAY_TEX_UV] = drifts
		arrays[Mesh.ARRAY_TEX_UV2] = conditions
		# Same triangles as the rideable grid cached by the course manager.
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		faces.resize(indices.size())
		for i in indices.size():
			faces[i] = vertices[indices[i]]
		ruins = Ruins.build(key, field, _primitives, faces, nearby)
		for site: Ruins.Site in ruins:
			if FOOTPRINTS.has(site.label):
				pools[site] = _pool_light(field, ruins[site])
			else:
				var light := SiteLight.new()
				light.tones = SaltLight.sectors(field, ruins[site], Vector3.ONE * 4.0)
				pools[site] = light
	else:
		colors.fill(Color.BLACK)
		faces = ChunkBuilder.collision_faces(result)
	arrays[Mesh.ARRAY_COLOR] = colors
	var payload := {
		"chunk_key": key, "mesh_arrays": arrays, "collision_faces": faces, "stones": [],
		"formations": groups, "ruins": ruins, "pools": pools, "light_grid": light_grid,
	}
	if campaign_band:
		var brine: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2] if _has_cliffs(key) else PackedVector2Array()
		payload.plume_points = ChunkBuilder.crest_points(result, INF, brine)
		if remnants.tiles.has(key):
			remnants.waterworks(payload, field, true)
	_on_chunk_built.call_deferred(payload)
