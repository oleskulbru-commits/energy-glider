class_name TerrainManager
extends Node3D

const CHUNK_SIZE := ChunkBuilder.CHUNK_SIZE
const LOAD_RADIUS := 2
const UNLOAD_RADIUS := 3
const INITIAL_LOAD_RADIUS := LOAD_RADIUS
const MAX_MESH_FINALIZE_PER_FRAME := 1
# One dense cliff can contain 50,000 triangles. Bound the work of attaching
# a Jolt shape, not just the number of chunks taken off the queue.
const COLLISION_FACE_BATCH := 3072 * 3
# Keep the normal camera layer and opt the sand into ground-only projectors.
const GROUND_LIGHT_MASK := 1 << 19
const DistantDunes = preload("res://scripts/terrain/distant_dunes.gd")
const Skyline := preload("res://scripts/terrain/terrain_skyline.gd")
const FormationClearance := preload("res://scripts/terrain/formation_clearance.gd")
const LevelRunScript = preload("res://scripts/game/level_run.gd")
const RUN_SESSION_PATH := "user://run_session.cfg"

@export var world_seed: int = 42
@export var sand_material: Material
@export var track_node_path: NodePath
@export var stream_chunks := true
## Campaign only. The open biome courses have no hangar at their origin.
@export var home_hangar := false
## Shared by the campaign's distant relays and tinted by this world's atmosphere.
@export var relay_horizon: ShaderMaterial

var run_origin: Vector2 = Vector2.ZERO
var dune_crests: Dictionary[Vector2i, PackedVector3Array] = {}
var crest_revision := 0
var _height_sampler: DuneHeight
var _active_chunks: Dictionary = {}
var _pending_chunks: Dictionary = {}
var _mesh_ready_queue: Array[Dictionary] = []
var _collision_pending: Array[Dictionary] = []
var _track_node: Node3D
var _distant_dunes: DistantDunes
var _skyline: Skyline


func _ready() -> void:
	add_to_group("terrain_manager")
	# Keep streaming/finalize alive while weapon select pauses the tree.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_apply_session_seed()
	LevelRunScript.ensure(world_seed)
	_height_sampler = _make_height_sampler()
	run_origin = Vector2(global_position.x, global_position.z)
	_height_sampler.set_run_origin(run_origin)
	if home_hangar:
		_height_sampler.prepare_home_pad()

	if track_node_path != NodePath():
		_track_node = get_node_or_null(track_node_path) as Node3D

	# Skip mesh generation while editing — height sampling still works for tools.
	if Engine.is_editor_hint():
		return
	_prewarm_height_cache()
	if stream_chunks:
		_request_initial_chunks()


func _apply_session_seed() -> void:
	# New Game and Restart both create a new world. Try Again keeps this one.
	# Remember the previous seed solely to avoid repeats across app launches.
	var cfg := ConfigFile.new()
	cfg.load(RUN_SESSION_PATH)
	var previous := int(cfg.get_value("terrain", "world_seed", -1))
	world_seed = _new_world_seed(previous)
	cfg.set_value("terrain", "world_seed", world_seed)
	cfg.save(RUN_SESSION_PATH)


func _new_world_seed(previous: int) -> int:
	return LevelRunScript.roll_world_seed(previous)


func _make_height_sampler() -> DuneHeight:
	return DuneHeight.new(world_seed)


func _prewarm_height_cache() -> void:
	var journey_m := LevelRunScript.journey_length_m()
	var sample_step := CHUNK_SIZE
	var origin_x := run_origin.x
	var origin_z := run_origin.y
	var west_m := 0.0
	while west_m <= journey_m + CHUNK_SIZE:
		_height_sampler.sample_height(origin_x - west_m, origin_z)
		west_m += sample_step
	for lateral in [-512.0, 512.0]:
		west_m = 0.0
		while west_m <= journey_m + CHUNK_SIZE:
			_height_sampler.sample_height(origin_x - west_m, origin_z + lateral)
			west_m += sample_step * 2.0


func _request_initial_chunks() -> void:
	if not stream_chunks:
		return
	for dx in range(-INITIAL_LOAD_RADIUS, INITIAL_LOAD_RADIUS + 1):
		for dz in range(-INITIAL_LOAD_RADIUS, INITIAL_LOAD_RADIUS + 1):
			_request_chunk(Vector2i(dx, dz))


func set_track_node(node: Node3D) -> void:
	_track_node = node


func set_dust_flow(flow: Vector3) -> void:
	if _distant_dunes != null:
		_distant_dunes.set_dust_flow(flow)


func ensure_loaded_at(world_pos: Vector3) -> void:
	if Engine.is_editor_hint():
		return
	var center := _world_to_chunk(world_pos)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			_request_chunk(Vector2i(center.x + dx, center.y + dz))


func tower_departure_direction(_tower: Vector3) -> Vector2:
	return Vector2.LEFT


## Biome and dominant region at a terrain-local point.
## Plain terrain scenes have no regional layout.
func biome_location(_point: Vector3) -> PackedStringArray:
	return PackedStringArray()


