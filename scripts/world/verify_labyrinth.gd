extends SceneTree

const Maze := preload("res://scripts/world/shifting_labyrinth.gd")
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
	var maze := game.get_node("ShiftingLabyrinth") as Maze
	while not maze.director.startup_complete:
		await process_frame
	for seed_value in 100:
		maze.rng.seed = seed_value
		maze.generate()
		var reached := {}
		var pending := [Vector2i.ZERO]
		while not pending.is_empty():
			var cell: Vector2i = pending.pop_back()
			if reached.has(cell):
				continue
			reached[cell] = true
			if maze.exits.has(cell):
				continue
			_check(maze.paths.has(cell) and not maze.paths[cell].is_empty(), "Dead end")
			for next in maze.paths[cell]:
				var a := maze._point(cell)
				var b := maze._point(next)
				var mid := (a+b)*0.5
				var dir := a.direction_to(b)
				_check(maze.flow_at(Vector3(mid.x,0,mid.y),Vector3(dir.x,0,dir.y)) > 0, "Wind in every corridor")
				_check(next.x >= cell.x and cell.distance_to(next) == 1.0, "Connected westward route")
				pending.append(next)
		_check(reached.size() == maze.paths.size()+2, "All branches and exits reachable")
		for i in maze.guide.size()-1:
			_check(maze.paths[maze.guide[i]].has(maze.guide[i+1]), "Continuous wind route")
	var board := maze.rider
	board.set_piloted(true)
	board.freeze = false
	board.teleport_to(Vector3(0,10,0), -PI/2)
	board.velocity = Vector3.LEFT*22
	maze._physics_process(0.016)
	board.teleport_to(Vector3(-4.9,10,0), -PI/2)
	board.velocity = Vector3.LEFT*22
	maze._physics_process(0.016)
	_check(maze.banks == null, "First five metres clear")
	board.teleport_to(Vector3(-5,10,0), -PI/2)
	board.velocity = Vector3.LEFT*22
	maze._physics_process(0.016)
	_check(maze.banks != null and maze.banks.position.y < 0,"Spawn on departure")
	maze.process_mode = Node.PROCESS_MODE_ALWAYS
	maze.set_physics_process(false)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	paused = false
	maze._physics_process(1.0-0.016)
	await physics_frame
	await physics_frame
	var space := board.get_world_3d().direct_space_state
	for side in [-1,1]:
		for west in [0,30,60]:
			var x: float = maze.origin.x-west
			var start := Vector3(x,terrain.sample_height(x,0)+3,0)
			var end := Vector3(x,terrain.sample_height(x,side*75)+3,side*75)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(start,end,16))
			_check(not hit.is_empty(), "Early turn caught by entrance")
	maze._physics_process(0.45)
	_check(is_equal_approx(maze.banks.position.y,-20.0), "Halfway after 1.1 seconds of rise")
	maze._physics_process(1.11)
	_check(maze.banks.position.y == 0 and maze.flow_at(board.global_position,Vector3.LEFT)>0,"Raised and pulling west")
	await physics_frame
	await physics_frame
	for cell in maze.paths:
		var p := maze._point(cell)
		var start := Vector3(p.x,terrain.sample_height(p.x,p.y)+3,p.y)
		for d in Maze.DIRS:
			var next: Vector2i = cell+d
			var q := maze._point(next)
			if cell.x == 0 and d.y != 0:
				q.y = p.y+d.y*75
			var end := Vector3(q.x,terrain.sample_height(q.x,q.y)+3,q.y)
			var query := PhysicsRayQueryParameters3D.create(start,end,16)
			var hit := space.intersect_ray(query)
			var open: bool = maze.paths[cell].has(next) or maze.paths.get(next,[]).has(cell)
			_check(hit.is_empty() == open, "Physical passage %s to %s" % [cell,next])
			if not hit.is_empty() and cell.x >= 2:
				_check(absf(Vector2(hit.position.x,hit.position.z).distance_to(p)-25)<0.2, "50 m clear width")
	var exit := maze._point(maze.exits[0])
	board.teleport_to(Vector3(exit.x-2,10,exit.y),-PI/2)
	maze._physics_process(0.1)
	_check(maze.escaped, "Escape")
	maze._physics_process(2.1)
	_check(not maze.banks and not maze.is_in_group("wind_tunnels"),"Cleanup")
	maze._reset()
	_check(maze.armed, "Retry")
	var second := game.get_node("ShiftingLabyrinth2") as Maze
	second.process_mode = Node.PROCESS_MODE_ALWAYS
	second.set_physics_process(false)
	for seed_value in 100:
		second.rng.seed = seed_value
		second.generate()
		var dead := 0
		for cell in second.paths:
			if second.paths[cell].is_empty():
				dead += 1
		_check(dead == 2 and second.exits.size() == 2, "Two blind alleys and two exits")
		for i in second.guide.size()-1:
			var a := second.guide[i]
			var b := second.guide[i+1]
			_check(second.paths[a].has(b) and not second.blind_turns.has(a) and not second.headwinds.has([a,b]), "Guaranteed tailwind route")
	for west in [1050,1121]:
		board.teleport_to(Vector3(-west,10,0),-PI/2)
		board.velocity = Vector3.LEFT*22
		second._physics_process(0.016)
		_check((second.banks != null) == (west == 1121), "Level 2 trigger")
	_check(second.gates.size() == 2 and second._point(second.exits[0]).x > -2000, "Level 2 bounds")
	second._physics_process(5.0)
	var gate := second.gates[0]
	_check(gate.position.y == -40, "Extended Level 2 opening")
	board.teleport_to(gate.global_position,-PI/2)
	second._physics_process(2.0)
	_check(gate.position.y == -8, "Level 2 rises at half speed near rider")
	second._physics_process(1.5)
	_check(gate.position.y == 0, "Gate closes")
	second._physics_process(2.0)
	_check(gate.position.y == 0, "Extended Level 2 closure")
	second._physics_process(1.0)
	second._physics_process(0.5)
	_check(gate.position.y == -16, "Level 2 falls at full speed near rider")
	second._physics_process(1.0)
	_check(gate.position.y == -40, "Gate reopens")
	var finish := second._point(second.exits[1])
	board.teleport_to(Vector3(finish.x-1,10,finish.y),-PI/2)
	second._physics_process(0.1)
	_check(second.escaped, "Level 2 escape")
	second._reset()
	_check(not second.banks and second.gates.is_empty(), "Level 2 reset")
	var third := game.get_node("ShiftingLabyrinth3") as Maze
	third.process_mode = Node.PROCESS_MODE_ALWAYS
	third.set_physics_process(false)
	var blind_count := 0
	for seed_value in 100:
		third.rng.seed = seed_value
		third.generate()
		_check(third.blind_turns.size() <= 1 and third.exits.size() == 2, "Occasional dead end")
		blind_count += third.blind_turns.size()
		_check(third.gate_cells.size() == 5 and third.guide.back() in third.exits, "Level 3 layout")
		for i in third.guide.size()-1:
			var cell := third.guide[i]
			_check(third.paths[cell].has(third.guide[i+1]) and cell not in third.gate_cells, "Safe route bypasses gates")
	_check(blind_count > 0 and blind_count < 100, "Blind alleys vary by layout")
	var segment := LevelRun.segment_east_west_x(3)
	for distance in [40,69]:
		board.teleport_to(Vector3(segment.x-distance,10,0),-PI/2)
		board.velocity = Vector3.LEFT*22
		third._physics_process(0.016)
		_check((third.banks != null) == (distance == 69), "Tower 2 approach")
	_check(third._point(third.exits[0]).x > segment.y and third.spacing-Maze.THICKNESS == 46, "Level 3 bounds")
	var junction := third._point(third.gate_cells[0])
	var probe := Vector3(junction.x-27,10,junction.y)
	third._physics_process(4.6)
	_check(third.flow_at(probe,Vector3.LEFT)<0 and third.gates[0].position.y == -40, "Headwind before closure")
	board.teleport_to(probe,-PI/2)
	third._physics_process(1.5)
	_check(third.gates[0].position.y == -16, "Level 3 rises at half speed near rider")
	third._physics_process(1.5)
	_check(third.gates[0].position.y == 0, "Level 3 closure")
	third._physics_process(2.3)
	_check(third.gates[0].position.y == 0, "Extended Level 3 closure")
	third._physics_process(0.5)
	third._physics_process(0.5)
	_check(third.gates[0].position.y == -16, "Level 3 falls at full speed near rider")
	third._physics_process(1.0)
	_check(third.gates[0].position.y == -40 and third.flow_at(probe,Vector3.LEFT)>0, "Tailwind restored")
	for target in third.exits:
		third.escaped = false
		var point := third._point(target)
		board.teleport_to(Vector3(point.x-1,10,point.y),-PI/2)
		third._physics_process(0.1)
		_check(third.escaped, "Level 3 escape")
	third._reset()
	_check(not third.banks and third.currents.is_empty(), "Level 3 cleanup")
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.queue_free()
	await process_frame
	await audio.wait_for_release(self)
	if not failed:
		print("Labyrinth verification passed.")
	quit(int(failed))


