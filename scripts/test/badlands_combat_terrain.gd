extends "res://scripts/test/badlands_terrain.gd"

## Use a moving window for the 15 km course. Only the layout is permanent.
const Field := preload("res://scripts/test/badlands_combat_height.gd")
const CliffRocks := preload("res://scripts/test/badlands_mesa_rocks.gd")
const CourseScatter := preload("res://scripts/test/badlands_mesa_scatter.gd")
const CliffBeds := preload("res://scripts/test/badlands_cliff_beds.gd")
const SandBanks := preload("res://scripts/test/badlands_sand_banks.gd")
const RampWear := preload("res://scripts/test/badlands_ramp_wear.gd")
const Contacts := preload("res://scripts/test/rock_contacts.gd")
const Indirect := preload("res://scripts/world/badlands_indirect.gd")
const EnemyLight := preload("res://scripts/world/terrain_enemy_light.gd")
const LIGHT := preload("res://resources/meshes/badlands/lighting.res")
const WINDOW_SIZE := 7
# Whole rows at every grid density. Jolt builds the triangle tree when the
# shape is attached, so keep that work small while the player is moving.
const COLLISION_BATCH := 3072 * 3
# A missed prediction can leave an entire row to catch up. Stop starting
# new batches after this much main-thread work. The last batch can overrun.
const CATCH_UP_US := 5200
const CACHE_LIMIT := WINDOW_SIZE * 2 + 1
const LOOK_AHEAD := 160.0
const SLOW_FRAME_US := 33333
var course: Field.Course
var _indirect: Indirect
var _panels: Array[PackedVector3Array] = CliffBeds.read_panels()
var _indices: Dictionary[int, PackedInt32Array] = {}
var _recent: Dictionary[Vector2i, Node3D] = {}
var _stream_start: int
var _yield_ahead := false
var _last_position := Vector3.ZERO
var _ahead_key := Vector2i.MAX
var _clearance := FormationClearance.new(self)


func biome_location(point: Vector3) -> PackedStringArray:
	if not course:
		return PackedStringArray()
	return PackedStringArray(["Badlands", Field.REGION_NAMES[course.region_at(Vector2(point.x, point.z))]])


func formation_clearance_at(_world_x: float) -> FormationClearance:
	return _clearance


func sample_tower_ground(point: Vector3) -> Vector4:
	var weights := course.region_weights(Vector2(point.x, point.z))
	var mineral := Indirect.mineral_color(weights, 0.0)
	return Vector4(mineral.x, mineral.y, mineral.z, region_at(point))


func sample_rider_bounce(point: Vector3, clearance: float) -> Vector4:
	if not _indirect or not _indirect.has_daylight():
		return Vector4.ZERO
	# Height above the local surface keeps the light on high plateau tops.
	var weight := region_at(point) * (1.0 - smoothstep(1.0, 16.0, clearance))
	if campaign_band:
		weight *= campaign_band.influence(point.x)
	if weight <= 0.0:
		return Vector4.ZERO
	var p := Vector2(point.x, point.z)
	var shelter := _ground_shelter(p, _world_to_chunk(point))
	var fill := _indirect.reflected_light(course.region_weights(p), shelter)
	fill *= weight * lerpf(0.46, 0.12, shelter)
	return Vector4(fill.x, fill.y, fill.z, 0.0)


func _ground_shelter(p: Vector2, key: Vector2i) -> float:
	var chunk: Node3D = _active_chunks.get(key)
	if not chunk or not chunk.has_meta(&"bounce_contacts"):
		return 0.0
	var grid: PackedByteArray = chunk.get_meta(&"bounce_contacts")
	var side := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var cell := (p - Vector2(key) * CHUNK_SIZE) * ((side - 1) / CHUNK_SIZE)
	return Contacts.sample_cover(grid, side, cell)


func prepare_rocks() -> void:
	if not _rocks is CliffRocks:
		_rocks = CliffRocks.new(LIGHT)