## Zero-based occurrence of this biome on the route, independent of travel direction.
func biome_visit_index(_point: Vector3) -> int:
	return 0


## Camera cues at a terrain-local point. X is open sand, Y is canyon
## confinement, Z enables drop detection. No extra surface queries.
func camera_landscape(_point: Vector3) -> Vector3:
	return Vector3.ZERO


func sample_height(world_x: float, world_z: float) -> float:
	return _height_sampler.sample_height(world_x, world_z)


## Linear ground reflectance and its weight over the default red sand.
## Outposts are placed before distant chunks load. Use the procedural fields
## here, independent of the current time and the rider's streaming window.
func sample_tower_ground(_point: Vector3) -> Vector4:
	return Vector4.ZERO


## Linear diffuse return at the board and a signed bias towards the +Z bank.
func sample_rider_bounce(_point: Vector3, _clearance: float) -> Vector4:
	return Vector4.ZERO


## Only regions with solid formations above the rideable terrain opt in.
func formation_clearance_at(_world_x: float) -> FormationClearance:
	return null


func sample_normal(world_x: float, world_z: float, epsilon: float = 1.0) -> Vector3:
	return _height_sampler.sample_normal(world_x, world_z, epsilon)


## West door and apron of home_tower.tscn. Include the mast's clearance
## before opening the sail, and keep the sand wake off the entire steel deck.
func inside_home_hangar(point: Vector3) -> bool:
	if not home_hangar:
		return false
	var local := Vector2(point.x, point.z) - run_origin
	return local.x >= -10.2 and local.x <= 9.5 and absf(local.y) <= 8.5 and point.y < _height_sampler.home_pad_height + 6.3


func on_home_deck(point: Vector3) -> bool:
	if not home_hangar:
		return false
	var local := Vector2(point.x, point.z) - run_origin
	return inside_home_hangar(point) or (local.x >= -15.1 and local.x <= -9.0 and absf(local.y) < 5.25)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or not stream_chunks:
		return
	_update_streaming()
	_finalize_chunks()
	if _skyline:
		_skyline.follow(_get_track_position())


func _finalize_chunks() -> void:
	_finalize_meshes()
	_finalize_collisions()


func spawn_progress() -> float:
	if not stream_chunks:
		return 1.0
	var center := _world_to_chunk(_get_track_position())
	var complete := 0
	for x in range(-1, 2):
		for z in range(-1, 2):
			var chunk := _active_chunks.get(center + Vector2i(x, z)) as Node3D
			if chunk != null and not chunk.get_meta("collision_pending", true):
				complete += 1
	return complete / 9.0


func _get_track_position() -> Vector3:
	if _track_node != null:
		return _track_node.global_position
	return Vector3.ZERO


func _update_streaming() -> void:
	var track_pos := _get_track_position()
	if _distant_dunes == null and sand_material is BaseMaterial3D:
		_distant_dunes = DistantDunes.new(world_seed, sand_material, relay_horizon)
		# Keep get_children() limited to the playable chunks and their colliders.
		add_child(_distant_dunes, false, Node.INTERNAL_MODE_BACK)
	if _distant_dunes != null:
		_distant_dunes.follow(track_pos)
	var center := _world_to_chunk(track_pos)

	for dx in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
		for dz in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
			var key := Vector2i(center.x + dx, center.y + dz)
			if not _active_chunks.has(key) and not _pending_chunks.has(key):
				_request_chunk(key)

	var keys_to_remove: Array[Vector2i] = []
	for key: Vector2i in _active_chunks.keys():
		if _chunk_chebyshev_distance(key, center) > UNLOAD_RADIUS:
			keys_to_remove.append(key)

	for key in keys_to_remove:
		var chunk: Node3D = _active_chunks[key]
		_active_chunks.erase(key)
		remove_crests(key)
		_remove_collision_pending_for_chunk(chunk)
		_retire_chunk(key, chunk)


func register_crests(key: Vector2i, points: PackedVector3Array) -> void:
	dune_crests[key] = points
	crest_revision += 1


func remove_crests(key: Vector2i) -> void:
	if dune_crests.erase(key):
		crest_revision += 1


func _retire_chunk(_key: Vector2i, chunk: Node3D) -> void:
	chunk.queue_free()


func _remove_collision_pending_for_chunk(chunk: Node3D) -> void:
	for i in range(_collision_pending.size() - 1, -1, -1):
		if _collision_pending[i].get("chunk") == chunk:
			_collision_pending.remove_at(i)


func _request_chunk(key: Vector2i) -> void:
	if _active_chunks.has(key) or _pending_chunks.has(key):
		return

	_pending_chunks[key] = WorkerThreadPool.add_task(_build_chunk_async.bind(key))


func _exit_tree() -> void:
	for job: int in _pending_chunks.values():
		if job >= 0:
			WorkerThreadPool.wait_for_task_completion(job)
	_pending_chunks.clear()


func _dune_worker_field() -> DuneHeight:
	var sampler := _make_height_sampler()
	sampler.set_run_origin(run_origin)
	sampler.home_pad_height = _height_sampler.home_pad_height
	return sampler


