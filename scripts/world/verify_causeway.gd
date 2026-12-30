extends "res://scripts/world/verify_pillars.gd"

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
	_place(board,terrain,-10)
	c._physics_process(1)
	_check(c.spans.is_empty() and c.enemies.is_physics_processing(),"No Causeway at home")
	_check(c.boundaries==[5000.0,7000.0,9000.0,11500.0],"Game levels 5 through 7")
	_place(board,terrain,-c.entries[0]+2701)
	c._physics_process(1)
	_check(c.previews.is_empty(),"No early silhouette")
	_place(board,terrain,-c.entries[0]+2700)
	c._physics_process(2)
	var first = c.previews[0].spans[0]
	var upright: float = c.previews[0].top-first.radius
	_check(first.shaft.position.y<lerpf(first.rise_start,upright,0.01),"Still emerging after two seconds")
	c._physics_process(28)
	_check(is_equal_approx(first.shaft.position.y,lerpf(first.rise_start,upright,0.5)),"Halfway after thirty seconds")
	c._physics_process(30)
	_check(is_equal_approx(first.shaft.position.y,upright) and not first.fallen,"Upright after a minute")
	_check(c.enemies.is_physics_processing() and terrain.causeway==null and c.sand.ocean_extent.x==0,"Distant reveal has no gameplay effects")
	_place(board,terrain,-5020)
	c._physics_process(1)
	_check(c.spans[0]==first and c.previews.has(1),"Preserve shaft and raise next crossing")
	_check(c.spans.size()>=12 and not c.spans[0].fallen,"Reveal")
	c._physics_process(6)
	_check(c.spans[0].fallen and not c.spans[-1].fallen,"Stagger")
	c._physics_process(9)
	print("Grade ", c.deck_y)
	_check(c.dunes.size()==6+c.plan.recovery.size(),"All dunes")
	_check(c.sand.contains_point(Vector3(-6000,0,1050)) and not c.sand.contains_point(Vector3(-6000,0,1140)),"Wide ocean")
	var tunnels := get_nodes_in_group("wind_tunnels")
	_check(tunnels.size()==c.spans.size(),"One wind tunnel per pillar")
	for i in c.spans.size():
		var span = c.spans[i]
		var tunnel = span.wind
		var direction := Vector3(span.axis.x,0,span.axis.y)
		var side := direction.cross(Vector3.UP)
		var start := Vector3(span.start.x,c.deck_y,span.start.y)
		for t in [0.001,0.5,0.999]:
			var at: Vector3 = start+direction*span.length_m*t+Vector3.UP
			_check(tunnel.flow_at(at+side*(span.deck_radius-0.25),direction)>0.99 and tunnel.flow_at(at,-direction)<-0.99,"Wind along deck")
			_check(tunnel.flow_at(at+side*(span.deck_radius+0.25),direction)==0 and tunnel.flow_at(at-Vector3.UP*2,direction)==0,"No wind outside deck")
		_check(tunnel.flow_at(start-direction,direction)==0 and tunnel.flow_at(start+direction*(span.length_m+1),direction)==0,"Wind ends at gap")
	for i in c.plan.safe_count:
		var p = c.spans[i]
		for j in 100:
			var v: Vector2 = p.start.lerp(p.end,j/100.0)
			_check(c.height_at(v.x,v.y)==c.deck_y,"Deck")
			_check(not c.sand.contains_point(Vector3(v.x,c.deck_y,v.y)),"Safe")
		if c.plan.lines[i].z < c.plan.length_m-1:
			_check(p.end.distance_to(c.spans[i+1].start)<30,"Junction")
	for gap in c.plan.gaps:
		var v: Vector2 = c._world(gap.x,gap.y)
		_check(c.height_at(v.x,v.y)==-INF and c.sand.contains_point(Vector3(v.x,0,v.y)),"Gap")
	_place(board,terrain,-5800)
	c._physics_process(1)
	_check(not c.enemies.is_physics_processing(),"Quiet")
	for tier in [2,3]:
		var entry: float = c.entries[tier-1]
		_place(board,terrain,-c.boundaries[tier-1]-10)
		c._physics_process(0.1)
		_check(c.level==tier and c.sand.ocean_extent.x==0,"Switch after exit")
		_place(board,terrain,-entry+104)
		c._physics_process(0.1)
		_check(c.spans[0].fallen and c.spans[3].fallen and c.spans[6].fallen,"Entrances ready before climbing")
		_place(board,terrain,-entry-100)
		c._physics_process(0.1)
		_check(c.sand.ocean_growth==1.0,"Ocean formed")
		if tier==3:
			var section: float = c.plan.length_m/3
			_place(board,terrain,-entry-section+215)
			c._physics_process(0.1)
			_check(not c.spans[9].fallen and c.spans[9].fall_clock>0,"Second section tipping")
			_place(board,terrain,-entry-section+75)
			c._physics_process(0.1)
			_check(c.spans[9].fallen and c.spans[0].sinking>0,"Next landing and first descent")
	c._reset()
	_check(get_nodes_in_group("wind_tunnels").is_empty(),"Wind resets")
	var menu := preload("res://scenes/ui/god_mode_menu.tscn").instantiate() as GodModeMenu
	root.add_child(menu)
	for kind in [1,2,3,0]:
		await menu._start_at_tower(GodModeMenu.CAUSEWAY_START+1+kind)
		_check(c.plan.kind==kind,"Selected layout")
		for dune in c.dunes:
			var peak: Vector2 = dune.origin
			_check(terrain.sample_height(peak.x,peak.y)>c.deck_y,"Dune overlaps stone")
			var approach: Vector2 = peak+dune.outward*40
			_check(not c.sand.contains_point(Vector3(approach.x,terrain.sample_height(approach.x,approach.y),approach.y)),"Dune is safe")
		for point in c.plan.gaps:
			var v: Vector2 = c._world(point.x,point.y)
			_check(c.height_at(v.x,v.y)==-INF,"Clear gap")
		_check(get_nodes_in_group("causeway_wind").size()==c.spans.size(),"All tunnels ready")
	
	_check(board.global_position.x == 125-c.entry and board.global_position.z == 0,"God start facing center ramp")
	_check(c.dunes.size()==6+c.plan.recovery.size() and c.sand.ocean_growth==1.0 and c.director.has_collected_eon(),"Ready to cross")
	board.velocity = Vector3.ZERO
	paused = false
	await physics_frame
	await physics_frame
	for span in c.spans:
		for side in [-1.0,1.0]:
			var mid: Vector3 = span.to_global(Vector3(0,c.deck_y-12,span.length_m*0.5))
			var from: Vector3 = mid+span.global_basis.x*side*(span.radius+6)
			var ray := PhysicsRayQueryParameters3D.create(from,mid,16)
			var hit := board.get_world_3d().direct_space_state.intersect_ray(ray)
			_check(not hit.is_empty(),"Solid side below deck")
	for dune in c.dunes:
		var top := Vector3(dune.origin.x,c.deck_y+5,dune.origin.y)
		var ray := PhysicsRayQueryParameters3D.create(top,top-Vector3.UP*10,1)
		var hit := board.get_world_3d().direct_space_state.intersect_ray(ray)
		_check(not hit.is_empty() and absf(hit.position.y-terrain.sample_height(top.x,top.z))<0.05,"Dune collision matches crest")
	Input.action_press("move_forward")
	for frame in 1800:
		await physics_frame
		# The center entrance can turn diagonally as soon as the stone starts.
		if board.global_position.x < -c.entry-13:
			break
	Input.action_release("move_forward")
	print("Dune arrival ",board.global_position)
	_check(board.global_position.x < -c.entry-13 and board.global_position.y >= c.deck_y-0.3,"Ride onto deck")
	for point in c.plan.gaps:
		var gap: float = c.entry+point.x
		board.teleport_to(Vector3(-gap+85,c.deck_y+0.8,point.y),-PI/2)
		board.settle_grounded()
		board.velocity = Vector3.LEFT*25
		Input.action_press("move_forward")
		var jumped := false
		for frame in 550:
			await physics_frame
			if not jumped and board.global_position.x <= -gap+21:
				Input.action_press("jump")
				jumped = true
			elif jumped:
				Input.action_release("jump")
			if board.global_position.x < -gap-40:
				break
		Input.action_release("jump")
		Input.action_release("move_forward")
		print("After gap ",board.global_position)
		_check(board.global_position.x < -gap-40 and board.global_position.y >= c.deck_y-0.3,"Jump across")
	for tier in [2,3]:
		paused = true
		await menu._start_at_tower(GodModeMenu.CAUSEWAY_START+3+tier)
		_check(c.level==tier and board.global_position.x==125-c.entry,"God mode level start")
		_check(c.plan.gaps.size()==(4 if tier==2 else 9),"Higher level gaps")
		_check(c.spans[-1].fallen==(tier==2),"Late falls")
		paused = false
		for stage in tier:
			var launch = c.spans[stage*9+4]
			var start_x: float = launch.start.x-12
			c._physics_process(0.1)
			board.teleport_to(Vector3(start_x,c.deck_y+launch.rise*12/launch.length_m+0.8,0),-PI/2)
			board.settle_grounded()
			board.velocity = Vector3.LEFT*28
			Input.action_press("move_forward")
			var jumped := false
			for frame in 460:
				await physics_frame
				if not jumped and board.global_position.x<launch.end.x+7:
					Input.action_press("jump")
					jumped = true
				elif jumped:
					Input.action_release("jump")
				if board.global_position.x<launch.end.x-60:
					break
			Input.action_release("move_forward")
			Input.action_release("jump")
			print("Level ",tier," stage ",stage," after launch ",board.global_position," deck ",c.deck_y)
			_check(launch.fallen and board.global_position.x<launch.end.x-60 and board.global_position.y>c.deck_y-0.5,"Cross elevated jump")
		if tier==3:
			c._physics_process(10)
			_check(c.spans[0].sinking>=9 and c.spans[0].rubble.collision_layer==0,"Sunk behind player")
	_place(board,terrain,-11510)
	c._physics_process(0.1)
	_check(c.spans.is_empty() and c.enemies.is_physics_processing(),"No Causeway beyond tower 7")
	paused = true
	await menu._start_at_tower(GodModeMenu.CAUSEWAY_START+1)
	menu.queue_free()
	paused = false
	await physics_frame
	var stone = c.spans[-1]
	var target: Vector2 = stone.start.lerp(stone.end,0.62)
	var approach := target+Vector2(0,stone.radius+4)
	var start := Vector3(approach.x,terrain.sample_height(approach.x,approach.y)+0.8,approach.y)
	_check(c.sand.contains_point(start),"Side approach starts in quicksand")
	board.teleport_to(start,PI)
	board.settle_grounded()
	board.velocity = Vector3.FORWARD*22
	Input.action_press("move_forward")
	# Check closest approach, since the board can rebound off the stone.
	var closest := INF
	for frame in 90:
		await physics_frame
		var depth: float = c.deck_y-board.global_position.y
		var edge: float = lerpf(stone.deck_radius,stone.radius,clampf((depth-0.15)/(stone.radius-stone.deck_radius-0.15),0,1))
		closest = minf(closest,board.global_position.z-target.y-edge)
	Input.action_release("move_forward")
	print("Closest glider center to pillar side ",closest)
	_check(closest>=-0.1 and closest<2.5,"Solid stone stops glider in quicksand")
	for dune in c.dunes:
		if dune.outward.y==0 or absf(dune.origin.y-c.plan.shortcut)>0.1:
			continue
		var foot: Vector2 = dune.origin+dune.outward*94
		board.teleport_to(Vector3(foot.x,terrain.sample_height(foot.x,foot.y)+0.8,foot.y),PI if dune.outward.y>0 else 0.0)
		board.settle_grounded()
		Input.action_press("move_forward")
		var reached := false
		# An unboosted climb can be capped at 4 m/s for most of the 94 m.
		for frame in 1800:
			await physics_frame
			var pos := board.global_position
			if c.height_at(pos.x,pos.z)==c.deck_y and pos.y>=c.deck_y and board.is_grounded():
				reached = true
				break
		Input.action_release("move_forward")
		print("Recovery arrival ",board.global_position," from ",foot," toward ",dune.origin)
		_check(reached,"Ride over solid side via sand")
		break
	c._reset()
	_check(terrain.causeway==null and c.sand.ocean_extent==Vector2.ZERO and c.enemies.is_physics_processing(),"Reset")
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Causeway verification passed.")
	quit(1 if failed else 0)
