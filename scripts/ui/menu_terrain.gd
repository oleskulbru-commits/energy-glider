extends TerrainManager

## The same terrain as a run, with a fixed camera. Build only the westward
## view, without a gameplay session, collision meshes or a streaming loop.
const COLUMNS := LOAD_RADIUS + 1
const ROWS := LOAD_RADIUS * 2 + 1
const DuneSurface := preload("res://scripts/materials/dune_surface.gd")
const LightGrid := preload("res://scripts/terrain/dune_light_grid.gd")

var _job := -1
var _dune_material: ShaderMaterial
var _patches: Array[Dictionary] = []
var _center: Vector2i
var _segments: Array


func _ready() -> void:
	set_process(false)
	_segments = LevelRunGenerator.generate(world_seed)
	_height_sampler = DuneHeight.new(world_seed, _segments)
	# Match the campaign summit without loading the hangar or a run.
	_height_sampler.prepare_home_pad()
	var rider := get_node(track_node_path) as Node3D
	_center = _world_to_chunk(rider.position)
	# Resting hover clearance above the same graded terrain as the mesh.
	rider.position.y = sample_height(rider.position.x, rider.position.z) + 0.853
	var dunes := DuneSurface.new(sand_material, world_seed)
	_dune_material = dunes.material
	var clock := get_node("../DayNightCycle") as DayNightCycle
	clock.dune_light.bind(_dune_material)
	_distant_dunes = DistantDunes.new(world_seed, dunes.sand, relay_horizon)
	add_child(_distant_dunes)
	_distant_dunes.follow(rider.position)
	_patches.resize(COLUMNS * ROWS)
	_job = WorkerThreadPool.add_group_task(_build_patch, _patches.size(), 3)


func _build_patch(index: int) -> void:
	var key := _center + Vector2i(-floori(float(index) / ROWS), index % ROWS - LOAD_RADIUS)
	var field := DuneHeight.new(world_seed, _segments)
	field.home_pad_height = _height_sampler.home_pad_height
	var patch := ChunkBuilder.build(field, key.x, key.y)
	LightGrid.new().bake(patch, field)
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
		surface.material_override = _dune_material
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