func _build_chunk_async(key: Vector2i) -> void:
	var sampler := _dune_worker_field()
	var build_result := ChunkBuilder.build(sampler, key.x, key.y)
	call_deferred("_on_chunk_built", _chunk_payload(key, sampler, build_result))


func _chunk_payload(key: Vector2i, _sampler: DuneHeight, build_result: Dictionary) -> Dictionary:
	return {
		"chunk_key": key,
		"mesh_arrays": build_result["mesh_arrays"],
		"crests": ChunkBuilder.crest_points(build_result),
		"collision_faces": ChunkBuilder.collision_faces(build_result),
	}


func _on_chunk_built(payload: Dictionary) -> void:
	var key: Vector2i = payload["chunk_key"]
	if not is_inside_tree():
		return
	var job: int = _pending_chunks.get(key, -1)
	if job >= 0:
		WorkerThreadPool.wait_for_task_completion(job)
		_pending_chunks[key] = -1
	if _active_chunks.has(key):
		_pending_chunks.erase(key)
		return
	_mesh_ready_queue.append(payload)


func _sort_mesh_queue_by_player() -> void:
	var center := _world_to_chunk(_get_track_position())
	_mesh_ready_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var key_a: Vector2i = a["chunk_key"]
		var key_b: Vector2i = b["chunk_key"]
		return _chunk_chebyshev_distance(key_a, center) < _chunk_chebyshev_distance(key_b, center)
	)


func _finalize_meshes() -> void:
	if _mesh_ready_queue.is_empty():
		return

	_sort_mesh_queue_by_player()
	var center := _world_to_chunk(_get_track_position())
	var finalized := 0

	while finalized < MAX_MESH_FINALIZE_PER_FRAME and not _mesh_ready_queue.is_empty():
		var payload: Dictionary = _mesh_ready_queue.pop_front()
		var key: Vector2i = payload["chunk_key"]
		_pending_chunks.erase(key)

		if _active_chunks.has(key):
			continue
		if _chunk_chebyshev_distance(key, center) > UNLOAD_RADIUS:
			continue

		var chunk := _finalize_mesh(payload)
		_active_chunks[key] = chunk
		if payload.has("crests"):
			register_crests(key, payload.crests)
		add_child(chunk)
		_queue_chunk_collision(chunk, payload)
		finalized += 1


func _queue_chunk_collision(chunk: Node3D, payload: Dictionary) -> void:
	_collision_pending.append({"chunk": chunk, "key": payload.chunk_key,
			"collision_faces": payload.collision_faces, "first": 0})


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk_root := Node3D.new()
	var key: Vector2i = payload["chunk_key"]
	chunk_root.name = "Chunk_%d_%d" % [key.x, key.y]
	chunk_root.set_meta("collision_pending", true)

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, payload["mesh_arrays"])

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.layers |= GROUND_LIGHT_MASK
	mesh_instance.mesh = mesh
	if sand_material != null:
		mesh_instance.material_override = sand_material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	chunk_root.add_child(mesh_instance)

	var static_body := StaticBody3D.new()
	static_body.name = "TerrainCollision"
	static_body.collision_layer = 1
	chunk_root.add_child(static_body)

	return chunk_root


func _finalize_collisions() -> void:
	if _collision_pending.is_empty():
		return

	# A new checkpoint or turn can move the rider past an unfinished outer
	# strip. Keep partial progress on each tile and service the closest first.
	var index := 0
	if _collision_pending.size() > 1:
		var center := _world_to_chunk(_get_track_position())
		var closest := center.distance_squared_to(_collision_pending[0].key)
		for i in range(1, _collision_pending.size()):
			# Badlands also queues prebuilt shapes with its own activation path.
			if not _collision_pending[i].has("key"):
				continue
			var distance := center.distance_squared_to(_collision_pending[i].key)
			if distance < closest:
				closest = distance
				index = i
	var entry := _collision_pending[index]
	var chunk: Node3D = entry.chunk
	if not is_instance_valid(chunk):
		_collision_pending.remove_at(index)
		return
	var static_body := chunk.get_node_or_null("TerrainCollision") as StaticBody3D
	if not static_body:
		_collision_pending.remove_at(index)
		return

	var faces: PackedVector3Array = entry.collision_faces
	var first: int = entry.first
	while first < faces.size():
		var stop := mini(first + COLLISION_FACE_BATCH, faces.size())
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces if stop == faces.size() and first == 0 else faces.slice(first, stop))
		var collision_shape := CollisionShape3D.new()
		collision_shape.shape = shape
		static_body.add_child(collision_shape)
		first = stop
		# Loading screens can finish a whole tile. During play the remaining
		# triangles stay queued and spawn checks still see an unfinished tile.
		if first < faces.size() and not get_tree().paused:
			entry.first = first
			return
	chunk.set_meta("collision_pending", false)
	_collision_pending.remove_at(index)


func _world_to_chunk(world_pos: Vector3) -> Vector2i:
	return Vector2i(
		int(floor(world_pos.x / CHUNK_SIZE)),
		int(floor(world_pos.z / CHUNK_SIZE))
	)


func _chunk_chebyshev_distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))
