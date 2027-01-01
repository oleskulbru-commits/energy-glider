extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_badlands.gd
const Fixture := preload("res://scripts/test/terrain_fixture.gd")
const Badlands := preload("res://scripts/test/badlands_test.gd")
const Heights := preload("res://scripts/test/badlands_height.gd")
const Scatter := preload("res://scripts/test/badlands_scatter.gd")
const Rocks := preload("res://scripts/test/badlands_rocks.gd")
var _failed := false
var _jumped := false


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	await _verify_course()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Badlands audio survived teardown")
	if not _failed:
		print("Badlands course verification passed.")
	quit(1 if _failed else 0)


func _verify_course() -> void:
	var scene := Fixture.badlands()
	root.add_child(scene)
	current_scene = scene
	var course: Badlands = scene.get_node("SubViewport/Course")
	var glider: GliderPlayer = course.glider
	var terrain := course.terrain
	var scale := Vector2(1.0, terrain.width_scale)
	# The spawn can be ready before the distant arch and both launch
	# faces. Wait for their physics shapes before casting through them.
	for frame in 1800:
		await process_frame
		if not course.loading.visible and terrain._mesh_ready_queue.is_empty() and terrain._collision_pending.is_empty():
			break
	if course.loading.visible or not terrain._mesh_ready_queue.is_empty() or not terrain._collision_pending.is_empty():
		_check(false, "Badlands course did not finish loading its collision shapes")
		return

	_check(get_nodes_in_group("upgrade_tower").size() == 3, "Expected just three towers")
	for tower: UpgradeTower in course.towers:
		var p := tower.global_position
		var target := 1.0 if tower.tower_index == 2 else 0.0
		_check(is_equal_approx(course.terrain.region_at(p), target), "Unexpected biome at " + tower.name)
		var y := terrain.sample_height(p.x, p.z) + UpgradeTower.GROUND_OFFSET
		_check(absf(p.y - y) < 0.01, "Floating tower " + tower.name)

	# Sample both triangles through the launch faces and landing edges.
	await physics_frame
	var space := glider.get_world_3d().direct_space_state
	_check_formations(terrain, space, scale)
	var left := terrain.route_position(Heights.LEFT_LIP)
	var right := terrain.route_position(Heights.RIGHT_LIP)
	for lip: Vector3 in [left, right]:
		for offset in [0.25, 1.5, 3.75]:
			for x in range(-52, 12, 4):
				var top := lip + Vector3(x + offset, 200.0, offset)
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

	# A low route through each cut should remain open across the full ridge.
	for z in range(0, ceili(252.0 * scale.y) + 1, 4):
		_check(terrain.sample_height(-1144.0, z) < 14.0, "Left wash blocked at z=%d" % z)
		_check(terrain.sample_height(-1436.0, -z) < 14.0, "Right wash blocked at z=%d" % -z)
	_check_diagonal(terrain, Vector2(-842, 4) * scale, Vector2(-959, left.z))
	_check_diagonal(terrain, Vector2(-1072, -4) * scale, Vector2(-1208, right.z))
	glider.jumped.connect(func(): _jumped = true)
	await _ride_cliff(course, KEY_4, left)
	await _ride_cliff(course, KEY_5, right)
	await _ride_arch(course)
	if course.terrain.extra_plateaus:
		_check(Heights.plateaus.size() == Badlands.PLATEAU_KEYS.size(), "Missing plateau checkpoint")
		for index in Heights.plateaus.size():
			await _ride_plateau(course, Badlands.PLATEAU_KEYS[index], Heights.plateaus[index])
		await _boosted_turn_landing(course)


func _check_formations(terrain: Badlands.CourseTerrain, space: PhysicsDirectSpaceState3D, scale: Vector2) -> void:
	var meshes := {}
	var talus: ArrayMesh
	for chunk in terrain.get_children():
		for node in chunk.get_children():
			if not node is MultiMeshInstance3D:
				continue
			if node.name.begins_with("Formation_"):
				meshes[node.multimesh.mesh] = true
			elif node.name == "Talus":
				talus = node.multimesh.mesh
	_check(meshes.size() == Rocks.ARCH + 1, "Expected all rock variants on the F6 seed")
	_check(talus != null, "Missing loose stones")
	if talus:
		meshes[talus] = true
	_check_rock_materials(meshes, terrain.sand_material as StandardMaterial3D, terrain._surface)

	# A filled hull would block the opening. A missing collider would also
	# pass that test, so probe the ceiling and both feet from inside.
	var p := Scatter.ARCH * scale
	var center := Vector3(p.x, terrain.sample_height(p.x, p.y) + 4.0, p.y)
	for direction: Vector3 in [Vector3.UP, Vector3.BACK, Vector3.FORWARD]:
		var ray := PhysicsRayQueryParameters3D.create(center, center + direction * 30.0, 1)
		var hit := space.intersect_ray(ray)
		_check(not hit.is_empty() and center.distance_to(hit.position) > 8.0,
			"Missing or obstructed arch wall toward %s" % direction)


