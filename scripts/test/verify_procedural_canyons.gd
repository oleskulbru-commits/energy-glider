extends "res://scripts/test/verify_canyons_combat.gd"

## -- --drive for both full routes, -- --vertical for the upper paths and jumps.
const Generator := preload("res://scripts/test/procedural_canyons_terrain.gd")
const Spec := Generator.Spec
const Board := preload("res://scripts/test/badlands_glider.gd")


func _run() -> void:
	var driving := "--drive" in OS.get_cmdline_user_args()
	var vertical := "--vertical" in OS.get_cmdline_user_args()
	var scene := SCENE.instantiate()
	scene.get_node("SubViewport/Course/TerrainManager").generate_route = true
	root.add_child(scene)
	current_scene = scene
	trial = scene.get_node("SubViewport/Course/EonDirector")
	if await _loaded():
		if not driving:
			_check_route_faces(trial.terrain as Generator)
		if driving or vertical:
			for system in ["TowerVisitController", "BossDirector", "EnemyStreamSpawner", "PlayerRig/GliderHUD"]:
				trial.get_node("../" + system).process_mode = Node.PROCESS_MODE_DISABLED
		if vertical:
			await _check_high_routes()
		if driving:
			for inside in [true, false]:
				await _drive(inside)
		elif not vertical:
			await _exercise_course()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Procedural Canyons verification passed.")
	quit(int(failed))


func _check_route_faces(terrain: Generator) -> void:
	const Rocks := Terrain.CliffRocks
	const TILE := ChunkBuilder.CHUNK_SIZE
	var plan := terrain.plan
	var rocks := terrain._rocks as Rocks
	var scatter := terrain._new_scatter() as Terrain.BankScatter
	scatter._field = terrain._height_sampler
	var bounds := Rect2(plan.towers[-1].x, -420.0, -plan.towers[-1].x, 840.0)
	scatter._dress_routes(bounds, plan, terrain.world_seed)
	var tiles := {}
	var exposed := {}
	var expected := {}
	for id in scatter._batches:
		if id < Rocks.FIRST or id >= Rocks.ROOF:
			_check(false, "Route dressing escaped the bank mesh range")
			return
		var points: PackedVector3Array = rocks.mesh_for(id, null).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var placements: Array[Transform3D] = []
		placements.assign(scatter._batches[id])
		var grades := terrain._bank_grades(placements)
		for i in placements.size():
			var pose := placements[i]
			var centre := Vector2(pose.origin.x, pose.origin.z)
			tiles[(centre / TILE).floor()] = true
			expected[pose] = id
			var g := plan.reach_at(-centre.x).grade
			for dx: float in [-8, 0, 8]:
				var lift := grades[i].r - dx * grades[i].g
				_check(absf(lift - g.lift(-centre.x - dx)) < 0.15, "Bank lighting left the wash at %s" % centre)
			for v in points:
				var p := pose * v
				var bed := scatter._height(Vector2(p.x, p.z))
				if p.y <= bed:
					continue
				var across := p.z - plan.route_z(-p.x)
				var under_deck := g.bridge and g.bridge.on_deck(-p.x, p.z) and p.y < g.bridge.DECK
				if v.y < -0.55 or absf(across) < 10.0 or (not under_deck and absf(across - g.trail_offset(-p.x)) < 5.0):
					_check(false, "Exposed rock base or obstructed canyon route at %s" % p)
					return
				exposed[g] = true
	for reach in plan.reaches:
		if reach.grade.bridge or reach.grade.ledge_side != 0.0:
			_check(exposed.has(reach.grade), "No visible rock along %s" % reach.grade.label())
	# A bank can cross several chunk boundaries. Each instance must have
	# exactly one owner and the same transform when generated separately.
	for key: Vector2 in tiles:
		scatter._batches.clear()
		scatter._dress_routes(Rect2(key * TILE, Vector2.ONE * TILE), plan, terrain.world_seed)
		for id in scatter._batches:
			for pose: Transform3D in scatter._batches[id]:
				_check(expected.get(pose) == id, "Repeated or moved rock at %s" % pose.origin)
				expected.erase(pose)
	_check(expected.is_empty(), "Missing rock at a canyon chunk seam")


