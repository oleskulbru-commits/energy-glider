extends "res://scripts/world/verify_personalities.gd"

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
	var menu := preload("res://scenes/ui/god_mode_menu.tscn").instantiate() as GodModeMenu
	root.add_child(menu)
	const Planner := preload("res://scripts/world/causeway_plan.gd")
	const Style := Planner.Style
	var seeds := {}
	for n in 200:
		var auto := Planner.playtest(n,2)
		seeds[auto.outer_lane] = n
		var forced := Planner.playtest(n,2,-1,auto.personality)
		_check(auto.lines==forced.lines and auto.bridges==forced.bridges,"Repeat seeded selection")
	_check(seeds.size()==2,"Both mirrors")
	for seed_id in seeds.values():
		terrain.world_seed = seed_id
		for style in Planner.Style.size():
			await menu._start_at_tower(GodModeMenu.SECOND_PERSONALITY_START+style)
			var p = course.plan
			_check(course.level==2 and p.personality==style,"Selected level and style")
			var pos := board.global_position
			_check(absf(course.height_at(pos.x,pos.z,pos.y)-pos.y)<2,"Spawn on deck")
			_check(course.arches[-2].axis==Vector2.LEFT,"Westbound arch")
			_check(course.arches[-1].axis.x<0 and absf(course.arches[-1].axis.y)>0.1,"Diagonal arch")
			var pipes := 0
			for span in course.spans:
				if span.channel:
					pipes += 1
					_check(span.fallen and not span.crossing,"Clear pipe path")
			print("Stage II ",Planner.PERSONALITIES[style]," pipes ",pipes," arches ",course.arches.size()," stones ",course.platforms.size()," bowls ",course.islands.size())
			_check(pipes==[8,2,12,6,4,4][style],"Pipe selection")
			_check(course.arches.size()==[4,4,3,4,4,6][style],"Arch links")
			for arch in course.arches:
				for at in [arch.start-arch.axis*4,arch.start+arch.axis*(arch.length_m+4)]:
					_check(absf(course.height_at(at.x,at.y)-course.deck_y)<0.05,"Arch meets landing")
			for stone in course.platforms:
				for span in course.spans:
					var near := Geometry2D.get_closest_point_to_segment(stone.center,span.start,span.end)
					_check(stone.center.distance_to(near)>38+span.radius,"No island clipping")
				for other in course.platforms:
					_check(other==stone or stone.center.distance_to(other.center)>76,"Island separation")
			match style:
				Style.CROSSING:
					_check(course.rim_pipe!=null and course.overhead_pipe!=null,"Both impacts")
				Style.RACEWAY:
					_check(p.gaps.is_empty() and p.crossings.is_empty(),"Clear race")
				Style.ARCHIPELAGO,Style.SHATTERING:
					if style==Style.ARCHIPELAGO:
						_check(course.platforms.size()>=14 and p.gaps.size()==1,"Cross both channels")
					else:
						_check(course.platforms.size()>=7 and course.overhead_pipe!=null,"Fractured route")
					var at: Vector2 = course.spans[p.outer_lane*3].end+Vector2.LEFT*65
					var first = course.platforms[0]
					var dir := at.direction_to(first.center)
					await _jump(board,at,course.deck_y,dir,first)
					var lip: Vector2 = first.center+dir*24
					await _jump(board,lip,first.height(lip),dir,course.platforms[1])
				Style.PLAYGROUND:
					_check(course.islands.size()==4,"Two bowl pairs")
				Style.LABYRINTH:
					_check(course.platforms.size()>=7,"Alternate paths")
	menu.queue_free()
	course._reset()
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Stage II personalities passed.")
	quit(int(failed))
