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
		await menu._start_at_tower(GodModeMenu.CAUSEWAY_START+20)
		var beam = course.rim_pillar
		var pipe = course.rim_pipe
		var joint = beam.crossing
		var center: Vector2 = beam.start+beam.axis*joint.center
		_check(course.level==2 and not beam.fallen and beam.shaft.visible,"Start before impact")
		_check(pipe.rise==0 and pipe==course.spans[course.plan.outer_lane*3+1],"Use continuous outer lane")
		if not center.is_finite():
			quit(1)
			return
		for side in [-1,1]:
			var z: float = joint.center+side*joint.seat
			var contact: Vector2 = beam.start+beam.axis*z
			_check(absf(pipe.channel.height(contact)-course.deck_y-joint._soffit(z))<0.01,"Rest on rim")
		paused = false
		Input.action_press("move_forward")
		var tipped := false
		var passed := false
		for tick in 600:
			await physics_frame
			var pos := board.global_position
			tipped = tipped or (beam.shaft.visible and beam.shaft.rotation.x>0.25)
			if absf(pos.x-center.x)<beam.radius:
				_check(beam.fallen and absf(pos.y-course.deck_y)<3,"Ride below settled pillar")
			if pos.x<center.x-25:
				passed = true
				break
		Input.action_release("move_forward")
		print("Rim tunnel ",passed," tipped ",tipped," landed ",beam.fallen)
		_check(tipped and passed and beam.fallen,"Approach and pass")
		var start: Vector2 = beam.end-beam.axis*40
		var axis: Vector2 = -beam.axis
		board.teleport_to(Vector3(start.x,joint.height(start,INF)+0.8,start.y),atan2(axis.x,axis.y))
		board.settle_grounded()
		Input.action_press("move_forward")
		var crossed := false
		var peak := -INF
		for tick in 600:
			await physics_frame
			var pos := board.global_position
			peak = maxf(peak,pos.y-course.deck_y)
			if (Vector2(pos.x,pos.z)-center).dot(axis)>35:
				crossed = absf(pos.y-joint.height(Vector2(pos.x,pos.z),INF))<3
				break
		Input.action_release("move_forward")
		print("Rim upper ",crossed," peak ",peak," expected ",joint.peak)
		_check(crossed and absf(peak-joint.peak)<3,"Ride across fracture")
	menu.queue_free()
	course._reset()
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Rim pillar passed.")
	quit(int(failed))
