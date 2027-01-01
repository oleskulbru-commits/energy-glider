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
	var narrow := 0
	var wide := 0
	for seed_id in 200:
		var layout := preload("res://scripts/world/causeway_plan.gd").playtest(seed_id,2)
		var spacing := absf(layout.lines[0].y)
		if spacing<405:
			narrow = seed_id
		if spacing>495:
			wide = seed_id
	for test in [6,7,0,1,2,3,4,5]:
		var i := int(test)%2+(2 if test>=6 else 0)
		terrain.world_seed = narrow if test<2 else wide
		await menu._start_at_tower(GodModeMenu.CAUSEWAY_START+(18 if i<2 else 20)+i)
		var arch = course.arches[i]
		var axis: Vector2 = arch.axis
		var center: Vector2 = arch.start+axis*arch.length_m*0.5
		# Approach both pieces from the middle lane before crossing back.
		var dir := Vector3(axis.x,0,axis.y)
		var far: Vector2 = arch.start+axis*arch.length_m
		var approach := Vector3(far.x,arch.grade+1,far.y)+dir*50
		var winds := 0
		for wind in arch.get_children():
			if not wind.is_in_group("causeway_wind"):
				continue
			winds += 1
			var at: Vector3 = wind.to_global(Vector3(-5,1,0))
			for tick in 40:
				wind.prepare_approach(approach,-dir*34,1.0/60)
			_check(wind.material_override.get_shader_parameter("reverse_blend")==1.0,"Reverse visuals before arrival")
			var reverse_at: Vector3 = wind.to_global(Vector3(-wind._length+5,1,0))
			var probe := reverse_at if wind._deck_route.reverse else at
			_check(wind.flow_at(probe,-dir)>0.99,"Return tailwind")
			wind.prepare_approach(probe,-dir*34,0.1)
			wind.prepare_approach(probe,dir*10,0.1)
			_check(wind.flow_at(probe,-dir)>0.99,"Steady during traversal")
			for tick in 40:
				wind.prepare_approach(board.global_position-dir*50,dir*34,1.0/60)
			_check(wind.material_override.get_shader_parameter("reverse_blend")==0.0 and wind.flow_at(probe,dir)>0.99,"Forward approach restores flow")
		_check(winds==2,"Both arch winds tested")
		_check(course.height_at(center.x,center.y)==-INF,"Open crown")
		_check(course.sand.contains_point(Vector3(center.x,0,center.y)),"Sand under gap")
		_check(Vector2(board.global_position.x,board.global_position.z).distance_to(arch.start-axis*10)<0.1,"Arch shortcut")
		var origin: Vector2 = arch.start
		if test in [4,5]:
			origin = far
			axis = -axis
			var spawn := origin-axis*10
			var yaw := atan2(axis.x,axis.y)
			board.teleport_to(Vector3(spawn.x,arch.grade+0.8,spawn.y),yaw)
			board.settle_grounded()
			course.rig.get_follow_camera().snap_follow_yaw(yaw)
			course.rig.snap_camera_now()
		paused = false
		Input.action_press("move_forward")
		var jumped := false
		var landed := false
		var progress := 0.0
		for tick in 1300:
			await physics_frame
			var pos := board.global_position
			progress = (Vector2(pos.x,pos.z)-origin).dot(axis)
			if test in [4,5] and progress>40 and progress<arch._run()-10:
				_check(board._wind.bonus>0,"Reverse ride gets a tailwind")
			if not jumped and progress>arch._run()-6:
				Input.action_press("jump")
				jumped = true
			elif jumped:
				Input.action_release("jump")
			if progress>arch.length_m*0.5 and board.is_grounded() and absf(pos.y-arch.height(Vector2(pos.x,pos.z)))<2:
				landed = true
			if progress>=arch.length_m+7:
				break
		Input.action_release("jump")
		Input.action_release("move_forward")
		print("Arch ",i," progress ",progress," length ",arch.length_m," landed ",landed," end ",board.global_position.y-course.deck_y)
		_check(landed and progress>=arch.length_m+7 and absf(board.global_position.y-course.deck_y)<3,"Reach opposite route")
		paused = true
	menu.queue_free()
	course._reset()
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Broken arches passed.")
	quit(int(failed))
