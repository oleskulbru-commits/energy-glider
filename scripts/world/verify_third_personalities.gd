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
		var auto := Planner.playtest(n,3)
		seeds[auto.outer_lane] = n
		var forced := Planner.playtest(n,3,-1,auto.personality)
		_check(auto.lines==forced.lines and auto.bridges==forced.bridges,"Repeat seeded selection")
	_check(seeds.size()==2,"Both mirrors")
	for seed_id in seeds.values():
		terrain.world_seed = seed_id
		for style in Planner.Style.size():
			await menu._start_at_tower(GodModeMenu.THIRD_PERSONALITY_START+style)
			var p = course.plan
			_check(course.level==3 and p.personality==style,"Selected level and style")
			var pos := board.global_position
			_check(absf(course.height_at(pos.x,pos.z,pos.y)-pos.y)<2,"Spawn on deck")
			var stage: float = p.length_m/3
			var outer: int = p.outer_lane*3
			var first = course.spans[outer]
			var launch = course.spans[outer+1]
			_check(first.fallen and not course.spans[9].fallen and not course.spans[18].fallen,"Three staggered stages")
			_check(course.arches[-2].axis==Vector2.LEFT,"Westbound arch")
			_check(course.arches[-1].axis.x<0 and absf(course.arches[-1].axis.y)>0.1,"Diagonal arch")
			var pipes := 0
			for span in course.spans:
				if span.channel:
					pipes += 1
					_check(not span.crossing,"Independent pipe")
			_check(pipes==[12,3,18,9,6,6][style],"Pipe routing")
			_check(course.arches.size()==[5,5,3,5,5,8][style],"Arch routing")
			print("Stage III ",Planner.PERSONALITIES[style]," pipes ",pipes," gaps ",p.gaps.size()," islands ",course.platforms.size())
			if style==Style.PLAYGROUND:
				_check(course.islands.size()==6,"Three bowl pairs")
			_place(board,terrain,first.end.x-p.collapse_distance+4)
			course._physics_process(0.1)
			_check(first.sinking<0,"Wait until rider clears span")
			if style in [Style.ARCHIPELAGO,Style.LABYRINTH,Style.SHATTERING]:
				var moving = null
				for platform in launch.links:
					if platform.kind==course.StoneIsland.Kind.SINKING:
						moving = platform
						break
				_check(moving!=null,"Sinking island in first chain")
				var at: Vector2 = moving.center
				board.teleport_to(Vector3(at.x,moving.grade+0.8,at.y),-PI/2)
				board.settle_grounded()
				course._physics_process(0.7)
				_check(moving.elapsed>0 and moving.position.y<moving.grade,"Touch triggers sinking")
				if style==Style.ARCHIPELAGO:
					var next = launch.links[1]
					var axis := at.direction_to(next.center)
					await _jump(board,at+axis*24,moving.position.y,axis,next)
			_place(board,terrain,first.end.x-p.collapse_distance-4)
			course._physics_process(1)
			_check(first.sinking>0 and launch.sinking<0,"Collapse behind rider")
			if first.channel:
				# Sample before the missing side on a broken half pipe.
				var mid: Vector2 = first.channel.route.point_at(0.2)
				_check(absf(course.height_at(mid.x,mid.y)-course.deck_y-first.position.y)<0.01,"Moving pipe height")
			var arch = course.arches[0]
			_place(board,terrain,-course.entry-stage-90)
			course._physics_process(1)
			_check(course.spans[9].fallen and arch.position.y<arch.grade,"Next stage settled and arch descending")
			course._physics_process(9)
			_check(not first.visible and first.rubble.collision_layer==0 and arch not in course.arches,"Old route cleared")
			for dune in course.dunes:
				_check(dune.owner_span.sinking<0,"No stranded recovery dunes")
			_place(board,terrain,-course.entry-2*stage+75)
			course._physics_process(0.1)
			_check(course.spans[18].fallen,"Final approach lands")
			_place(board,terrain,-course.entry-p.length_m+38)
			course._physics_process(0.1)
			course._physics_process(10)
			_check(course.spans[26].fallen and course.spans[26].sinking<0,"Exit stays rideable")
			for i in [20,23,26]:
				var has_recovery := false
				for dune in course.dunes:
					if dune.owner_span==course.spans[i] and dune.outward.y!=0:
						has_recovery = true
				_check(has_recovery,"Final landing retains recovery")
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	menu.queue_free()
	course._reset()
	paused = false
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Stage III personalities passed.")
	quit(int(failed))
