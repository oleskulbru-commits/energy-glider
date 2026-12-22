extends TerrainManager

## The same terrain as a run, with a fixed camera. Build only the westward
## view, without a gameplay session, collision meshes or a streaming loop.
const COLUMNS := LOAD_RADIUS + 1
const ROWS := LOAD_RADIUS * 2 + 1

var _job := -1
var _patches: Array[Dictionary] = []
var _center: Vector2i
var _segments: Array


func _ready() -> void:
	set_process(false)
	_segments = LevelRunGenerator.generate(world_seed)
	_height_sampler = DuneHeight.new(world_seed, _segments)
	var rider := get_node(track_node_path) as Node3D
	_center = _world_to_chunk(rider.position)
	# Resolve the catalog on the main thread before building the meshes.
	# Resting hover clearance measured at this point in the run.
	rider.position.y = sample_height(rider.position.x, rider.position.z) + 0.853
	_distant_dunes = DistantDunes.new(world_seed, sand_material)
	add_child(_distant_dunes)
	_distant_dunes.follow(rider.position)
	_patches.resize(COLUMNS * ROWS)
	_job = WorkerThreadPool.add_group_task(_build_patch, _patches.size(), 3)


func _build_patch(index: int) -> void:
	var key := _center + Vector2i(-floori(float(index) / ROWS), index % ROWS - LOAD_RADIUS)
	var patch := ChunkBuilder.build(DuneHeight.new(world_seed, _segments), key.x, key.y)
	_patches[index] = { "key": key, "arrays": patch.mesh_arrays, "crests": ChunkBuilder.crest_points(patch) }


func finish_build() -> bool:
	if _job == -1:
		return true
	if not WorkerThreadPool.is_group_task_completed(_job):
		return false
	WorkerThreadPool.wait_for_group_task_completion(_job)
	_job = -1
	for patch in _patches:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, patch.arrays)
		var surface := MeshInstance3D.new()
		surface.mesh = mesh
		surface.material_override = sand_material
		surface.layers |= GROUND_LIGHT_MASK
		add_child(surface)
		dune_crests[patch.key] = patch.crests
	crest_revision += 1
	_patches.clear()
	return true


func _exit_tree() -> void:
	if _job != -1:
		WorkerThreadPool.wait_for_group_task_completion(_job)
		_job = -1
