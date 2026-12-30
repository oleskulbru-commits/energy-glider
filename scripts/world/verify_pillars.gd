extends SceneTree

const Pillars := preload("res://scripts/world/falling_pillars.gd")
var failed := false

class TestTerrain extends TerrainManager:
	var flat := false

	func sample_height(x: float, z: float) -> float:
		return 0.0 if flat else super.sample_height(x,z)

	func sample_normal(x: float, z: float, epsilon := 1.5) -> Vector3:
		return Vector3.UP if flat else super.sample_normal(x,z,epsilon)

	func ensure_loaded_at(_pos: Vector3) -> void:
		pass

	func _apply_session_seed() -> void:
		pass


func _init() -> void:
	call_deferred("_test")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _test() -> void:
	var game := preload("res://scenes/game_world.tscn").instantiate()
	game.get_node("FallingPillars").enabled = true
	game.get_node("MarsAmbience").free()
	var terrain := game.get_node("TerrainManager") as TerrainManager
	var sand := terrain.sand_material
	terrain.set_script(TestTerrain)
	terrain.sand_material = sand
	terrain.stream_chunks = false
	terrain.world_seed = 42
	root.add_child(game)
	paused = true
	var pillars := game.get_node("FallingPillars") as Pillars
	while not pillars.director.startup_complete:
		await process_frame
	var board := pillars.rider
	board.set_piloted(true)
	board.freeze = false
	for maze in ["ShiftingLabyrinth","ShiftingLabyrinth2","ShiftingLabyrinth3"]:
		_check(not game.get_node(maze).is_physics_processing(), "Maze inactive")
	_place(board,terrain,-8)
	pillars._physics_process(0.1)
	_check(pillars.across != null and not pillars.along, "Crossing pillar first")
	var crossing := Pillars.CROSSING_WEST
	_check(is_equal_approx(board.global_position.x-pillars.across.position.x,2700.0),"Reveal 2.7 km ahead")
	_check(pillars.across.shaft.material_overlay != null,"Distant silhouette")
	pillars._physics_process(29.9)
	var upright := pillars.across.top-pillars.across.radius
	_check(is_equal_approx(pillars.across.shaft.position.y,lerpf(pillars.across.rise_start,upright,0.5)), "Half raised at thirty seconds")
	pillars._physics_process(30.0)
	_check(is_equal_approx(pillars.across.shaft.position.y,upright),"Full height at one minute")
	_check(not pillars.across.cascade.emitting and not pillars.across.rumble.playing,"No distant debris or close rumble")
	_check(is_zero_approx(pillars.across.angle),"Upright at end of rise")
	var foot := pillars.across.footing
	_check(foot.position.y <= -99.9 and foot.position.y+foot.get_aabb().end.y > pillars.across.shaft.position.y,
		"Footing overlaps the upright shaft and extends below the horizon dunes")
	_place(board,terrain,-crossing+201)
	pillars._physics_process(30.0)
	_check(is_zero_approx(pillars.across.angle),"Wait upright outside 200 m")
	_check(pillars.across.rumble.playing and pillars.across.cascade.emitting,"Rumble and sand start together on approach")
	_place(board,terrain,-crossing+200)
	pillars._physics_process(1.0)
	_check(pillars.across.angle > 0 and pillars.across.angle < 0.1,"Gradual tip at 200 m")
	var second := pillars.second
	_check(second.position.z > terrain.run_origin.y and is_inf(second.deadline),"Left pillar waits for its own trigger")
	var stagger := Pillars.SECOND_OFFSET/GliderPhysics.flat_max_speed(true)
	_place(board,terrain,-crossing+201-Pillars.SECOND_OFFSET)
	pillars._physics_process(stagger-1.0)
	_check(is_inf(second.deadline),"Second still upright at 201 m")
	_place(board,terrain,-crossing+200-Pillars.SECOND_OFFSET)
	pillars._physics_process(0.1)
	_check(second.shaft.rotation.x < 0 and second.angle < pillars.across.angle,"Opposing overlapping falls")
	var travel := 223.0/GliderPhysics.flat_max_speed(true)
	_place(board,terrain,-crossing-23)
	pillars._physics_process(travel-stagger-0.1)
	_check(not pillars.across.fallen,"Boost can clear the far edge")
	_place(board,terrain,-crossing-30)
	pillars._physics_process(7.0-travel+0.01)
	_check(pillars.across.fallen, "First impact")
	_check(not pillars.across.rumble.playing and not pillars.across.cascade.emitting,"Impact ends approach effects")
	var pool := pillars.sand
	var center := Vector3(-crossing,0,0)
	var shore := center + Vector3.RIGHT * 50
	_check(not pool.contains_point(center), "No pool before expansion")
	var obstacle := pillars.across
	_check(obstacle.length_m == 528 and obstacle.radius == 22, "Wider obstacle")
	_check(obstacle.wave_radius == 0 and not obstacle.sound.playing, "Impact precedes sound")
	pillars._physics_process(0.06)
	_check(obstacle.wave_radius > 0, "Boom still travelling at 30 m")
	pillars._physics_process(0.04)
	_check(obstacle.wave_radius < 0 and obstacle.sound.stream == Pillars.CRASH, "Nearby boom arrives")
	pillars._physics_process(1.4)
	_check(pool.contains_point(center+Vector3.RIGHT*26) and not pool.contains_point(shore), "Pool spreads from the stone")
	pillars._physics_process(1.5)
	_check(second.fallen and pool.contains_point(shore),"Second impact preserves first shoreline")
	pillars._physics_process(Pillars.POOL_SPREAD_SEC)
	_check(pool.contains_point(shore) and second.fallen and pool.contains_point(center+Vector3.LEFT*Pillars.SECOND_OFFSET), "Both impact pools remain active")
	_check(pool.site_at(Vector2(-crossing,0)) == null, "Pool has no vortex")
	_check(board._quicksand_limit(shore,Vector3.LEFT*25,1.0) == 4.0, "Standard quicksand drag")
	_check(board._quicksand_limit(shore,Vector3.LEFT*25,6.0) == 2.0, "Sustained quicksand drag")
	pillars._reset()
	_check(not pool.contains_point(shore), "Reset clears pillar sand")
	_place(board,terrain,-10)
	board.velocity = Vector3.LEFT*4
	pillars._physics_process(Pillars.RISE)
	_place(board,terrain,-crossing+200)
	pillars._physics_process(0.1)
	_place(board,terrain,-10)
	pillars._physics_process(6.91)
	_check(pillars.across.fallen, "Slowing down does not extend the deadline")
	pillars._physics_process(0.8)
	_check(pillars.across.wave_radius > 0, "Distant boom still travelling")
	_place(board,terrain,-crossing+250)
	pillars._physics_process(0.01)
	_check(pillars.across.wave_radius < 0, "Rider meets incoming sound")
	_place(board,terrain,-Pillars.RAMP_WEST+97)
	pillars._physics_process(0.1)
	_check(pillars.along == null and terrain.bastions.is_empty(),"No rideable pillar by default")
	# Exercise the archived ramp only when explicitly enabled.
	pillars.rideable_enabled = true
	pillars._physics_process(0.1)
	pillars._advance(pillars.along,9.5)
	_check(pillars.along.fallen and not pillars.along.caught, "Missed ramp")
	_check(pillars.along.length_m == 224 and pillars.along.radius == 13 and pillars.along.sound.stream == Pillars.CRASH, "Forward pillar unchanged")
	game.process_mode = Node.PROCESS_MODE_DISABLED
	pillars.process_mode = Node.PROCESS_MODE_ALWAYS
	pillars.set_physics_process(false)
	paused = false
	await physics_frame
	await physics_frame
	for z in [-250,250,275]:
		var point := Vector3(-crossing,terrain.sample_height(-crossing,z)+2,z)
		var ray := PhysicsRayQueryParameters3D.create(point+Vector3.RIGHT*50,point,16)
		var hit := board.get_world_3d().direct_space_state.intersect_ray(ray)
		_check(hit.is_empty() == (z == 275), "Longer obstacle boundaries")
		if not hit.is_empty():
			_check(absf(hit.position.x+crossing-21)<0.1, "Thicker collision")
	for west in [crossing,Pillars.RAMP_WEST+20]:
		var point := Vector3(-west,terrain.sample_height(-west,0)+2,0)
		var ray := PhysicsRayQueryParameters3D.create(point+Vector3.RIGHT*40,point,16)
		_check(not board.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"Landed obstacle %d" % west)
	var barrier := pillars.across
	var start_y := barrier.shaft.position.y
	pillars._physics_process(5.0-barrier.elapsed)
	_check(barrier.shaft.position.y == start_y and barrier.rubble.collision_layer == 16,"Solid for five seconds")
	_check(barrier.sink_spray.size() == 2 and pillars.along.sink_spray.is_empty(),"Spray on obstacle only")
	for spray in barrier.sink_spray:
		_check(not spray.emitting and spray.emission_points[0].z == 0 and spray.emission_points[-1].z == barrier.length_m,"Full-length spray waits for sinking")
	pillars._physics_process(7.5)
	_check(is_equal_approx(barrier.shaft.position.y, start_y-barrier.sink_depth*0.5),"Halfway through 15-second descent")
	_check(barrier.shaft.position.y < start_y and is_equal_approx(barrier.rubble.position.y,barrier.shaft.position.y-start_y),"Collision sinks with stone")
	for spray in barrier.sink_spray:
		_check(spray.emitting,"Sand along both edges during sinking")
	pillars._physics_process(7.5)
	await physics_frame
	_check(not barrier.shaft.visible and barrier.rubble.collision_layer == 0,"Obstacle submerged")
	_check(not barrier.footing.visible,"Footing disappears with the submerged pillar")
	for spray in barrier.sink_spray:
		_check(not spray.emitting,"Spray stops after sinking")
	_check(pillars.along.shaft.visible and pillars.along.rubble.collision_layer == 16,"Forward pillar stays")
	pillars._reset()
	_check(terrain.bastions.is_empty(),"Cleared collision and deck")
	_place(board,terrain,-Pillars.RAMP_WEST+97)
	pillars._physics_process(4.0)
	var p := pillars.along
	_place(board,terrain,-Pillars.RAMP_WEST+90)
	board.process_mode = Node.PROCESS_MODE_ALWAYS
	board._input.set_locomotion_enabled(true)
	Input.action_press("move_forward")
	pillars.set_physics_process(true)
	var rode := false
	for frame in 1500:
		await physics_frame
		if board.global_position.x < -Pillars.RAMP_WEST-90 and board.global_position.y >= p.top-0.1:
			rode = true
		if board.global_position.x < -Pillars.RAMP_WEST-230:
			break
	Input.action_release("move_forward")
	_check(p.caught and rode and board.global_position.x < -Pillars.RAMP_WEST-225,"Ride over forward pillar %s, top %s" % [board.global_position,p.top])
	pillars._reset()
	pillars.rideable_enabled = false
	terrain.set("flat",true)
	_place(board,terrain,-crossing+450)
	pillars._physics_process(Pillars.RISE)
	board.velocity = Vector3.ZERO
	Input.action_press("move_forward")
	for frame in 1800:
		await physics_frame
		if pillars.across and pillars.across.fallen:
			break
	Input.action_release("move_forward")
	_check(pillars.across != null and pillars.across.fallen and board.global_position.x > -crossing,
		"Unboosted flat run should miss the crossing at %s" % board.global_position.x)
	pillars._clear()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Pillar verification passed.")
	quit(int(failed))


func _place(board: GliderPlayer, terrain: TerrainManager, x: float) -> void:
	board.teleport_to(Vector3(x,terrain.sample_height(x,0)+0.8,0),-PI/2)
	board.settle_grounded()
	board.velocity = Vector3.LEFT*25
