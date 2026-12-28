extends SceneTree

const Preview := preload("res://scripts/world/bastion_preview.gd")
var failed := false

class TestTerrain extends TerrainManager:
	func ensure_loaded_at(_pos: Vector3) -> void:
		pass

	func _apply_session_seed() -> void:
		pass


func _init() -> void:
	call_deferred("_test")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _test() -> void:
	var game := preload("res://scenes/game_world.tscn").instantiate()
	game.get_node("MarsAmbience").free()
	var terrain := game.get_node("TerrainManager") as TerrainManager
	var sand := terrain.sand_material
	terrain.set_script(TestTerrain)
	terrain.sand_material = sand
	terrain.stream_chunks = false
	terrain.world_seed = 42
	root.add_child(game)
	paused = true
	var preview := game.get_node("BastionPreview") as Preview
	var second := game.get_node("BastionPreview2") as Preview
	preview._layout_rng.seed = 42
	var board := preview.rider
	while not preview.director.startup_complete:
		await process_frame
	board.set_piloted(true)
	board.freeze = false
	board.teleport_to(Vector3(-100, 40, 0), -PI/2)
	board.velocity = Vector3.LEFT * 20
	preview._physics_process(0.016)
	_check(preview.walls.size() == 4, "Four wall preview")
	_check(second.walls.is_empty(), "No Level 2 walls at home")
	var first := preview.walls[0]
	var approach := preview.sections[0]
	var catch := Vector3(first.position.x+Preview.LOOKAHEAD, 4, 95)
	_check(first.rising and approach.flow_at(catch, Vector3.LEFT) == 1.0, "Wind starts with wall rise")
	_check(approach.drift_at(catch, Vector3.FORWARD).x < 0, "Pull sideways rider west")
	_check(approach.flow_at(catch+Vector3.RIGHT*2, Vector3.LEFT) == 0.0, "Outside spawn range")
	for side in [-1, 1]:
		var edge := Vector3(first.position.x+50, 4, side*Preview.Wall.HALF_SPAN)
		_check(approach.flow_at(edge, Vector3.LEFT) == 1.0, "West wind reaches wall end")
		edge.z += side
		_check(approach.flow_at(edge, Vector3.LEFT) == 0.0, "West wind stops outside wall")
	_check(is_equal_approx(approach.mesh.get_aabb().size.z, 2*Preview.Wall.HALF_SPAN), "West tunnel width")
	var counts := preview.walls.map(func(w): return w.gates.size())
	counts.sort()
	_check(counts == [2, 2, 3, 3], "Ten Level 1 openings")
	for i in preview.walls.size():
		var wall := preview.walls[i]
		_check(is_equal_approx(wall.west-first.west, 100.0*i), "Level 1 wall spacing")
		if i == 0 or i == 3:
			_check(is_equal_approx(absf(wall.ramp_frame.get_rotation()), PI/4), "Diagonal ramp")
			var middle := wall.ramp_frame * Vector2(Preview.Wall.RUN*0.5, 0)
			_check(is_equal_approx(middle.x, 50.0), "Ramp centered between walls")
		for gate in wall.gates:
			_check(gate.y-gate.x >= 24.0 and gate.y-gate.x <= 36.0, "Opening width")
	_check(not preview.walls[2].rising, "Far wall stays buried")
	for i in 180:
		preview._physics_process(1.0/60.0)
	_check(first.raised and first.solid.is_inside_tree(), "Wall locks into place")
	_check(terrain.sample_height(first.position.x+first.ramp_frame.origin.x+0.01, first.ramp_z) >= terrain.sample_height(first.position.x, first.ramp_z)+12, "Ramp lip")
	var gate := (first.gates[first.main_gate].x + first.gates[first.main_gate].y) * 0.5
	game.process_mode = Node.PROCESS_MODE_DISABLED
	paused = false
	board.process_mode = Node.PROCESS_MODE_ALWAYS
	preview.process_mode = Node.PROCESS_MODE_ALWAYS
	board._input.set_locomotion_enabled(true)
	Input.action_press("move_forward")
	_place(board,terrain,first.position.x+48,gate)
	for i in 185:
		await physics_frame
	_check(first.passed and not first.struck, "Ride through opening")
	# Traverse the remaining gates under propulsion, starting in each lane.
	for i in range(1, preview.walls.size()):
		var wall := preview.walls[i]
		wall.advance(3.0, null)
		var opening := wall.gates[wall.main_gate]
		_place(board,terrain,wall.position.x+40,(opening.x+opening.y)*0.5)
		for frame in 300:
			await physics_frame
			if wall.passed:
				break
		_check(wall.passed and not wall.struck, "Opening at wall %d" % (i+1))
	_check(preview.sections.size() == 4, "Three continuous section winds")
	for section in preview.sections:
		var point := Vector3((section.east+section.west)*0.5, 5, 70)
		_check(section.flow_at(point, section.direction) == 1.0, "Tailwind across section")
		_check(section.flow_at(point, -section.direction) == -1.0, "Headwind across section")
		point.x = section.west-1
		_check(section.flow_at(point, section.direction) == 0.0, "Wind stops at wall")
	_check(preview.sections[0].direction == Vector3.LEFT, "Westward first section")
	var directions := []
	for section in preview.sections.slice(1):
		directions.append(section.direction)
		var bounds: AABB = section.mesh.get_aabb()
		_check(is_equal_approx(bounds.size.x, 100.0) and is_equal_approx(bounds.size.z, 712.0), "Full section")
	for heading in [Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		_check(heading in directions, "Every direction appears")
	var takeoff := -preview.walls[3].ramp_frame.x
	var last := preview.sections[3].direction
	_check(Vector2(last.x, last.z).dot(takeoff) > 0.5, "Final jump catches tailwind")
	_check(preview.gust_left > 0 and preview.cleared == 4, "Clean run triggers gust")
	for i in 45:
		await physics_frame
	_check(board._wind.bonus > 4.0, "Gust accelerates glider")
	for i in 90:
		await physics_frame
	_check(not preview.is_in_group("wind_tunnels"), "Gust expires")
	for i in [1, 2, 3]:
		var section := preview.sections[i]
		if section.direction.z == 0:
			continue
		_place(board, terrain, section.east-20, -120)
		for frame in 45:
			await physics_frame
		_check((board.global_position.z+120)*section.direction.z > 2.5, "Westbound sideways push %d" % i)
	var final_wall := preview.walls[3]
	_approach(board, terrain, final_wall)
	for i in 420:
		await physics_frame
		if board.global_position.x < final_wall.position.x-6:
			break
	_check(final_wall.launched and board.global_position.x < final_wall.position.x-5, "Final ramp clears wall")
	first.passed = false
	preview.cleared = 0
	_approach(board, terrain, first)
	for i in 340:
		await physics_frame
		if board.global_position.x < first.position.x-6:
			break
	_check(first.launched and not first.struck and board.global_position.x < first.position.x-5, "Jump clears wall")
	first.passed = false
	preview.cleared = 0
	var hp := preview.health.current
	_place(board,terrain,first.position.x+38,0)
	for i in 175:
		await physics_frame
	_check(first.struck and not preview.clean and board.global_position.x > first.position.x, "Blocked by solid wall")
	_check(preview.health.current == hp-8, "One damage penalty")
	second.process_mode = Node.PROCESS_MODE_ALWAYS
	_place(board,terrain,-1025,0)
	await physics_frame
	await physics_frame
	_check(second.walls.size() == 5 and second.clean, "Independent Level 2 preview")
	_check(preview.walls.size() == 4 and terrain.bastions.size() == 2, "Both courses coexist")
	var moving_count := 0
	for wall in second.walls:
		_check(wall.gates.size() == 5, "Five openings per Level 2 wall")
		_check(wall.west > 1000 and wall.west < 2000, "Between first two towers")
		wall.advance(3.0, null)
		for opening in wall.gates:
			_check(opening.y-opening.x >= 16.0 and opening.y-opening.x <= 28.0, "Level 2 gate width")
		if wall.moving:
			moving_count += 1
	_check(moving_count == 2, "Two moving walls")
	var moving := second.walls[1]
	var initial := moving.gates[2]
	for frame in 75:
		await physics_frame
	var shifted := moving.gates[2]
	_check(absf(shifted.x-initial.x)>2.0 and is_equal_approx(shifted.y-shifted.x,initial.y-initial.x),
		"Gate moves without pinching")
	# Probe the part of the original opening now occupied by the sliding jamb,
	# then the part of the wall which has opened up. Use the board's collision mask.
	var closed_z := (initial.x+shifted.x)*0.5
	var open_z := (initial.y+shifted.y)*0.5
	_check(_blocked(board,terrain,moving,closed_z) and not _blocked(board,terrain,moving,open_z),
		"Physics follows the sliding gate")
	_place(board,terrain,moving.position.x+9,(shifted.x+shifted.y)*0.5)
	board.velocity = Vector3.ZERO
	Input.action_release("move_forward")
	await physics_frame
	await physics_frame
	var held := moving.gates[2]
	for frame in 60:
		await physics_frame
	_check(moving.gates[2] == held and not moving.struck, "Nearby gate holds for a stopped rider")
	Input.action_press("move_forward")
	for wall in second.walls:
		var opening := wall.gates[2]
		_place(board,terrain,wall.position.x+20,(opening.x+opening.y)*0.5)
		for frame in 240:
			await physics_frame
			if wall.passed:
				break
		_check(wall.passed and not wall.struck, "Level 2 gate traversal")
	_check(second.gust_left > 0 and second.cleared == 5, "Independent Level 2 reward")
	for wall in [second.walls[0], second.walls[4]]:
		_place(board,terrain,wall.position.x+90,wall.ramp_z)
		for frame in 420:
			await physics_frame
			if board.global_position.x < wall.position.x-6:
				break
		_check(wall.launched and board.global_position.x < wall.position.x-5, "Level 2 ramp clears wall")
	Input.action_release("move_forward")
	var previous_gates := first.gates.duplicate()
	preview._reset()
	_check(preview.sections.is_empty() and get_nodes_in_group("bastion_winds").is_empty(), "Reset clears section winds")
	_check(terrain.bastions.size() == 1 and preview.walls.is_empty(), "Reset preserves other ramps")
	preview._build()
	_check(preview.walls[0].gates != previous_gates, "New layout on the same terrain")
	preview._reset()
	second._reset()
	_check(terrain.bastions.is_empty(), "Reset clears ramps")
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	paused = false
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Bastion verification passed.")
	quit(int(failed))


func _blocked(board: GliderPlayer, terrain: TerrainManager, wall: Preview.Wall, z: float) -> bool:
	var center := Vector3(wall.position.x, terrain.sample_height(wall.position.x,z)+2, z)
	var query := PhysicsRayQueryParameters3D.create(center+Vector3.RIGHT*10,center+Vector3.LEFT*10,board.collision_mask)
	return not board.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _approach(board: GliderPlayer, terrain: TerrainManager, wall: Preview.Wall) -> void:
	var point := wall.ramp_frame * Vector2(76,0)
	var x := wall.position.x + point.x
	var dir := -wall.ramp_frame.x
	var y := terrain.sample_height(x,point.y)+GliderPhysics.BASE_HEIGHT+0.05
	board.teleport_to(Vector3(x,y,point.y), atan2(dir.x,dir.y))
	board.settle_grounded()
	board.velocity = Vector3(dir.x,0,dir.y)*25


func _place(board: GliderPlayer, terrain: TerrainManager, x: float, z: float) -> void:
	var y := terrain.sample_height(x,z)+GliderPhysics.BASE_HEIGHT+0.05
	board.teleport_to(Vector3(x,y,z), -PI/2)
	board.settle_grounded()
	board.velocity = Vector3.LEFT * 25
