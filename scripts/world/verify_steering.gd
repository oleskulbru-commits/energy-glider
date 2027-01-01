extends "res://scripts/world/verify_pillars.gd"

func _test() -> void:
	var game := preload("res://scenes/game_world.tscn").instantiate()
	game.get_node("MarsAmbience").free()
	var terrain := game.get_node("TerrainManager") as TerrainManager
	var sand := terrain.sand_material
	terrain.set_script(TestTerrain)
	terrain.sand_material = sand
	terrain.stream_chunks = false
	root.add_child(game)
	paused = true
	var course = game.get_node("FallenCauseway")
	while not course.director.startup_complete:
		await process_frame
	var board: GliderPlayer = course.rider
	board.set_piloted(true)
	board.freeze = false
	terrain.world_seed = 42
	const Planner := preload("res://scripts/world/causeway_plan.gd")
	for tier in [1,2,3]:
		if OS.has_environment("STEERING_TIER") and tier!=int(OS.get_environment("STEERING_TIER")):
			continue
		for style in Planner.Style.size():
			var plan := Planner.playtest(terrain.world_seed,tier,-1,style)
			var entrances := 0
			for i in plan.lines.size():
				if plan.lines[i].x!=0:
					continue
				entrances += 1
				course.prepare_god_start(-1,tier,style)
				var span = course.spans[i]
				var at: Vector2 = span.start+span.axis*10
				var y: float = maxf(course.height_at(at.x,at.y),course.dune_height(at.x,at.y))
				board.teleport_to(Vector3(at.x,y+0.8,at.y),atan2(span.axis.x,span.axis.y))
				board.settle_grounded()
				board.velocity = Vector3(span.axis.x,0,span.axis.y)*34
				paused = false
				Input.action_press("move_forward")
				var progress := 0.0
				for tick in 3100:
					await physics_frame
					var pos := board.global_position
					progress = span.start.x-pos.x
					if progress>plan.length_m-40 or (board.is_grounded() and course.sand.contains_point(pos)):
						break
					if tick>100 and board.get_horizontal_speed()<5:
						break
				Input.action_release("move_forward")
				paused = true
				print("Forward ",tier," ",Planner.PERSONALITIES[style]," lane ",i," progress ",progress)
				_check(progress<plan.length_m-40,"Forward-only shortcut")
			_check(entrances==3,"Three entrances")
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	course._reset()
	paused = false
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Steering passed.")
	quit(int(failed))