func _check_high_routes() -> void:
	var crossings := 0
	var jumps := 0
	var board := trial._rig.get_glider() as Board
	var plan := trial.terrain.plan
	for reach in plan.reaches:
		var g := reach.grade
		if not g.bridge and g.ledge_side == 0.0:
			continue
		_press(KEY_V if g.bridge else KEY_J)
		if not await _loaded():
			return
		_check(plan.reach_at(-board.global_position.x) == reach, "Wrong elevation checkpoint")
		var target := g.bridge.west + 220.0 if g.bridge else g.lip + 135.0
		var peak := 0.0
		var supported := false
		var airborne := false
		var landed := false
		Input.action_press("move_forward")
		for tick in 2400:
			await physics_frame
			var p := board.global_position
			var west := -p.x
			var clearance := p.y - trial.terrain.sample_height(p.x, p.z)
			peak = maxf(peak, clearance)
			if g.bridge:
				if absf(west - g.bridge.west) < 20.0:
					supported = board._on_bridge and board.is_grounded() and p.y >= g.bridge.DECK
					if not supported:
						break
			elif west >= g.lip:
				airborne = airborne or (not board.is_grounded() and clearance > 8.0)
				landed = landed or (airborne and board.is_grounded())
			if west >= target:
				break
			var ahead := west + 26.0
			var z := g.bridge.upper_z(ahead) if g.bridge else plan.route_z(ahead) + g.ledge_offset(ahead)
			var turn := angle_difference(atan2(-26.0, z - p.z), board.get_yaw()) * 2.65 + board.get_yaw_velocity() * 0.18
			Input.action_press("steer_right", clampf(turn, 0.0, 1.0))
			Input.action_press("steer_left", clampf(-turn, 0.0, 1.0))
		for action in ["move_forward", "steer_left", "steer_right"]:
			Input.action_release(action)
		print("High route ", reach.start, " peak clearance ", peak, " finish ", board.global_position)
		_check(-board.global_position.x >= target, "Stalled on high route at %s" % board.global_position)
		if g.bridge:
			crossings += 1
			_check(supported and peak > 30.0 and not board._on_bridge, "Failed to cross and leave the bridge")
		else:
			jumps += 1
			_check(landed, "Missed launch or landing at %s" % g.lip)
	_check(crossings > 0 and jumps >= 2, "Default course lost its rock routes")


func _reload(key: Key) -> bool:
	_press(key)
	for tick in 300:
		await process_frame
		if current_scene and not is_instance_valid(trial):
			trial = current_scene.get_node("SubViewport/Course/EonDirector")
			return await _loaded()
	_check(false, "Regeneration timed out")
	return false


