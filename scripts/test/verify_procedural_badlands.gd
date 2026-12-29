extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_badlands.gd
const COURSE := preload("res://scenes/test/procedural_badlands_test.tscn")
const Sandbox := preload("res://scripts/test/procedural_badlands_test.gd")
const Plan := preload("res://scripts/test/procedural_badlands_plan.gd")
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	await _verify_course()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Procedural Badlands audio survived teardown")
	if not _failed:
		print("Procedural Badlands verification passed.")
	quit(1 if _failed else 0)


func _verify_course() -> void:
	var scene := COURSE.instantiate()
	root.add_child(scene)
	current_scene = scene
	var forks := {}
	for s in Plan.TEST_SEEDS:
		var course: Sandbox = current_scene.get_node("SubViewport/Course")
		await _wait_for_load(course)
		var terrain := course.terrain as Sandbox.GeneratedTerrain
		var plan := terrain.layout()
		print("Seed ", s, "  ", plan.mesas.size(), " climbs")
		_check(terrain.world_seed == s, "Seed switch failed")
		_check(plan.mesas.size() >= 6, "Missing climbs")
		for tower in course.towers:
			var p := tower.global_position
			var target := 1.0 if tower.tower_index == 2 else 0.0
			_check(is_equal_approx(terrain.region_at(p), target), "Wrong terrain at " + tower.name)
			var ground := terrain.sample_height(p.x, p.z) + UpgradeTower.GROUND_OFFSET
			_check(absf(p.y - ground) < 0.01, "Floating " + tower.name)
		if s == Plan.TEST_SEEDS.front():
			await _check_overview(course, terrain)
			await _check_streaming(course, terrain)
		for i in 2:
			await _jump(course, i, plan.mesas[i])
		_check_center(terrain)
		var legs := _split_legs(plan)
		_check(legs != 0, "No distinct alternative on seed %d" % s)
		forks[legs] = true
		await _cross(course, plan, false)
		await _cross(course, plan, true)
		if s != Plan.TEST_SEEDS.back():
			_press(KEY_N)
			for frame in 2400:
				await process_frame
				if current_scene != null and not is_instance_valid(course):
					break
			if current_scene == null or is_instance_valid(course):
				_check(false, "Next seed failed to load")
				return
	_check(forks.size() >= 3, "Expected forks before, after and on both sides of the basin tower")


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = key
	root.push_input(event)


func _wait_for_load(course: Sandbox) -> void:
	for frame in 2400:
		await process_frame
		if not course.loading.visible and course.terrain.course_ready():
			return
	_check(false, "Loading timed out")


func _check_overview(course: Sandbox, terrain: Sandbox.GeneratedTerrain) -> void:
	_press(KEY_M)
	await _wait_for_load(course)
	var camera := course.get_viewport().get_camera_3d()
	_check(terrain.surveying and camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "No map")
	_check(course.glider.freeze and not terrain._distant_dunes.visible, "Glider or horizon visible on map")
	_press(KEY_M)
	await _wait_for_load(course)
	_check(not course.glider.freeze and course.rig.get_follow_camera().current, "Did not return to flight")


func _check_streaming(course: Sandbox, terrain: Sandbox.GeneratedTerrain) -> void:
	var field := terrain._height_sampler as Sandbox.GeneratedTerrain.Field
	var original := terrain.sample_height(-1250.0, 256.0)
	for z in [1817.0, -2903.0, 0.0]:
		var p := Vector3(-1250.0, 0.0, z)
		course._jump_to(p)
		await _wait_for_load(course)
		_check(terrain.region_at(p) == 1.0 and field.cliff_grids.has(terrain._world_to_chunk(p)),
			"Badlands ended at %s" % p)
		for key: Vector2i in field.cliff_grids:
			_check(terrain._active_chunks.has(key), "Unloaded cliff grid retained")
	_check(is_equal_approx(original, terrain.sample_height(-1250.0, 256.0)), "Cliffs changed after reloading")


func _check_center(terrain: TerrainManager) -> void:
	# A clear straight shot must not reappear on either leg of the course.
	for start in [520, 1320]:
		var blocked := 0
		for west in range(start, start + 640, 4):
			if terrain.sample_height(-west, 0.0) > 25.0:
				blocked += 4
		_check(blocked >= 64, "Missing central cliffs west of %d" % start)


func _split_legs(plan: Plan) -> int:
	var legs := 0
	for west in range(250, 2250, 20):
		if absf(plan.wash_z(west) - plan.wash_z(west, true)) > 120.0:
			legs |= 1 if west < -Plan.TOWER.x else 2
	return legs


func _cross(course: Sandbox, plan: Plan, outside: bool) -> void:
	_press(KEY_R)
	await _wait_for_load(course)
	var glider := course.glider
	# The branches can stay separate all the way to the return dunes.
	var finish: float = course.towers.back().position.x
	var minimum := INF
	var deviation := 0.0
	Input.action_press("move_forward")
	for tick in 9000:
		await physics_frame
		var p := glider.global_position
		minimum = minf(minimum, p.y - course.terrain.sample_height(p.x, p.z))
		deviation = maxf(deviation, absf(plan.wash_z(-p.x, outside) - p.z))
		if p.x < finish:
			break
		# Use the same controls as the player. Aim ahead of the board and
		# ease off as the nose swings into line. No boost, jump or warping.
		var aim := atan2(-32.0, plan.wash_z(-p.x + 32.0, outside) - p.z)
		var turn := angle_difference(aim, glider.get_yaw()) * 2.65 + glider.get_yaw_velocity() * 0.18
		Input.action_press("steer_right", clampf(turn, 0.0, 1.0))
		Input.action_press("steer_left", clampf(-turn, 0.0, 1.0))
	Input.action_release("move_forward")
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	print("  ", "alternate" if outside else "primary", "  finish ", glider.global_position.round(),
		"  max deviation ", snappedf(deviation, 0.1))
	_check(glider.global_position.x < finish and minimum > 0.0 and deviation < 18.0,
		"Westward crossing failed at %s, deviation %.2f" % [glider.global_position, deviation])


func _jump(course: Sandbox, index: int, mesa: Plan.Mesa) -> void:
	_press(Sandbox.ROUTES[index])
	await _wait_for_load(course)
	var glider := course.glider
	var jumped := false
	var cleared := false
	var landed := false
	var peak := 0.0
	Input.action_press("move_forward")
	for tick in 2200:
		await physics_frame
		var p := glider.global_position
		var offset := Vector2(p.x, p.z) - mesa.lip
		var progress := offset.dot(mesa.direction)
		if progress >= -9.0 and not jumped:
			Input.action_press("jump")
			jumped = true
		elif Input.is_action_pressed("jump"):
			Input.action_release("jump")
		if progress > 9.0 and progress < mesa.gap - 4.0 and glider.is_gliding():
			peak = maxf(peak, p.y - course.terrain.sample_height(p.x, p.z))
			cleared = peak > 15.0
		if progress > mesa.gap and progress < mesa.gap + 82.0 and glider.is_grounded() and p.y > mesa.rise - 5.0:
			landed = true
			break
		if progress > mesa.gap + 82.0:
			break
	Input.action_release("move_forward")
	Input.action_release("jump")
	print("  gap ", index + 1, "  clearance ", snappedf(peak, 0.1), "m  landed ", landed)
	_check(cleared and landed, "Jump failed at %s" % mesa.lip)
