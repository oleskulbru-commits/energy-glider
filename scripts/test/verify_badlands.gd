extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_badlands.gd
const COURSE := preload("res://scenes/test/badlands_test.tscn")
var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	var scene := COURSE.instantiate()
	root.add_child(scene)
	current_scene = scene
	var course := scene.get_node("SubViewport/Course")
	var glider: GliderPlayer = course.glider
	var terrain: TerrainManager = course.terrain
	for frame in 1800:
		await process_frame
		if not course.loading.visible:
			break
	if course.loading.visible:
		push_error("Badlands course did not finish loading")
		quit(1)
		return

	_check(get_nodes_in_group("upgrade_tower").size() == 3, "Expected just three towers")
	for tower: UpgradeTower in course.towers:
		var p := tower.global_position
		var target := 1.0 if tower.tower_index == 2 else 0.0
		_check(is_equal_approx(course.terrain.region_at(p), target), "Unexpected biome at " + tower.name)
		var y := terrain.sample_height(p.x, p.z) + UpgradeTower.GROUND_OFFSET
		_check(absf(p.y - y) < 0.01, "Floating tower " + tower.name)

	# The two triangles of each grid cell must agree with the flight probes even
	# on the steep shelf where the continuous noise used to launch the board.
	await physics_frame
	var space := glider.get_world_3d().direct_space_state
	for offset in [0.25, 1.5, 3.75]:
		for z in range(150, 208, 3):
			var top := Vector3(-1060.0 + offset, 200.0, z + offset)
			var query := PhysicsRayQueryParameters3D.create(top, top - Vector3.UP * 250.0, 1)
			var hit := space.intersect_ray(query)
			_check(not hit.is_empty() and absf(hit.position.y - terrain.sample_height(top.x, top.z)) < 0.01,
				"Board and cliff heights disagree at %s" % top)

	# Holding W alone should take the player through both blends without
	# correction, a loading stop or a fall through the ground.
	Input.action_press("move_forward")
	var finish: float = course.towers.back().position.x
	var min_clearance := INF
	for tick in 7200:
		await physics_frame
		var p := glider.global_position
		min_clearance = minf(min_clearance, p.y - terrain.sample_height(p.x, p.z))
		if p.x < finish:
			break
	Input.action_release("move_forward")
	_check(glider.global_position.x < finish, "Did not reach Tower 3")
	_check(absf(glider.global_position.z) < 24.0, "Cross-slope pushed the glider off the route")
	_check(min_clearance > 0.0, "Glider passed through the course")
	if not _failed:
		print("Badlands course verification passed.")
	quit(1 if _failed else 0)