func _exercise_course() -> void:
	var board := trial._rig.get_glider()
	_check(trial.towers.size() == 8 and trial.progress.current_level == 1, "Unexpected default stretch")
	_check(trial.loadout._god_mode_menu != null, "Missing God Mode")
	_check_window(board)
	await _check_exit()
	_press(KEY_HOME)
	if not await _loaded():
		return
	var layout := (trial.terrain as Generator).course
	for zone in [Plan.Region.NARROWS, Plan.Region.FRACTURE, Plan.Region.SPIRES, Plan.Region.ABYSS, Plan.Region.DESCENT]:
		_press(KEY_PAGEDOWN)
		if not await _loaded():
			return
		_check(layout.reach_at(-board.global_position.x).region == zone, "Incorrect region checkpoint")
		_check_interior_skyline(trial.terrain as Generator)
		if zone == Plan.Region.SPIRES:
			_check_spire_lighting(board)
			_check_spire_faces(trial.terrain as Generator)
	await _check_passages(board)
	_press(KEY_3)
	if not await _loaded():
		return
	var old_seed := trial.terrain.world_seed
	if not await _reload(KEY_N):
		return
	_check(trial.terrain.world_seed == old_seed + 1 and trial.progress.current_level == 3, "Seed or checkpoint lost")
	_check(layout.route_z(400.0) != trial.terrain.plan.route_z(400.0), "Regeneration left the old curves in place")
	if not await _reload(KEY_T):
		return
	_check(trial.towers.size() == 12 and trial.progress.current_level == 1, "Expected a longer course")
	_press(KEY_9)
	if not await _loaded():
		return
	_check(trial.boss.is_defeated(8) and not trial.course_complete(), "Tower 8 ended a longer course")
	board = trial._rig.get_glider()
	board.teleport_to(trial.towers[8].global_position + Vector3(150, 5, 0), PlayerRig.SPAWN_YAW_WEST)
	for tick in 30:
		await physics_frame
	_check(trial.boss._living_tower_index == 9, "Tower 9 encounter did not trigger")
	_press(KEY_BRACKETRIGHT)
	if not await _loaded():
		return
	_check(trial.progress.current_level == 10 and not trial.boss.has_living_boss(), "Next tower left a boss behind")
	await _check_late_combat(10)
	if not await _reload(KEY_T):
		return
	_check(trial.towers.size() == 2, "Length did not wrap")
	_press(KEY_8)
	await process_frame
	_check(not trial._loading and trial.progress.current_level == 1, "Accepted a missing tower")
	_press(KEY_2)
	if not await _loaded():
		return
	board = trial._rig.get_glider()
	var last := trial.towers[-1]
	board.teleport_to(last.global_position + Vector3(16, 3, 0), PlayerRig.SPAWN_YAW_WEST)
	await _visit(board, last, false)
	_check(trial.course_complete(), "Visiting the final regular tower did not complete the course")
	await _check_exit()
	# Reload the same scene with a custom itinerary that revisits Canyons.
	var manager := trial.terrain as Generator
	manager.itinerary = [Spec.new(Spec.Biome.CANYONS, 4), Spec.new(Spec.Biome.BADLANDS, 28),
			Spec.new(Spec.Biome.CANYONS, 8)]
	manager.canyon_visit = 2
	if not await _reload(KEY_N):
		return
	_check(trial.towers[0].tower_index == 33 and trial.towers[-1].tower_index == 40, "Wrong itinerary visit")
	_check(trial.progress.current_level == 34 and trial.next_upgrade_tower_label == "34", "Incorrect campaign offset")
	_check(trial.boss.is_defeated(33) and not trial.course_complete(), "Skipped bosses not cleared")
	await _check_late_combat(34)
	_press(KEY_8)
	if not await _loaded():
		return
	_check(trial.progress.current_level == 40 and trial._checkpoint() == 8, "Missing campaign finale")
	_check_window(trial._rig.get_glider())
	await _check_exit()


func _check_spire_lighting(board: GliderPlayer) -> void:
	var terrain := trial.terrain
	var bake := Terrain.SPIRES
	var size := bake.Light.SIDE * bake.Light.SIDE
	_check(bake.short_cover.size() == size and bake.tall_cover.size() == size
			and bake.short_cover != bake.tall_cover, "Missing short or tall spire bake")
	var run := terrain.plan.reach_at(-board.global_position.x) as Plan.SpireRun
	if not run:
		_check(false, "Expected the first weaving section")
		return
	var west := run.pillars[0].x
	var pair := run.lines(west)
	var gate := Vector3(-west, 8.0, pair.y)
	var arc := Vector3(-west, 8.0, pair.x)
	var cover := bake.shelter(run, gate)
	_check(cover > 0.1 and cover < 0.6 and bake.shelter(run, arc) < cover,
			"The first gate should be more sheltered than the broad bank")
	_check(bake.shelter(run, gate + Vector3.UP * 48.0) == 0.0, "Ground shade reached the crown")
	var dim := terrain.sample_rider_bounce(gate, GliderPhysics.BASE_HEIGHT)
	_check(dim.x > dim.z and dim.x < terrain.sample_rider_bounce(arc, GliderPhysics.BASE_HEIGHT).x,
			"Rider missed the sheltered sandstone return")
	_check_enemy_lighting(board, arc, gate)

	# The first stack crosses Z = 0. Only one tile owns the decorative
	# meshes, but both must agree with the moving sampler at the seam.
	var key := terrain._world_to_chunk(Vector3(-west, 0, 0))
	var side := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var shaded := 0
	for row in [0, -1]:
		var chunk: Node3D = terrain._active_chunks[key + Vector2i(0, row)]
		var mesh := chunk.get_child(0) as MeshInstance3D
		var arrays := mesh.mesh.surface_get_arrays(0)
		var packed: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
		for col in side:
			var i := col if row == 0 else side * (side - 1) + col
			var expected := roundi(255.0 * bake.shelter(run, arrays[Mesh.ARRAY_VERTEX][i]))
			_check(packed[4 * i + 3] == expected, "Spire lighting split at the terrain seam")
			if expected > 20:
				shaded += 1
	_check(shaded > 0, "No stack shade on the streamed wash")