func _prewarm_height_cache() -> void:
	prepare_rocks()
	for side in [ChunkBuilder.RENDER_VERTS_NEAR, ChunkBuilder.RENDER_VERTS_MID, ChunkBuilder.RENDER_VERTS_FAR]:
		_indices[side] = ChunkBuilder._build_indices(side)
	_indices.make_read_only()
	# A campaign return can already have its outlet survey. Standalone
	# seed changes always build a new course.
	var field := Field.new(layout_seed(), course if campaign_band else null, world_stretch, campaign_band)
	_height_sampler = field
	course = field.course
	_resident = Rect2i()


func _request_initial_chunks() -> void:
	_setup_ground_material()
	var configure := campaign_band.configure_ground if campaign_band else Callable()
	_skyline = Skyline.new(Skyline.BADLANDS, _worker_field, _surface,
			_skyline_column, configure, _ground_color)
	add_child(_skyline, false, Node.INTERNAL_MODE_BACK)
	# Bind the regional palette before the first approach tile is visible,
	# even if no formation has streamed in yet.
	if campaign_band:
		_rock_material = _make_rock_material()
	# The director moves the board on the first process frame. Let the
	# first streaming update request the actual checkpoint window.


func _skyline_column(column: int) -> bool:
	return not campaign_band or (column >= campaign_band.first_column and column < campaign_band.end_column)


func _build_ground(sampler: Heights, key: Vector2i) -> Dictionary:
	if not _has_cliffs(key):
		return super(sampler, key)
	# This course supplies its own colors and UV masks. Build the identical
	# lattice and triangle normals without the unused dune material pass.
	var side := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var step := CHUNK_SIZE / (side - 1)
	var origin := Vector2(key) * CHUNK_SIZE
	var vertices := PackedVector3Array()
	vertices.resize(side * side)
	# Sample down columns so each worker can reuse the two wash offsets
	# and regional weights. Store in the original row-major order.
	for col in side:
		var x := origin.x + col * step
		for row in side:
			var z := origin.y + row * step
			vertices[row * side + col] = Vector3(x, sampler.graded_height(x, z), z)
	# The bed and bank fitter extends this copy, never the shared template.
	var indices := _indices[side].duplicate()
	var normals := ChunkBuilder.prepare_ground(sampler, vertices, indices, side, ChunkBuilder.stitch_column(key.x))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	return {"mesh_arrays": arrays, "verts_per_side": side}


func _new_field() -> Heights:
	return Field.new(layout_seed(), course)


func _new_scatter() -> Scatter:
	var rocks := _rocks as CliffRocks
	return CourseScatter.new(rocks)


func _ground_color(sampler: Heights, point: Vector3) -> Color:
	var color := super._ground_color(sampler, point)
	if point.y > 19.0:
		color.b = (sampler as Field).course.caps.coverage(point)
		color.a = 1.0 - 0.08 * color.b
	return color


