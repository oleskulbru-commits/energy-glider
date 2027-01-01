extends "res://scripts/test/badlands_terrain.gd"

const FloorField := preload("res://scripts/test/fractured_wasteland_height.gd")
const PlateBuilder := preload("res://scripts/test/wasteland_plates.gd")
const CRUST := preload("res://shaders/test/fractured_wasteland.gdshader")
const BASALT_TILES := {
	"plate_color": preload("res://assets/materials/fractured_wasteland/icelandic_smooth_cracked_rock_sm2jefdp_color.res"),
	"plate_surface": preload("res://assets/materials/fractured_wasteland/icelandic_smooth_cracked_rock_sm2jefdp_surface.res"),
	"cliff_color": preload("res://assets/materials/fractured_wasteland/icelandic_rock_cliff_ucdmcawdy_color.res"),
	"cliff_surface": preload("res://assets/materials/fractured_wasteland/icelandic_rock_cliff_ucdmcawdy_surface.res"),
}
const VAPOR := preload("res://shaders/test/fissure_vapor.gdshader")
const OPEN_DROP := 2.0
const DISTANT_EDGE_ERROR := 0.20

var _plume := QuadMesh.new()
var _down := PhysicsRayQueryParameters3D.new()
var _cliff_contact := PhysicsMaterial.new()


func sample_tower_ground(point: Vector3) -> Vector4:
	# Towers stand on intact shelves. Keep a little iron dust on the
	# approach pads and use the exposed plate bake for the surrounding basalt.
	var lighting := preload("res://resources/meshes/fractured_wasteland/lighting.res")
	var plate := lighting.reflected_light(0.0, Vector2.ZERO)
	var shelf := region_at(point)
	var ash := Vector3(0.45, 0.30, 0.23).lerp(plate, 0.54 + 0.46 * shelf)
	return Vector4(ash.x, ash.y, ash.z, 1.0 if campaign_band else shelf)


func _new_field() -> Heights:
	return FloorField.new(world_seed)


func _new_plates() -> PlateBuilder:
	return PlateBuilder.new()


func _plate_details(_builder: PlateBuilder) -> Dictionary:
	return {}


func _prewarm_height_cache() -> void:
	super._prewarm_height_cache()
	_down.collision_mask = 1
	# The board stays level in the air. Its nose must slide off a chipped
	# edge when the centre misses the landing.
	_cliff_contact.friction = 0.49


func _setup_ground_material() -> void:
	_setup_surface(CRUST)
	var weathering := _surface.get_shader_parameter("weathering") as NoiseTexture2D
	for channel: String in BASALT_TILES:
		_surface.set_shader_parameter(channel, BASALT_TILES[channel])
	var mist := ShaderMaterial.new()
	mist.shader = VAPOR
	mist.set_shader_parameter("weathering", weathering)
	_plume.material = mist
	_plume.size = Vector2(29.0, 24.0)


func _update_streaming() -> void:
	var first_update := _distant_dunes == null
	super._update_streaming()
	if not first_update or _distant_dunes == null:
		return
	# The decorative horizon is a solid grid at y = -6 near the camera.
	# Cut out its hidden center once so it cannot cap the chasms. The
	# horizon follows the player and streamed ground covers at least 512 m.
	var arrays := _distant_dunes.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var outer := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		if vertices[indices[i]].length_squared() > 340.0 * 340.0:
			outer.append(indices[i])
			outer.append(indices[i + 1])
			outer.append(indices[i + 2])
	arrays[Mesh.ARRAY_INDEX] = outer
	var horizon := ArrayMesh.new()
	horizon.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_distant_dunes.mesh = horizon


func _finish_shelf(_payload: Dictionary, _width: int, _field: FloorField) -> void:
	pass