func _check_spire_faces(terrain: Generator) -> void:
	const Rocks := Terrain.CliffRocks
	var rocks := terrain._rocks as Rocks
	for reach in terrain.plan.reaches:
		if not reach is Plan.SpireRun:
			continue
		var crowns := {}
		for stack in reach.pillars:
			# Isolate the centre owner even when the foot straddles two tiles.
			var centre := Vector2(-stack.x, stack.y)
			var scatter := terrain._new_scatter() as Terrain.BankScatter
			scatter._field = terrain._height_sampler
			scatter._landforms(Rect2(centre - Vector2.ONE, Vector2.ONE * 2.0), terrain.plan)
			var sides := {}
			var shoulder := 0.0
			var caps := 0
			var rubble := 0
			for id in scatter._batches:
				if id < Rocks.FIRST or id >= Rocks.ROOF:
					_check(false, "Spire rock escaped the bank mesh range")
					return
				for pose: Transform3D in scatter._batches[id]:
					if id < Rocks.SPLIT:
						shoulder = maxf(shoulder, pose.origin.y + pose.basis.y.y)
						if pose.origin.y < 20.0:
							sides[Vector2(pose.basis.z.x, pose.basis.z.z).sign()] = true
					elif id >= Rocks.SLIDE:
						rubble += 1
					else:
						crowns[id] = true
						caps += 1
					for vertex in rocks.spire_hulls[id]:
						var p := pose * Vector3(vertex.x, 0.0, vertex.y)
						var d := (Vector2(p.x, p.z) - centre).abs()
						var depth := Plan.SpireRun.depth_at(d.x * Plan.SpireRun.LONG_AXIS, d.y, stack.z)
						var lanes := reach.lines(-p.x)
						_check(depth >= -8.0 and minf(absf(p.z - lanes.x), absf(p.z - lanes.y)) >= 12.0,
								"Spire detail spilled into the wash at %s" % p)
						if id >= Rocks.SLIDE:
							_check(p.y < scatter._height(Vector2(p.x, p.z)), "Floating scree at %s" % p)
			_check(sides.size() == 4 and caps == 1 and rubble > 0, "Incomplete spire at %s" % centre)
			_check(shoulder > 0.75 * scatter._height(centre), "Exposed upper spire at %s" % centre)
		_check(crowns.size() >= 3, "Spire silhouettes lost their variation")


func _check_distant_spires(terrain: Generator, mesh: Mesh, west: int, east: int) -> void:
	var stacks := PackedVector4Array()
	for reach in terrain.plan.reaches:
		if reach is Plan.SpireRun:
			for stack in reach.pillars:
				if west <= -stack.x and -stack.x < east:
					stacks.append(stack)
	_check(mesh.get_surface_count() == (1 if stacks.is_empty() else 2),
			"Expected one batched skyline for the stacks in [%d, %d)" % [west, east])
	if stacks.is_empty() or mesh.get_surface_count() < 2:
		return
	var arrays := mesh.surface_get_arrays(1)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	_check(arrays[Mesh.ARRAY_INDEX].size() <= 3 * 2600 * stacks.size(), "Full cliff detail in distant strip")
	for stack in stacks:
		var summit := terrain._height_sampler.sample_height(-stack.x, stack.y)
		var top := -INF
		var left := INF
		var right := -INF
		for p in points:
			if absf(p.x + stack.x) > (stack.z + 8.0) / Plan.SpireRun.LONG_AXIS or absf(p.z - stack.y) > stack.z + 8.0:
				continue
			top = maxf(top, p.y)
			if p.y > 0.6 * summit:
				left = minf(left, p.z)
				right = maxf(right, p.z)
		_check(top > summit + 2.0 and right - left > stack.z, "Missing distant crown or shoulders at %s" % stack)