func _scatter_formations(sampler: Heights, key: Vector2i, payload: Dictionary) -> void:
	var scatter := _new_scatter() as CourseScatter
	payload.formations = scatter.scatter(sampler, key, world_seed)
	scatter.scatter_footings(key, world_seed, payload)
	var beds := CliffBeds.new(_panels, LIGHT.courses)
	payload.walls = scatter.fit_walls(beds)
	beds.build(sampler as Field, key, world_seed, scatter._clear_at)
	# The material maps textures in world space. Use the free UV channels
	# for sediment and ramp wear, including the fitted cliff geometry.
	var masks := PackedVector2Array()
	masks.resize(sampler.cliff_grids[key].size() + beds.vertices.size())
	SandBanks.new().build(sampler as Field, key, world_seed, payload, beds, masks, scatter._clear_at)
	# Sand fans use the original footing order. Transfer the walls to
	# their own render batches only after those deposits have been placed.
	for slot: int in payload.walls:
		payload.formations.erase(slot)
	var cell: Field.Cell = (sampler as Field).course.cells.get(key)
	scatter.dress_shoulders(cell, key, world_seed)
	scatter.regionalize(key, world_seed)
	RampWear.paint(cell, key, masks, payload.stones)
	var field := _ground_contacts(payload)
	# Keep only the original lattice with the tile, before any extra cliff
	# vertices are appended. Cached and reactivated chunks carry it with them.
	payload.bounce_contacts = field.contacts
	beds.append_to_ground(payload)
	if not beds.indices.is_empty():
		field.contacts.append_array(beds.lighting.to_byte_array())
		field.contacts.resize(4 * payload.mesh_arrays[Mesh.ARRAY_VERTEX].size())
		# Sand fans are raised above the lattice. Keep the same contact
		# under the bank instead of cutting holes in the shade.
		for i in range(beds.lighting.size(), beds.vertices.size()):
			var p := (beds.vertices[i] - field.origin) * field.scale
			var col := clampi(roundi(p.x), 0, field.last)
			var row := clampi(roundi(p.z), 0, field.last)
			var offset := (row * (field.last + 1) + col) * 4
			field.contacts.encode_u32(4 * (field.points.size() + i), field.contacts.decode_u32(offset))
	payload.mesh_arrays[Mesh.ARRAY_CUSTOM0] = field.contacts
	# A tile may have isolated contour samples but no joined triangles.
	masks.resize(payload.mesh_arrays[Mesh.ARRAY_VERTEX].size())
	payload.mesh_arrays[Mesh.ARRAY_TEX_UV] = masks
	if remnants.tiles.has(key):
		remnants.biodome(payload, sampler, campaign_band.corridors)
	# Ground and fitted ledges are now final. Each shape belongs to this
	# worker until the payload is handed off. Rocks use shared shape owners.
	var faces: PackedVector3Array = payload.collision_faces
	var shapes: Array[ConcavePolygonShape3D] = []
	for first in range(0, faces.size(), COLLISION_BATCH):
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces.slice(first, mini(first + COLLISION_BATCH, faces.size())))
		shapes.append(shape)
	payload.collision_shapes = shapes


func _ground_contacts(payload: Dictionary) -> Contacts:
	var field := Contacts.new(payload.mesh_arrays[Mesh.ARRAY_VERTEX])
	for id: int in payload.formations:
		var reach := _formation_distance(id)
		# Loose scree is smaller than the ground lattice. Larger blocks
		# share a fade with the shelves, ending before either is culled.
		if reach <= 345.0:
			continue
		var channel := 0 if reach > 850.0 else (1 if reach <= 480.0 else 2)
		field.stamp(payload.formations[id], LIGHT.bounds[id], LIGHT.coverage[id], channel)
	for wall: Dictionary in payload.walls.values():
		var id: int = wall.model
		field.stamp(wall.placements, LIGHT.bounds[id], LIGHT.coverage[id], 0, INF, wall.flags, LIGHT.folded[id])
	return field