func _check_rock_materials(meshes: Dictionary, sand: StandardMaterial3D, ground: ShaderMaterial) -> void:
	var surface: ShaderMaterial
	for mesh: ArrayMesh in meshes:
		if surface == null:
			surface = mesh.surface_get_material(0) as ShaderMaterial
		_check(surface != null and mesh.surface_get_material(0) == surface,
			"All rock variants should share the same material")
	if surface == null:
		return
	var density := sand.albedo_texture.get_width() * sand.uv1_scale.x
	for material: ShaderMaterial in [ground, surface]:
		_check(is_equal_approx(material.get_shader_parameter("texels_per_metre"), density),
			"Rock texture density differs from the sand")
		_check(material.get_shader_parameter("sand") == sand.albedo_texture, "Rock dust should use the terrain sand")
	var scans := {
		"crust_color": "canyon_sandstone_rock_vimldgeg_color",
		"crust": "canyon_sandstone_rock_vimldgeg_surface",
		"bedding_color": "layered_rock_cliff_ulliefuew_color",
		"bedding": "layered_rock_cliff_ulliefuew_surface",
	}
	for channel: String in scans:
		var tile := surface.get_shader_parameter(channel) as Texture2D
		_check(tile != null and tile.resource_name == scans[channel] and ground.get_shader_parameter(channel) == tile,
			"Terrain and formations should share " + scans[channel])
		var data := tile.get_image() if tile else null
		_check(data != null and data.get_size() == Vector2i(256, 256)
			and data.get_format() == Image.FORMAT_RGBA8 and data.get_mipmap_count() == 8,
			"Unexpected rock texture settings for " + channel)
	var shared := preload("res://shaders/test/badlands_sandstone.gdshaderinc").code
	for line in shared.split("\n"):
		if line.begins_with("uniform sampler2D "):
			_check(line.contains("filter_nearest"), "Sandstone must use nearest filtering: " + line)