func _check_interior_skyline(terrain: Generator) -> void:
	var span := terrain._strip_range
	_check(span.y > span.x and terrain._strips.size() == span.y - span.x
			and terrain._strips.size() <= 7, "Unbounded or incomplete canyon skyline")
	var field := terrain._height_sampler as Generator.CourseField
	var shared := 0
	var previous_edge := {}
	for id in range(span.x, span.y):
		var strip := terrain._strips.get(id) as MeshInstance3D
		if not strip:
			_check(false, "Missing canyon skyline strip %d" % id)
			continue
		_check(strip.get_child_count() == 0 and strip.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"Distant cliffs should have no collision or shadow pass")
		var vertices: PackedVector3Array = strip.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var east := -terrain.MOUTH_LENGTH - id * terrain.STRIP_LENGTH
		var west := maxi(east - terrain.STRIP_LENGTH, snappedi(int(terrain.plan.towers[-1].x), terrain.SKY_CELL) + terrain.MOUTH_LENGTH)
		_check_distant_spires(terrain, strip.mesh, west, east)
		var east_edge := {}
		var west_edge := {}
		for p in vertices:
			if p.x == east:
				east_edge[p.z] = p.y
			elif p.x == west:
				west_edge[p.z] = p.y
			var key := terrain._world_to_chunk(p)
			if not field.cliff_grids.has(key):
				continue
			if absf(field._triangle_height(p.x, p.z, key) - p.y) > 0.02:
				_check(false, "Interior skyline left the playable grid at %s" % p)
				return
			shared += 1
		_check(previous_edge.is_empty() or previous_edge == east_edge, "Mismatched skyline seam at %d" % east)
		previous_edge = west_edge
	if terrain._get_track_position().x < -terrain.MOUTH_LENGTH and terrain._get_track_position().x > terrain.plan.towers[-1].x + terrain.MOUTH_LENGTH:
		_check(shared > 0, "The ridge does not overlap the live canyon")


func _check_exit() -> void:
	var board := trial._rig.get_glider()
	var end_x := trial.towers[-1].position.x
	_press(KEY_END)
	if not await _loaded():
		return
	_check(absf(board.global_position.x - end_x + 55.0) < 1.0 and trial.course_complete(),
			"Exit checkpoint must start beyond the last tower")
	_check_window(board)
	var field := trial.terrain._height_sampler as Terrain.CourseField
	var skyline := trial.terrain.get_node("CanyonExitSkyline") as MeshInstance3D
	var points: PackedVector3Array = skyline.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var samples := 0
	for p in points:
		if p.x > end_x or p.x < end_x - 640.0 or absf(p.z) > 416.0:
			continue
		var key := trial.terrain._world_to_chunk(p)
		if not field.cliff_grids.has(key) or absf(field._triangle_height(p.x, p.z, key) - p.y) > 0.02:
			_check(false, "Exit skyline differs from collision terrain at %s" % p)
			break
		samples += 1
	_check(samples > 2000 and skyline.get_child_count() == 0, "Missing exit skyline or extra physics")
	var event := InputEventKey.new()
	event.keycode = KEY_END
	event.shift_pressed = true
	event.pressed = true
	root.push_input(event)
	if not await _loaded():
		return
	_check(absf(board.global_position.x - end_x - Trial.APPROACH_M) < 1.0 and sin(board.get_yaw()) > 0.99,
			"Shift+End should face back into the canyon from the dunes")
	_check(not trial.boss.has_living_boss() and trial.terrain._active_chunks.size() <= 60, "Exit leaked encounter or chunks")


func _check_late_combat(level: int) -> void:
	for tick in 250:
		await physics_frame
	trial.enemies._cull_active(false)
	var ground := trial.enemies._ground_counts()
	print("Tower ", level, " ground ", ground, " chunks ", trial.terrain._active_chunks.size())
	_check(ground.x > 0 and ground.y > 0 and ground.z > 0, "No late-game ground combat at %d" % level)