func _make_rock_material() -> ShaderMaterial:
	var material := super._make_rock_material()
	material.set_shader_parameter(&"skyline_enabled", _skyline != null)
	# Keep color variation independent of the course and enemy RNGs.
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	var phase := Vector2(rng.randf(), rng.randf()) * TAU
	for layer: ShaderMaterial in [_surface, material]:
		layer.set_shader_parameter("continuous_beds", true)
		layer.set_shader_parameter(&"badlands_minerals", PackedVector3Array(Indirect.MINERALS))
		layer.set_shader_parameter("mineral_phase", phase)
		var offset := campaign_band.anchor_m if campaign_band else 0.0
		layer.set_shader_parameter("region_edges", course.region_edges + Vector4.ONE * offset)
		layer.set_shader_parameter("region_radius", course.radius)
		layer.set_shader_parameter("region_origin", offset)
		if course.geography:
			layer.set_shader_parameter("region_order", course.geography.targets)
	if is_inside_tree():
		for clock: DayNightCycle in get_tree().get_nodes_in_group(&"tower_lighting"):
			if clock.get_viewport() == get_viewport():
				_indirect = clock.badlands_light
				_indirect.bind(_surface)
				_indirect.bind(material)
				clock.terrain_shadows.bind(_surface, not campaign_band)
				clock.terrain_shadows.bind(material)
				if not campaign_band and not has_node("EnemyBounce"):
					# This course goes dark before the shared clock's brine
					# and dune palettes. Clear all receivers at local dusk.
					var sampler := EnemyLight.new(self, clock)
					add_child(sampler)
					sampler.set_active(_indirect.has_daylight())
					_indirect.daylight_changed.connect(sampler.set_active)
				break
	_stone = _rocks.mesh_for(CliffRocks.TALUS, material)
	return material


func _attach_formation(chunk: Node3D, id: int, placements: Array[Transform3D],
		_solid: PackedVector3Array, shadows: PackedVector3Array, flags := PackedByteArray()) -> void:
	var rocks := _rocks as CliffRocks
	if not rocks.shapes.has(id):
		return
	var body := chunk.get_node("TerrainCollision") as StaticBody3D
	# Use the MultiMesh transforms directly. Shape owners share the model's
	# triangle tree and leave the world with their parent terrain chunk.
	for i in placements.size():
		var placement := placements[i]
		var key := id if flags.is_empty() else id + flags[i] * CliffRocks.MODELS.size()
		var owner_id := body.create_shape_owner(body)
		body.shape_owner_set_transform(owner_id, placement)
		body.shape_owner_add_shape(owner_id, rocks.shapes[key])
		shadows.append_array(placement * rocks._shadows[key])


# Keep all shoulder profiles in one draw per wall style. Each bit selects
# the baked position and normal of one half in the shared rock material.
func _add_walls(chunk: Node3D, walls: Dictionary) -> void:
	var shadows := PackedVector3Array()
	for slot: int in walls:
		var id: int = walls[slot].model
		var placements: Array[Transform3D] = []
		placements.assign(walls[slot].placements)
		var flags: PackedByteArray = walls[slot].flags
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		batch.mesh = _rocks.mesh_for(id, _rock_material)
		batch.instance_count = placements.size()
		for i in placements.size():
			batch.set_instance_transform(i, placements[i])
			batch.set_instance_custom_data(i, Color(flags[i] & 1, flags[i] >> 1, 0.5, 1.0))
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.name = "Formation_%02d" % id
		node.set_meta("shoulders", flags)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = _formation_distance(id)
		node.visibility_range_end_margin = 16.0
		chunk.add_child(node)
		_attach_formation(chunk, id, placements, PackedVector3Array(), shadows, flags)
	if shadows.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = shadows
	var silhouette := ArrayMesh.new()
	silhouette.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var caster := MeshInstance3D.new()
	caster.mesh = silhouette
	caster.name = "WallShadows"
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	chunk.add_child(caster)


func _has_cliffs(key: Vector2i) -> bool:
	return key.x >= floori((-course.length_m - 1200.0) / CHUNK_SIZE) and key.x <= 0


func _formation_distance(id: int) -> float:
	# Short banks disappear into their parent cliff well before the skyline.
	if id >= CliffRocks.FIRST_REGIONAL:
		var slot := (id - CliffRocks.FIRST_REGIONAL) % CliffRocks.REGIONAL_SLOTS.size()
		id = CliffRocks.REGIONAL_SLOTS[slot]
	if id == CliffRocks.BENCH or id == CliffRocks.ROCKSLIDE:
		return 480.0
	if id == CliffRocks.SHELF:
		return 850.0
	return super._formation_distance(id)