func _build_chunk_async(key: Vector2i) -> void:
	var field := _worker_field() as FloorField
	var result := ChunkBuilder.build(field, key.x, key.y)
	var arrays: Array = result.mesh_arrays
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	var plates: Array = []
	var lods := {}
	var shadows := PackedVector3Array()
	var stones: Array[Transform3D] = []
	var vents := PackedVector3Array()
	var crests := PackedVector3Array()
	var details := {}
	var faces: PackedVector3Array
	var uncut := PackedVector3Array()
	if _has_cliffs(key):
		uncut = vertices.duplicate()
		for i in vertices.size():
			var point := vertices[i]
			var weight := field.badlands_weight(point.x, point.z)
			var drop := field.excavation(point, weight)
			vertices[i].y -= drop
			colors[i] = Color(weight, 0.0, drop / FloorField.CHASM_DEPTH)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		faces.resize(indices.size())
		for i in indices.size():
			faces[i] = vertices[indices[i]]
		var builder := _new_plates()
		if campaign_band:
			builder.plume_bounds = Rect2(Vector2(key) * CHUNK_SIZE, Vector2.ONE * CHUNK_SIZE)
		plates = builder.build(field, key)
		if campaign_band:
			crests = PackedVector3Array(builder.plume_crests.values())
		details = _plate_details(builder)
		vents = builder.vents
		stones = builder.rubble
		if not plates.is_empty():
			lods[DISTANT_EDGE_ERROR] = builder.distant_indices
			shadows = builder.shadow_faces
			# Match the chipped lips and recessed walls exactly, including
			# the last strip where the perimeter texture coordinates wrap.
			var points: PackedVector3Array = plates[Mesh.ARRAY_VERTEX]
			var triangles: PackedInt32Array = plates[Mesh.ARRAY_INDEX]
			var start := faces.size()
			faces.resize(start + triangles.size())
			for i in triangles.size():
				faces[start + i] = points[triangles[i]]
	else:
		colors.fill(Color.BLACK)
		faces = ChunkBuilder.collision_faces(result)
	arrays[Mesh.ARRAY_COLOR] = colors
	var payload := {
		"chunk_key": key, "mesh_arrays": arrays, "plates": plates,
		"stones": stones, "lods": lods, "shadows": shadows, "vents": vents,
		"collision_faces": faces, "uncut": uncut, "details": details,
	}
	if campaign_band:
		payload.plume_points = crests if not plates.is_empty() else ChunkBuilder.crest_points(result)
	if not uncut.is_empty():
		# Only the draw mesh may be retessellated. Physics, lip probes and
		# plume sites above all depend on the original square grid.
		_finish_shelf(payload, result.verts_per_side, field)
	_on_chunk_built.call_deferred(payload)


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if not payload.uncut.is_empty():
		# Normals and lip estimates must never interpolate across a vertical drop.
		(_height_sampler as FloorField).cliff_grids[payload.chunk_key] = payload.uncut
	if not payload.plates.is_empty():
		var body := chunk.get_node("TerrainCollision") as StaticBody3D
		body.physics_material_override = _cliff_contact
		var caps := ArrayMesh.new()
		caps.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, payload.plates, [], payload.lods)
		var instance := MeshInstance3D.new()
		instance.name = "Crust"
		instance.mesh = caps
		instance.material_override = _surface
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(instance)
		# Avoid submitting every wall layer to each directional shadow cascade.
		var silhouette := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = payload.shadows
		silhouette.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var caster := MeshInstance3D.new()
		caster.name = "RimShadows"
		caster.mesh = silhouette
		caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		chunk.add_child(caster)
	if not payload.stones.is_empty():
		var chips := chunk.get_node("Talus") as MultiMeshInstance3D
		chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chips.visibility_range_end = 224.0
	for point: Vector3 in payload.vents:
		var mist := MeshInstance3D.new()
		mist.name = "Vapor"
		mist.mesh = _plume
		mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mist.extra_cull_margin = _plume.size.x
		mist.position = point + Vector3.UP * (_plume.size.y * 0.5 - 0.8)
		chunk.add_child(mist)
	return chunk


func camera_landscape(_point: Vector3) -> Vector3:
	return Vector3(0, 0, 1)


func lip_height(x: float, z: float) -> float:
	if not _has_cliffs(Vector2i(floori(x / CHUNK_SIZE), floori(z / CHUNK_SIZE))):
		return super.sample_height(x, z)
	return (_height_sampler as FloorField).lip_height(x, z)


func sample_height(x: float, z: float) -> float:
	return sample_surface(x, z).w


## XYZ is the supporting triangle normal and W is the height under the board.
func sample_surface(x: float, z: float) -> Vector4:
	# One query against the rendered triangles, including plates that extend
	# out of their parent chunk. Use the ordinary dune sampler outside the cut.
	var field := _height_sampler as FloorField
	var weight := field.badlands_weight(x, z)
	if weight > 0.55:
		# On dry campaign landings the tower axis is the seam between two
		# rows. A ray on that seam can miss the sand and hit buried rock.
		var probe_z := z
		if campaign_band and is_zero_approx(z) and field.excavation(Vector3(x, 0, z), weight) == 0.0:
			probe_z = 0.01
		_down.from = Vector3(x, 240.0, probe_z) + global_position
		_down.to = Vector3(x, -FloorField.CHASM_DEPTH - 60.0, probe_z) + global_position
		var hit := get_world_3d().direct_space_state.intersect_ray(_down)
		if not hit.is_empty():
			var n: Vector3 = hit.normal
			return Vector4(n.x, n.y, n.z, hit.position.y)
		# A ray exactly along a shared triangle edge can miss both chunks.
		# Fall back to the excavated bed, never a bridge across the void.
		var bed := super.sample_height(x, z)
		return Vector4(0, 1, 0, bed - field.excavation(Vector3(x, bed, z), weight))
	return Vector4(0, 1, 0, lip_height(x, z))


func sample_normal(x: float, z: float, epsilon: float = 1.0) -> Vector3:
	var dx := lip_height(x - epsilon, z) - lip_height(x + epsilon, z)
	var dz := lip_height(x, z - epsilon) - lip_height(x, z + epsilon)
	return Vector3(dx, 2.0 * epsilon, dz).normalized()


func safe_checkpoint(point: Vector3) -> Vector3:
	# For a different seed a requested checkpoint can lie inside a crack.
	# Only relocate the spawn. Never move the board during gameplay.
	if lip_height(point.x, point.z) - sample_height(point.x, point.z) > OPEN_DROP:
		var cell := Vector2i(floori(point.x / PlateBuilder.SPACING), roundi(point.z / PlateBuilder.SPACING))
		var center := PlateBuilder.plate_center(cell, world_seed)
		return Vector3(center.x, point.y, center.y)
	return point


func set_haze(color: Color, density: float) -> void:
	_surface.set_shader_parameter("atmosphere", Color(color, density))
