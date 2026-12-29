extends "res://scripts/test/badlands_terrain.gd"

const Field := preload("res://scripts/test/salt_flats_height.gd")
const Deposits := preload("res://scripts/test/salt_flats_rocks.gd")
const Ruins := preload("res://scripts/test/salt_flats_ruins.gd")
const WATERWORKS := {
	"BrokenPier": preload("res://resources/meshes/salt_flats/broken_pier.res"),
	"PumpStation": preload("res://resources/meshes/salt_flats/pump_station.res"),
	"EastGauge": preload("res://resources/meshes/salt_flats/east_gauge.res"),
	"WestGauge": preload("res://resources/meshes/salt_flats/west_gauge.res"),
}
const STENCILS := preload("res://assets/materials/salt_flats/waterworks_stencils.res")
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
	for channel: String in TILES:
		_surface.set_shader_parameter(channel, TILES[channel])


func course_ready() -> bool:
	return _collision_pending.is_empty() and super.course_ready()


func _make_rock_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/test/salt_deposits.gdshader")
	mat.set_shader_parameter("texels_per_metre", Density.WORLD)
	mat.set_shader_parameter("high_water", Field.HIGH_WATER_M)
	for channel in ["salt_color", "salt_surface", "mud_color"]:
		mat.set_shader_parameter(channel, TILES[channel])
	return mat


func _add_formations(chunk: Node3D, batches: Dictionary, collision_faces: PackedVector3Array) -> void:
	_deposits.add_groups(chunk, batches, _rock_material, collision_faces)


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	for placement: Ruins.Site in payload.ruins:
		if not _enamel:
			_enamel = _rock_material.duplicate()
			_enamel.set_shader_parameter("texels_per_metre", Density.PROP)
			_enamel.set_shader_parameter("industrial", true)
			_enamel.set_shader_parameter("stencils", STENCILS)
		var site := MeshInstance3D.new()
		site.name = placement.label
		site.transform = payload.ruins[placement]
		site.mesh = WATERWORKS[placement.label]
		site.material_override = _enamel
		chunk.add_child(site)
	return chunk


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
		arrays[Mesh.ARRAY_TEX_UV] = drifts
		arrays[Mesh.ARRAY_TEX_UV2] = conditions
		# Same triangles as the rideable grid cached by the course manager.
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		faces.resize(indices.size())
		for i in indices.size():
			faces[i] = vertices[indices[i]]
		ruins = Ruins.build(key, field, _primitives, faces, nearby)
	else:
		colors.fill(Color.BLACK)
		faces = ChunkBuilder.collision_faces(result)
	arrays[Mesh.ARRAY_COLOR] = colors
	var payload := {
		"chunk_key": key, "mesh_arrays": arrays, "collision_faces": faces, "stones": [],
		"formations": groups, "ruins": ruins,
	}
	if campaign_band:
		var brine: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2] if _has_cliffs(key) else PackedVector2Array()
		payload.plume_points = ChunkBuilder.crest_points(result, INF, brine)
	_on_chunk_built.call_deferred(payload)