func _window() -> Rect2i:
	# Look one chunk farther west than east for the approaching skyline.
	return Rect2i(_world_to_chunk(_get_track_position()) - Vector2i(4, 3), Vector2i.ONE * WINDOW_SIZE)


func stream_window(window: Rect2i) -> void:
	_begin_stream_frame(window, _get_track_position())
	super.stream_window(window)


func _update_streaming() -> void:
	var pos := _get_track_position()
	var window := _window()
	_begin_stream_frame(window, pos)
	if window == _resident and _distant_dunes != null:
		_distant_dunes.follow(pos)
		return
	_resident = window
	_request_cliff_window()
	super._update_streaming()


func _begin_stream_frame(window: Rect2i, pos: Vector3) -> void:
	var now := Time.get_ticks_usec()
	# Give a long frame a chance to recover. Never skip two consecutive
	# ticks or hold up a requested tile or a paused checkpoint.
	_yield_ahead = not _yield_ahead and _stream_start > 0 and now - _stream_start > SLOW_FRAME_US
	_stream_start = now
	var motion := pos - _last_position
	motion.y = 0
	_last_position = pos
	if window != _resident:
		# Normal mesh finalization will accept a newly needed prediction
		# or discard it after a checkpoint jump.
		_ahead_key = Vector2i.MAX
		return
	if window.size == Vector2i.ONE * WINDOW_SIZE and _ahead_key == Vector2i.MAX \
			and not _yield_ahead and not get_tree().paused:
		_prepare_ahead(pos, motion)


# Fill one incoming strip, center first, using a single idle worker. Avoid
# speculating on checkpoint jumps and while the glider is stationary.
func _prepare_ahead(pos: Vector3, motion: Vector3) -> void:
	if motion.length_squared() < 0.000001 or motion.length_squared() > 256.0:
		return
	# One worker may build the next tile while Jolt finishes the previous
	# prediction. A staging tile stays in _pending_chunks until fully cooked.
	if not _collision_pending.is_empty():
		if _collision_pending.size() != 1 or not _collision_pending[0].has("ahead"):
			return
	if _pending_chunks.size() != _collision_pending.size():
		return
	var step := _world_to_chunk(pos + motion.normalized() * LOOK_AHEAD) - _world_to_chunk(pos)
	if step == Vector2i.ZERO:
		return
	if step.x != 0 and step.y != 0:
		if absf(motion.x) > absf(motion.z):
			step.y = 0
		else:
			step.x = 0
	var middle := _resident.get_center() + step * (WINDOW_SIZE / 2 + 1)
	var across := Vector2i(step.y, step.x)
	for offset: int in [0, 1, -1, 2, -2, 3, -3]:
		var key := middle + across * offset
		if _has_cliffs(key) and _skyline_column(key.x) and not _pending_chunks.has(key) \
				and not _recent.has(key) and not _active_chunks.has(key):
			_ahead_key = key
			_request_chunk(key)
			return


func _finalize_meshes() -> void:
	if _mesh_ready_queue.is_empty():
		return
	# Use the normal worker completion path so every task is collected.
	# Give requested meshes priority and keep only one hidden tile in Jolt.
	if _ahead_key == Vector2i.MAX or _mesh_ready_queue.size() > 1 \
			or _mesh_ready_queue[0].chunk_key != _ahead_key:
		_ahead_key = Vector2i.MAX
		super()
		return
	if not _collision_pending.is_empty() or (_yield_ahead and not get_tree().paused):
		return
	var key := _ahead_key
	_ahead_key = Vector2i.MAX
	var payload: Dictionary = _mesh_ready_queue.pop_front()
	# Jolt cooks the shape only when attached to a world. Keep the staging
	# chunk invisible and out of queries, including the glider's height grid.
	var chunk := _finalize_mesh(payload)
	chunk.set_meta("retired_grid", (_height_sampler as Field).cliff_grids[key])
	_forget_grid(key)
	chunk.visible = false
	var body := chunk.get_node("TerrainCollision") as StaticBody3D
	body.collision_layer = 0
	body.collision_mask = 0
	add_child(chunk)
	_collision_pending.append({"chunk": chunk, "shapes": payload.collision_shapes, "ahead": true,
			"key": key, "mesh_frame": Engine.get_process_frames()})


