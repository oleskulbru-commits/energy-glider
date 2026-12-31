extends "res://scripts/world/verify_pillars.gd"

func _test() -> void:
	var game := preload("res://scenes/game_world.tscn").instantiate()
	game.get_node("MarsAmbience").free()
	var terrain := game.get_node("TerrainManager") as TerrainManager
	terrain.stream_chunks = false
	root.add_child(game)
	var course = game.get_node("FallenCauseway")
	while not course.director.startup_complete:
		await process_frame
	var board: GliderPlayer = course.rider
	board.set_piloted(true)
	board.freeze = false
	terrain.world_seed = int(OS.get_environment("CAUSEWAY_TEST_SEED")) if OS.has_environment("CAUSEWAY_TEST_SEED") else 42
	course.prepare_pipe_start(0)
	paused = false
	await physics_frame
	await physics_frame
	_check(course.pipes.size()==12,"Two sets with catch ramps")
	for ramp in course.pipes:
		if ramp.receiving:
			continue
		var spawn: Vector2 = ramp.toe+ramp.axis*4
		var yaw := atan2(ramp.axis.x,ramp.axis.y)
		board.teleport_to(Vector3(spawn.x,ramp.grade+0.8,spawn.y),yaw)
		board.settle_grounded()
		course.rig.get_follow_camera().snap_follow_yaw(yaw)
		course.rig.snap_camera_now()
		Input.action_press("move_forward")
		var air := false
		var landed := false
		var peak := 0.0
		for tick in 1100:
			await physics_frame
			var pos := board.global_position
			if air and tick%60==0 and ramp.kind in [1,2]:
				print("trace ",tick," ",pos," ",board.velocity," target_y ",ramp.target_y," deck ",course.height_at(pos.x,pos.z))
			peak = maxf(peak,pos.y-ramp.grade)
			if not board.is_grounded() and not air:
				air = true
				print("Pipe launch ",ramp.kind," at ",pos," velocity ",board.velocity," target ",ramp.target," drag ",board._flight_damping)
			if air and board.is_grounded():
				var miss := Vector2(pos.x,pos.z).distance_to(ramp.target)
				print("Pipe landing ",pos," miss ",miss," peak ",peak)
				landed = miss<32 and is_finite(course.height_at(pos.x,pos.z)) and not course.sand.contains_point(pos)
				break
		Input.action_release("move_forward")
		if not air:
			print("Pipe stalled ",board.global_position," spawn ",spawn," velocity ",board.velocity)
		_check(landed,"Land "+ramp.NAMES[ramp.kind])
	course._reset()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Quarter pipes passed.")
	quit(int(failed))