func _checkpoint(course: Badlands, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	course._unhandled_key_input(event)
	for frame in 600:
		await process_frame
		if not course.loading.visible:
			break


func _ride_plateau(course: Badlands, key: Key, shelf: Heights.Plateau) -> void:
	await _checkpoint(course, key)
	var glider := course.glider
	var start := glider.global_position
	var approach := course.terrain.route_position(shelf.approach())
	_check(not course.loading.visible and absf(start.x - approach.x) < 1.0
		and absf(start.z - approach.z) < 1.0, "Plateau checkpoint failed for %s" % key)
	var on_top := false
	var dropped := false
	var landed := false
	var min_clearance := INF
	Input.action_press("move_forward")
	for tick in 2400:
		await physics_frame
		var p := glider.global_position
		var clearance := p.y - course.terrain.sample_height(p.x, p.z)
		min_clearance = minf(min_clearance, clearance)
		if -p.x > shelf.crest and -p.x < shelf.lip and glider.is_grounded():
			on_top = on_top or p.y > start.y + shelf.rise * 0.7
		if -p.x > shelf.lip and glider.is_gliding() and clearance > shelf.rise * 0.5:
			dropped = true
		if dropped and glider.is_grounded():
			landed = true
			break
	Input.action_release("move_forward")
	_check(on_top and landed and min_clearance > 0.0 and absf(glider.global_position.z - approach.z) < 10.0,
		"Failed to climb, drop and land from the plateau at z=%s" % approach.z)


func _boosted_turn_landing(course: Badlands) -> void:
	# Replay the last metre of a drop onto the broken rim before Tower 2.
	# The old controller went past 350 m/s upwards *after* reporting a landing.
	const YAW := -1.36
	var board := course.glider
	course._jump_facing(Vector3(-1107.0, 0.0, 173.67), YAW)
	for frame in 600:
		await process_frame
		if not course.loading.visible:
			break
	if course.loading.visible:
		_check(false, "Timed out loading the cliff landing")
		return
	await physics_frame
	board.teleport_to(board.global_position + Vector3.UP * 0.16, YAW)
	board._state = GliderPlayer.State.GLIDING
	board._airborne_time = 1.0
	board.velocity = Basis(Vector3.UP, YAW) * Vector3.BACK * 28.0 + Vector3.DOWN * 14.0
	Input.action_press("move_forward")
	Input.action_press("boost")
	Input.action_press("steer_left", 0.36)
	var landed := false
	var min_up := 1.0
	var peak_rise := 0.0
	var yaw_error := 0.0
	for tick in 330:
		await physics_frame
		if tick == 30:
			Input.action_release("steer_left")
			Input.action_release("boost")
			Input.action_release("move_forward")
		landed = landed or board.is_grounded()
		min_up = minf(min_up, board._ground_normal.y)
		peak_rise = maxf(peak_rise, board.velocity.y)
		yaw_error = maxf(yaw_error, absf(angle_difference(board.get_yaw(), board.rotation.y)))
	_check(landed and min_up > 0.0, "Tilted landing lost upward support")
	_check(peak_rise < 10.0 and board._get_raw_clearance() < 2.0,
		"Boosted turn launched the glider at %.2f m/s" % peak_rise)
	_check(yaw_error < 0.2, "Hover forces spun the board by %.2f rad in one frame" % yaw_error)


func _ride_arch(course: Badlands) -> void:
	await _checkpoint(course, KEY_6)
	var glider := course.glider
	var p := course.terrain.route_position(Scatter.ARCH_RUN)
	_check(not course.loading.visible and absf(glider.global_position.x - Scatter.ARCH_RUN.x) < 1.0,
		"Arch checkpoint failed")
	Input.action_press("move_forward")
	var passed := false
	for tick in 1100:
		await physics_frame
		var pos := glider.global_position
		if absf(pos.z - p.z) > 7.0:
			break
		if pos.x < Scatter.ARCH.x - 52.0:
			passed = true
			break
	Input.action_release("move_forward")
	_check(passed, "Could not ride through the arch at cruise speed")


func _check_diagonal(terrain: TerrainManager, start: Vector2, end: Vector2) -> void:
	# Spurs on the sand fans can block a climb from the side even when both
	# westbound runs are clear. Check each four-meter step against cruise grade.
	var count := ceili(start.distance_to(end) / 4.0)
	var step := (end - start) / count
	var base := terrain.sample_height(start.x, start.y)
	var previous := base
	for i in range(1, count + 1):
		var p := start + step * i
		var y := terrain.sample_height(p.x, p.y)
		_check(absf(y - previous) < step.length() * GliderPhysics.UPHILL_GRADE_REF,
			"Steep obstruction on the diagonal climb at %s" % p)
		previous = y
	_check(previous > base + 15.0, "Diagonal climb never reached the ridge at %s" % end)


func _ride_cliff(course: Badlands, key: Key, lip: Vector3) -> void:
	var glider := course.glider
	await _checkpoint(course, key)
	_check(not course.loading.visible and absf(glider.global_position.z - lip.z) < 2.0,
		"Climb checkpoint failed for %s" % lip)

	# No boost or injected velocity. Jump once, land across the cut, then
	# ride off the second left ledge without tapping jump again.
	var start_y := glider.global_position.y
	var takeoff_y := 0.0
	var over_cut := false
	var landed := false
	var dropped := false
	var min_clearance := INF
	_jumped = false
	Input.action_press("move_forward")
	for tick in 2700:
		await physics_frame
		var p := glider.global_position
		var past := lip.x - p.x
		var clearance := p.y - course.terrain.sample_height(p.x, p.z)
		min_clearance = minf(min_clearance, clearance)
		if past >= -9.0 and takeoff_y == 0.0:
			takeoff_y = p.y
			Input.action_press("jump")
		elif Input.is_action_pressed("jump"):
			Input.action_release("jump")
		if past > 10.0 and past < 30.0 and glider.is_gliding() and clearance > 22.0:
			over_cut = true
		if past > 42.0 and past < 100.0 and glider.is_grounded() and p.y > start_y + 18.0:
			landed = true
		if past > 130.0 and glider.is_gliding() and clearance > 9.0:
			dropped = true
		if past >= 350.0:
			break
	Input.action_release("move_forward")
	Input.action_release("jump")
	_check(takeoff_y > start_y + 27.0, "Failed to climb %s" % lip)
	_check(_jumped and over_cut and landed, "Did not jump to the far shelf at %s" % lip)
	_check(key != KEY_4 or dropped, "Board stuck to the second drop")
	_check(min_clearance > 0.0 and glider.global_position.x <= lip.x - 350.0
		and glider.global_position.y < 17.0, "Failed to reach the basin after %s" % lip)
