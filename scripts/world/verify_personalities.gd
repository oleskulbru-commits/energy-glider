extends "res://scripts/world/verify_pillars.gd"

func _jump(board: GliderPlayer,at: Vector2,y: float,axis: Vector2,target) -> void:
	board.teleport_to(Vector3(at.x,y+0.8,at.y),atan2(axis.x,axis.y))
	board.settle_grounded()
	paused = false
	for tick in 10:
		await physics_frame
	board.velocity = Vector3(axis.x,0,axis.y)*32
	Input.action_press("move_forward")
	Input.action_press("jump")
	var flew := false
	for tick in 300:
		await physics_frame
		if tick==3:
			Input.action_release("jump")
		if not board.is_grounded():
			flew = true
		elif flew:
			break
	Input.action_release("jump")
	Input.action_release("move_forward")
	paused = true
	var pos := board.global_position
	var h: float = target.height(Vector2(pos.x,pos.z))
	print("Transfer ",at," to ",pos," target ",target.center," axis ",axis," landing height ",h)
	_check(flew and board.is_grounded() and absf(h-pos.y)<3,"Land on next island")

func _test() -> void:
	var game := preload("res://scenes/game_world.tscn").instantiate()
	game.get_node("MarsAmbience").free()
	var terrain := game.get_node("TerrainManager") as TerrainManager
	terrain.stream_chunks = false
	root.add_child(game)
	paused = true
	var course = game.get_node("FallenCauseway")
	while not course.director.startup_complete:
		await process_frame
	var board: GliderPlayer = course.rider
	board.set_piloted(true)
	board.freeze = false
	var menu := preload("res://scenes/ui/god_mode_menu.tscn").instantiate() as GodModeMenu
	root.add_child(menu)
	const Planner := preload("res://scripts/world/causeway_plan.gd")
	const Style := Planner.Style
	for style in Planner.Style.size():
		terrain.world_seed = 42
		await menu._start_at_tower(GodModeMenu.PERSONALITY_START+style)
		var p = course.plan
		print("Style ",Planner.PERSONALITIES[style]," crossings ",p.crossings.size()," transfers ",p.gaps.size()," bowls ",course.islands.size()," stones ",course.platforms.size())
		_check(course.level==1 and p.personality==style,"Load selected personality")
		var pos := board.global_position
		_check(absf(course.height_at(pos.x,pos.z)-course.deck_y)<0.1,"Start on entrance")
		for stone in course.platforms:
			for span in course.spans:
				var foot := Geometry2D.get_closest_point_to_segment(stone.center,span.start,span.end)
				_check(stone.center.distance_to(foot)>=span.radius+38 or (foot==span.start or foot==span.end) and stone.center.distance_to(foot)>=38,"Clear pillar")
			for other in course.platforms:
				_check(other==stone or other.center.distance_to(stone.center)>=76,"Clear island")
			for bowl in course.islands:
				_check(bowl.mouth.distance_to(stone.center)>bowl.extent+38,"Clear bowl")
		match style:
			Style.CROSSING:
				_check(p.crossings.size()>=2 and p.uninterrupted,"Intersections")
			Style.RACEWAY:
				_check(p.gaps.is_empty() and p.crossings.is_empty() and course.bowls.is_empty(),"Fast route")
				for i in range(p.safe_count,p.lines.size()):
					var stone = course.spans[i]
					for j in 21:
						var point: Vector2 = stone.start.lerp(stone.end,j/20.0)
						_check(is_finite(course.height_at(point.x,point.y)),"Continuous race line")
					if absf(stone.end.y-terrain.run_origin.y)>60:
						_check(not is_finite(course.height_at(stone.end.x,terrain.run_origin.y)),"Must steer through apex")
			Style.ARCHIPELAGO,Style.SHATTERING:
				_check(course.platforms.size()>=3 and p.island_chain,"Island transfers")
				for i in 3:
					_check(course.platforms[i].kind==(0 if style==Style.ARCHIPELAGO else 2),"Landing style")
				var launch = course.spans[0]
				await _jump(board,launch.end-launch.axis*22,course.deck_y,launch.axis,course.platforms[0])
				var first = course.platforms[0]
				var at: Vector2 = first.center+launch.axis*24
				await _jump(board,at,first.height(at),launch.axis,course.platforms[1])
			Style.PLAYGROUND:
				_check(course.islands.size()>=11 and course.islands[0].link==0,"Bowl transfers")
			Style.LABYRINTH:
				_check(p.connector_target>=0 and course.platforms.size()>=10,"Lateral routes")
	menu.queue_free()
	course._reset()
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Personalities passed.")
	quit(int(failed))