func _queue_chunk_collision(chunk: Node3D, payload: Dictionary) -> void:
	if payload.has("collision_shapes"):
		_collision_pending.append({"chunk": chunk, "shapes": payload.collision_shapes})
	else:
		super(chunk, payload)


func course_ready() -> bool:
	return _resident == _window() and _collision_pending.is_empty() and super.course_ready()


func _finalize_collisions() -> void:
	if _collision_pending.is_empty():
		return
	var entry := _collision_pending[0]
	var ahead := entry.has("ahead")
	var paused := get_tree().paused
	if not paused:
		# Charge streaming and mesh activation to the same budget as physics.
		# In particular, never stack the first ahead batch on its mesh frame.
		if Time.get_ticks_usec() - _stream_start >= CATCH_UP_US:
			return
		if ahead and (entry.mesh_frame == Engine.get_process_frames() \
				or (_yield_ahead and not _resident.has_point(entry.key))):
			return
	if not entry.has("shapes"):
		# The surrounding dunes use the usual single coarse shape.
		super()
		return
	var chunk: Node3D = entry.chunk
	var body := chunk.get_node("TerrainCollision") as StaticBody3D
	var shapes: Array[ConcavePolygonShape3D] = entry.shapes
	var index: int = entry.get("index", 0)
	while index < shapes.size():
		var node := CollisionShape3D.new()
		node.shape = shapes[index]
		body.add_child(node)
		index += 1
		if index < shapes.size() and not paused:
			if ahead or Time.get_ticks_usec() - _stream_start >= CATCH_UP_US:
				entry.index = index
				return
	chunk.set_meta("collision_pending", false)
	_collision_pending.pop_front()
	if ahead:
		var key: Vector2i = entry.key
		_pending_chunks.erase(key)
		_stash(key, chunk)
		body.collision_layer = 1
		body.collision_mask = 1
		chunk.visible = true
		if _resident.has_point(key):
			_request_chunk(key)


# Cache one incoming and one recently departed strip, plus a corner.
# Detached nodes retain their meshes and cooked shapes without live draws
# or physics bodies in the world.
func _retire_chunk(key: Vector2i, chunk: Node3D) -> void:
	if chunk.get_meta("collision_pending") or not _has_cliffs(key):
		super(key, chunk)
		return
	chunk.set_meta("retired_grid", (_height_sampler as Field).cliff_grids[key])
	_stash(key, chunk)


func _stash(key: Vector2i, chunk: Node3D) -> void:
	if _recent.size() >= CACHE_LIMIT:
		var oldest: Vector2i = _recent.keys()[0]
		_recent[oldest].queue_free()
		_recent.erase(oldest)
	remove_child(chunk)
	_recent[key] = chunk


func _request_chunk(key: Vector2i) -> void:
	if not _recent.has(key):
		super(key)
		return
	var chunk := _recent[key]
	_recent.erase(key)
	(_height_sampler as Field).cliff_grids[key] = chunk.get_meta("retired_grid")
	chunk.remove_meta("retired_grid")
	_active_chunks[key] = chunk
	add_child(chunk)


func _exit_tree() -> void:
	super._exit_tree()
	for chunk in _recent.values():
		chunk.free()
	_recent.clear()


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if payload.has("walls"):
		chunk.set_meta(&"bounce_contacts", payload.bounce_contacts)
		_add_walls(chunk, payload.walls)
	if _has_cliffs(payload.chunk_key):
		chunk.tree_exiting.connect(_forget_grid.bind(payload.chunk_key))
	return chunk


func _forget_grid(key: Vector2i) -> void:
	(_height_sampler as Field).cliff_grids.erase(key)
