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
	for seed_id in 100:
		var layout := preload("res://scripts/world/causeway_plan.gd").playtest(seed_id,2)
		if layout.personality==course.Style.CROSSING and layout.bridges[12] and not layout.bridges[3]:
			terrain.world_seed = seed_id
			break
	board.set_piloted(true)
	board.freeze = false
	_place(board,terrain,-7010)
	course._physics_process(0.1)
	for frame in 145:
		course._physics_process(0.1)
		for i in [3,12]:
			if not course.spans[i].crossing.parts.is_empty():
				_check(course.spans[course.plan.crossings[i]].fallen,"Intact stone lands before break")
	_check(course.spans[3].fallen and course.spans[12].fallen,"Animated fractures finish")
	course.prepare_god_start(-1,2)
	paused = false
	await physics_frame
	await physics_frame
	_check(course.plan.crossings.size()==2,"Two crossings")
	_check(course.plan.bridges[12],"Sloped crossing after flat approach")
	for i in [3,12]:
		var broken = course.spans[i]
		var lower = course.spans[course.plan.crossings[i]]
		var joint = broken.crossing
		var center: Vector2 = broken.start+broken.axis*joint.center
		_check(joint.parts.size()==2 and not broken.shaft.visible,"Split stone")
		_check(joint.winds.size()==2 and lower.wind!=null,"Separate winds")
		for half in 2:
			var wind = joint.winds[half]
			var travel := Vector3(broken.axis.x,0,broken.axis.y)
			var pos: Vector3 = wind.global_position+travel*10+Vector3.UP
			pos.y = course.height_at(pos.x,pos.z)+1
			_check(wind.flow_at(pos,travel)>0.99,"Working tailwind on fragment")
		var lower_dir := Vector3(lower.axis.x,0,lower.axis.y)
		_check(lower.wind.flow_at(Vector3(center.x,course.deck_y+1,center.y),lower_dir)>0.99,"Intact wind at crossing")
		if joint.bridge:
			var approach: Vector2 = broken.start-broken.axis*8
			var dir := Vector3(broken.axis.x,0,broken.axis.y)
			_check(is_equal_approx(course.height_at(approach.x,approach.y),course.deck_y),"Flat approach")
			board.teleport_to(Vector3(approach.x,course.deck_y+0.8,approach.y),atan2(dir.x,dir.z))
			board.settle_grounded()
			board.velocity = dir*35
			course.rig.get_follow_camera().snap_follow_yaw(atan2(dir.x,dir.z))
			course.rig.snap_camera_now()
			Input.action_press("move_forward")
			var entry := 0.0
			var slowest := INF
			var distance := -8.0
			var drift := 0.0
			var sideways := 0.0
			var max_clearance := 0.0
			for tick in 1500:
				await physics_frame
				var here := board.global_position
				distance = (Vector2(here.x,here.z)-broken.start).dot(broken.axis)
				var speed := Vector2(board.velocity.x,board.velocity.z).length()
				if distance < -3:
					entry = speed
				elif distance <= 40:
					slowest = minf(slowest,speed)
				drift = maxf(drift,absf((Vector2(here.x,here.z)-broken.start).cross(broken.axis)))
				sideways = maxf(sideways,absf(Vector2(board.velocity.x,board.velocity.z).cross(broken.axis)))
				max_clearance = maxf(max_clearance,here.y-course.height_at(here.x,here.z))
				if distance >= broken.length_m-5:
					break
			Input.action_release("move_forward")
			print("Crossing seam entry ",entry," minimum ",slowest," distance ",distance)
			print("Crossing drift ",drift," lateral speed ",sideways," max clearance ",max_clearance)
			_check(distance>=broken.length_m-5 and entry>25 and slowest>=entry-0.3,"Carry speed up broken stone")
			_check(drift<0.3 and sideways<0.3,"Hold heading across both halves")
			_check(max_clearance<1.5,"Stay supported over the crest")
			_check(course.height_at(center.x,center.y,course.deck_y+1)==course.deck_y,"Tunnel floor")
			_check(is_equal_approx(course.height_at(center.x,center.y),course.deck_y+joint.peak),"Raised crest")
			var floor_point := Vector3(center.x,course.deck_y+1,center.y)
			var ray := PhysicsRayQueryParameters3D.create(floor_point,floor_point+Vector3.UP*80,16)
			var ceiling := board.get_world_3d().direct_space_state.intersect_ray(ray)
			_check(not ceiling.is_empty() and absf(ceiling.position.y-course.deck_y-joint.CLEARANCE)<0.2,"Tunnel clearance")
			_check(broken.rubble.get_child_count()==4,"Only upper stone colliders")
			for half in 2:
				var vertices: PackedVector3Array = joint.parts[half].mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				var seated := false
				for v in vertices:
					var across: float = (v.z-joint.center-joint.skew*v.x)*absf(broken.axis.cross(lower.axis))
					if absf(across-lower.deck_radius*(1 if half else -1))<0.01 and absf(v.y)<0.01:
						seated = true
						break
				_check(seated,"Broken half rests on lower deck edge")
		for on_top in [false,true]:
			var span = broken if on_top else lower
			var axis: Vector2 = span.axis
			var heading := Vector3(axis.x,0,axis.y)
			var start := center-axis*65
			var h: float = course.height_at(start.x,start.y)
			board.teleport_to(Vector3(start.x,h+0.8,start.y),atan2(axis.x,axis.y))
			board.settle_grounded()
			board.velocity = heading*26
			var camera = course.rig.get_follow_camera()
			camera.snap_follow_yaw(atan2(axis.x,axis.y))
			course.rig.snap_camera_now()
			Input.action_press("move_forward")
			var progress := -65.0
			var min_height := INF
			var max_height := -INF
			var camera_clear := true
			for tick in 650:
				await physics_frame
				var pos := board.global_position
				progress = (Vector2(pos.x,pos.z)-center).dot(axis)
				min_height = minf(min_height,pos.y-course.deck_y)
				max_height = maxf(max_height,pos.y-course.deck_y)
				if joint.bridge and not on_top and absf(progress)<30:
					camera_clear = camera_clear and camera.global_position.y<course.deck_y+joint.CLEARANCE
				if progress>55:
					break
			Input.action_release("move_forward")
			print("Crossing ",i," broken ",on_top," travel ",progress," y ",min_height," to ",max_height)
			_check(progress>55 and min_height>-1,"Cross safely")
			if joint.bridge:
				_check(max_height>joint.peak-2 if on_top else max_height<5 and camera_clear,"Correct bridge layer")
	course._reset()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Intersection verification passed.")
	quit(int(failed))
