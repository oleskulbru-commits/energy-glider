extends "res://scripts/world/verify_pillars.gd"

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
	var seeds := {}
	for i in 100:
		var layout := preload("res://scripts/world/causeway_plan.gd").playtest(i,2)
		seeds[layout.outer_lane] = i
		if seeds.size()==2:
			break
	_check(seeds.size()==2,"Exercise both mirrored layouts")
	for seed_id in seeds.values():
		paused = true
		terrain.world_seed = seed_id
		await menu._start_at_tower(GodModeMenu.CAUSEWAY_START+21)
		var beam = course.overhead_pipe
		var pipe = course.lower_pillar
		var joint = beam.channel
		var center: Vector2 = beam.start.lerp(beam.end,0.5)
		_check(course.level==2 and not beam.fallen and beam.shaft.visible,"Start before impact")
		_check(pipe.rise==0 and absf(center.y-terrain.run_origin.y)>390,"Use continuous outer lane")
		if not center.is_finite():
			quit(1)
			return
		_check(joint.fragments.is_empty() and is_finite(joint.height(center)),"Intact before impact")
		paused = false
		Input.action_press("move_forward")
		var tipped := false
		var passed := false
		for tick in 600:
			await physics_frame
			var pos := board.global_position
			tipped = tipped or (beam.shaft.visible and beam.shaft.rotation.x>0.25)
			if absf(pos.x-center.x)<beam.radius:
				_check(beam.fallen and absf(pos.y-course.deck_y)<3,"Ride between fragments")
			if pos.x<center.x-25:
				passed = true
				break
		Input.action_release("move_forward")
		print("Overhead break ",passed," tipped ",tipped," landed ",beam.fallen)
		_check(tipped and passed and beam.fallen,"Approach and pass")
		_check(beam.wind!=null and course.dunes.back().owner_span==beam,"Impact creates wind and access dune")
		_check(joint.fragments.size()==2 and not beam.shaft.visible,"Two separate pieces")
		_check(not is_finite(joint.height(center)) and not joint.route.has_deck(0.5,0),"No pipe or wind in opening")
		var ray := PhysicsRayQueryParameters3D.create(Vector3(center.x,course.deck_y+1,center.y),Vector3(center.x,course.deck_y+70,center.y),16)
		_check(board.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"No ceiling")
		for side in [-1,1]:
			var v: Vector3 = joint._vertex(40,16,side)
			var foot: Vector3 = joint._bottom(v)
			_check(absf(foot.y)<0.01 and absf(foot.z-beam.length_m/2-side*pipe.deck_radius)<0.01,"Bear on edge")
		var start: Vector2 = beam.end+beam.axis*45
		var axis: Vector2 = -beam.axis
		board.teleport_to(Vector3(start.x,course.dune_height(start.x,start.y)+0.8,start.y),atan2(axis.x,axis.y))
		board.settle_grounded()
		Input.action_press("move_forward")
		var crossed := false
		var peak := -INF
		for tick in 600:
			await physics_frame
			var pos := board.global_position
			peak = maxf(peak,pos.y-course.deck_y)
			if (Vector2(pos.x,pos.z)-center).dot(axis)>-pipe.deck_radius-6:
				crossed = absf(pos.y-joint.height(Vector2(pos.x,pos.z)))<3
				break
		Input.action_release("move_forward")
		print("Overhead upper ",crossed," peak ",peak," expected ",joint.THICKNESS)
		_check(crossed and absf(peak-joint.THICKNESS)<3,"Climb broken channel")
	menu.queue_free()
	course._reset()
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Overhead pipe passed.")
	quit(int(failed))
