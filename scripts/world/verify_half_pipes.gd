extends "res://scripts/world/verify_pillars.gd"

const Channel := preload("res://scripts/world/causeway_half_pipe.gd")

func _test() -> void:
	var game := preload("res://scenes/game_world.tscn").instantiate()
	game.get_node("MarsAmbience").free()
	var terrain := game.get_node("TerrainManager") as TerrainManager
	terrain.stream_chunks = false
	root.add_child(game)
	paused = true
	var c = game.get_node("FallenCauseway")
	while not c.director.startup_complete:
		await process_frame
	var board: GliderPlayer = c.rider
	board.set_piloted(true)
	board.freeze = false
	var menu := preload("res://scenes/ui/god_mode_menu.tscn").instantiate() as GodModeMenu
	root.add_child(menu)
	for choice in 8:
		await menu._start_at_tower(GodModeMenu.CAUSEWAY_START+10+choice)
		var count := 0
		var pipe: Channel
		var wind
		for i in c.spans.size():
			var p = c.spans[i]
			if not p.channel:
				continue
			count += 1
			if i/9==choice/4 and p.channel.kind==choice%4:
				pipe = p.channel
				wind = p.wind
		_check(count==8 and pipe!=null,"Two sets of half pipes")
		var spawn := pipe.route.point_at(0.06)
		_check(Vector2(board.global_position.x,board.global_position.z).distance_to(spawn)<0.1,"Correct God Mode spawn")
		var mid := pipe.route.point_at(0.5)
		var dir := Vector3(pipe.axis.x,0,pipe.axis.y)
		for side in [-1,1]:
			var wall: Vector2 = mid+pipe.axis.orthogonal()*side*pipe.radius*0.75
			var y := pipe.height(wall)
			if pipe.kind==pipe.Kind.BROKEN and side!=pipe.route.kept_side:
				_check(y==-INF and c.height_at(wall.x,wall.y)==-INF,"Entire wall missing")
				_check(wind.flow_at(Vector3(wall.x,pipe.grade+20,wall.y),dir)==0,"No wind over missing half")
				continue
			_check(y>pipe.grade+4 and is_equal_approx(y,c.height_at(wall.x,wall.y)),"Raised riding wall")
			_check(wind.flow_at(Vector3(wall.x,y+1,wall.y),dir)>0.9,"Wind follows bank")
		if pipe.kind==pipe.Kind.BROKEN:
			_check(pipe.route.kept_side==(1 if choice<4 else -1),"Opposite sides retained")
			for row in range(pipe.FIRST+1,pipe.LAST):
				for scale in [-0.98,-0.5,0.0,0.55,0.98]:
					var x: float = scale*pipe.route.kept_side*pipe.radius
					var t := float(row)/pipe.ROWS
					var z := pipe.length_m*t+lerpf(pipe.cuts.x,pipe.cuts.y,t)*x
					var sample := pipe.start+pipe.axis*z+pipe.axis.orthogonal()*x
					_check(is_finite(c.height_at(sample.x,sample.y))==(scale>0),"Only one side supports riders")
					_check(pipe.route.has_deck(z/pipe.length_m,x)==(scale>0),"Wind matches surviving stone")
			for t in [0.12,0.87]:
				for side in [-1,1]:
					_check(is_finite(pipe.height(pipe.route.point_at(t)+pipe.axis.orthogonal()*side*10)),"Full entry and exit")
			_check(c.height_at(mid.x,mid.y)==-INF,"Open floor")
			board.teleport_to(Vector3(mid.x,terrain.natural_height(mid.x,mid.y)+0.8,mid.y),-PI/2)
			board.settle_grounded()
			c._check_channel_retry(2.6)
			_check(absf(board.global_position.x-spawn.x)<0.1,"Retry after falling in")
		var offset := pipe.route.bend*0.5 if pipe.kind==pipe.Kind.CURVED else (14.0 if choice<4 else -14.0)
		var at := pipe.start+pipe.axis*12+pipe.axis.orthogonal()*offset
		board.teleport_to(Vector3(at.x,maxf(pipe.height(at),terrain.sample_height(at.x,at.y))+0.8,at.y),atan2(pipe.axis.x,pipe.axis.y))
		board.settle_grounded()
		board.velocity = dir*32
		paused = false
		Input.action_press("move_forward")
		var progress := 0.0
		var lowest := INF
		var worst := 0.0
		for tick in 850:
			await physics_frame
			var pos := board.global_position
			var point := Vector2(pos.x,pos.z)
			progress = (point-pipe.start).dot(pipe.axis)/pipe.length_m
			if progress>=0.94:
				break
			if progress>0.18 and progress<0.82:
				lowest = minf(lowest,board.get_horizontal_speed())
				worst = maxf(worst,absf(pos.y-pipe.height(point)-0.75))
		Input.action_release("move_forward")
		paused = true
		print("Channel ",choice," progress ",progress," min speed ",lowest," hover error ",worst)
		_check(progress>=0.94 and lowest>28 and worst<2,"Maintain speed and support on channel "+str(choice))
	menu.queue_free()
	c._reset()
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Half pipes passed.")
	quit(int(failed))
