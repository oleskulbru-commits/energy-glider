extends "res://scripts/world/verify_pillars.gd"

func _ride(c,edge: Vector2,dir: Vector2,label: String,manual: bool,speed := 29.0) -> void:
	var board: GliderPlayer = c.rider
	var start := edge-dir*9
	var y: float = c.height_at(start.x,start.y)
	var rim: float = c.height_at(edge.x-dir.x*0.1,edge.y-dir.y*0.1)
	_check(is_finite(y) and is_finite(rim),"Start on "+label)
	if not is_finite(y) or not is_finite(rim):
		return
	var yaw := atan2(dir.x,dir.y)
	board.teleport_to(Vector3(start.x,y+0.78,start.y),yaw)
	board.settle_grounded()
	board.velocity = Vector3(dir.x,0,dir.y)*speed
	c.rig.get_follow_camera().snap_follow_yaw(yaw)
	c.rig.snap_camera_now()
	Input.action_press("move_forward")
	var pressed := false
	var after := 0
	var air := true
	var min_y := INF
	var vy := 0.0
	var pipe := label in ["BANKED","BROKEN","STRAIGHT","CURVED"]
	var peak := -INF
	var climb_speed := 0.0
	for frame in 260:
		await physics_frame
		var pos := board.global_position
		# On diagonal runs the board travels farther down the pipe as the
		# wall steepens. Measure the actual rim plane, not distance travelled.
		var across := Vector2(0,signf(dir.y)) if label=="STRAIGHT" else dir
		var d := (Vector2(pos.x,pos.z)-edge).dot(across)
		if d<0 and board.is_grounded():
			climb_speed = maxf(climb_speed,board.velocity.length())
		if d>=-3.2 and manual and not pressed:
			Input.action_press("jump")
			pressed = true
		elif pressed:
			Input.action_release("jump")
		if d>=0:
			if after==0:
				vy = board.velocity.y
			after += 1
			air = air and board.is_gliding()
			min_y = minf(min_y,pos.y-rim)
			peak = maxf(peak,pos.y-rim)
			if after>=14 and (not pipe or board.velocity.y<=0):
				break
	Input.action_release("move_forward")
	Input.action_release("jump")
	print("Edge ",label," speed ",speed," manual ",manual," air ",air," y ",min_y," vy ",vy)
	_check(air and after>=14 and min_y> -1.5 and vy> -9,"Clear "+label)
	if pipe:
		print("Pipe peak ",peak," climb speed ",climb_speed)
		_check(climb_speed<maxf(speed,42.0)+3,"No added vertical speed on "+label)
		_check(peak>2 and peak<13 and board.velocity.y<=0,"Controlled flight on "+label)

func _test() -> void:
	var game := preload("res://scenes/game_world.tscn").instantiate()
	game.get_node("MarsAmbience").free()
	var terrain := game.get_node("TerrainManager") as TerrainManager
	var sand := terrain.sand_material
	terrain.set_script(TestTerrain)
	terrain.sand_material = sand
	terrain.world_seed = 42
	terrain.stream_chunks = false
	root.add_child(game)
	paused = true
	var c = game.get_node("FallenCauseway")
	while not c.director.startup_complete:
		await process_frame
	var board: GliderPlayer = c.rider
	board.set_piloted(true)
	board.freeze = false
	c.prepare_god_start(-1,2,c.Style.CROSSING)
	paused = false
	await physics_frame
	for p in c.spans:
		if not p.channel:
			continue
		var ch = p.channel
		var dir := Vector2.DOWN
		if ch.kind==ch.Kind.STRAIGHT:
			dir *= -signf(p.start.y)
		elif ch.kind==ch.Kind.BROKEN:
			dir *= ch.route.kept_side
		var rim: Vector2 = ch.route.point_at(0.5)+dir*ch.radius
		for manual in [false,true]:
			await _ride(c,rim,dir,ch.NAMES[ch.kind],manual,34)
		for speed in [18.0,44.0]:
			await _ride(c,rim,dir,ch.NAMES[ch.kind],false,speed)
		if ch.kind==ch.Kind.STRAIGHT:
			for manual in [false,true]:
				await _ride(c,rim,(dir+Vector2.LEFT*1.5).normalized(),"STRAIGHT",manual,34)
	for manual in [false,true]:
		# Rebuild the sinking platform before the second takeoff.
		paused = true
		c.prepare_god_start(0)
		paused = false
		await physics_frame
		var p = c.spans[0]
		await _ride(c,p.end,p.axis,"pillar",manual)
		var bowl = c.islands[0]
		await _ride(c,bowl.mouth+bowl.uphill*bowl.extent,bowl.uphill,"bowl",manual)
		var dish = c.bowls[0]
		await _ride(c,dish.mouth+Vector2.DOWN*dish.RADIUS,Vector2.DOWN,"split bowl",manual)
		for island in c.platforms:
			await _ride(c,island.center+island.outline[0],Vector2.RIGHT,"stone "+str(island.kind),manual)
	c._reset()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Causeway edges passed.")
	quit(int(failed))
