extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_tower_departures.gd
## Append -- 524849132 to replay just that seed.
## These campaigns used to put the rider over a gap or into a cliff on a
## straight departure. Use the transition preview to stream the real colliders.
const Review := preload("res://scripts/test/biome_transitions_test.gd")
const Terrain := Review.Preview.Terrain
const Biome := Terrain.Biome
const CLEAR_M := 200
# Seed -> tower ID (1000 + level for bonuses) -> expected biome and test speeds.
const CASES := {
	1100: {
		5: [Biome.CANYONS, 26.5, 100.0],
		11: [Biome.BADLANDS, 60.0],
		1011: [Biome.BADLANDS, 26.5, 34.5],
		1019: [Biome.FRACTURED_WASTELAND, 34.5],
		1038: [Biome.CANYONS, 60.0],
		1: [Biome.DUNES, 34.5],
		1023: [Biome.DUNES, 34.5],
		15: [Biome.SALT_FLATS, 34.5],
		1016: [Biome.SALT_FLATS, 34.5],
	},
	524849132: {
		22: [Biome.BADLANDS, 34.5],
		1021: [Biome.BADLANDS, 34.5],
		1022: [Biome.BADLANDS, 26.5, 34.5],
		1011: [Biome.FRACTURED_WASTELAND, 34.5],
	},
	123433971: {1010: [Biome.CANYONS, 26.5, 34.5]},
	4294967295: {1022: [Biome.BADLANDS, 34.5]},
	1741693772: {1034: [Biome.BADLANDS, 34.5]},
	792512345: {
		1023: [Biome.FRACTURED_WASTELAND, 34.5],
		25: [Biome.FRACTURED_WASTELAND, 26.5, 34.5, 60.0, 100.0],
	},
	2917200351: {1032: [Biome.FRACTURED_WASTELAND, 34.5]},
	3812457411: {4: [Biome.CANYONS, 34.5], 7: [Biome.CANYONS, 100.0]},
	8: {4: [Biome.FRACTURED_WASTELAND, 60.0], 1028: [Biome.FRACTURED_WASTELAND, 34.5]},
	1080: {
		28: [Biome.CANYONS, 100.0],
		29: [Biome.CANYONS, 100.0],
		1034: [Biome.FRACTURED_WASTELAND, 34.5],
	},
}
var review: Review
var failed := false


class TestSlope extends DuneHeight:
	var corridors := Terrain.Band.Corridors.new()

	func sample_height(x: float, z: float) -> float:
		# A short steep rise followed by a gentle incline.
		return corridors.grade(x, z, -x * 0.04 + 2.0 * smoothstep(30.0, 35.0, -x))


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _run() -> void:
	review = preload("res://scenes/test/biome_transitions_test.tscn").instantiate()
	root.add_child(review)
	current_scene = review
	await process_frame
	var seeds := CASES.keys()
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		_check_profile()
		_check_tight_canyon()
		_check_canyon_grades()
	else:
		seeds = []
		for arg in args:
			if not arg.is_valid_int() or not CASES.has(arg.to_int()):
				_check(false, "Unknown departure regression seed %s" % arg)
				continue
			seeds.append(arg.to_int())
	for value: int in seeds:
		if not await review._load_world(value):
			_check(false, "Seed %d did not load" % value)
			continue
		paused = false
		# Before streaming, short spurs can be steeper than the mesh triangles.
		# Check every exit in this seed, then drive the historical failures.
		var ground := review._preview.ground
		for tower: UpgradeTower in get_nodes_in_group("upgrade_tower"):
			if tower.is_home:
				continue
			var label := "Seed %d, Tower %d" % [value, tower.tower_index]
			var pos := tower.global_position
			_check(ground.corridors.directions.has(Vector2(pos.x, pos.z)), label + " missing plan")
			_check_surface(ground, pos, label + " before streaming")
		for number: int in CASES[value]:
			var test: Array = CASES[value][number]
			await _drive(value, number, test[0], test.slice(1))
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Campaign tower departures passed.")
	quit(int(failed))


func _check_profile() -> void:
	var slope := TestSlope.new()
	var lane := Terrain.Departures.Lane.new(Vector2.ZERO)
	slope.corridors.add(Vector2.ZERO, lane)
	Terrain.Departures.check_grade(lane, slope, 0.0)
	_check(slope.sample_height(-35, 0) - slope.sample_height(-30, 0) < 0.6, "Steep lip survived grading")
	_check(is_equal_approx(slope.sample_height(-225, 0), 11.0), "Lost the natural exit elevation")
	_check(is_equal_approx(slope.sample_height(-35, 80), 3.4), "Grading leaked outside the shoulder")


func _canyon_region(plan: Terrain.World.Plan, level: int) -> Terrain.Canyons:
	var visit := plan.for_tower(level)
	var first := visit.legs[0].tower
	var start := Terrain.Band.boundary_after(plan.for_tower(first - 1)) if first > 1 else 0.0
	var band := Terrain.Band.new(visit, start, Terrain.Band.boundary_after(visit))
	var region := Terrain.Canyons.new()
	region.position.x = -band.anchor_m
	region.campaign_band = band
	region.world_stretch = band.layout
	region.plan = Terrain.Canyons.GeneratedPlan.new(band.layout, region.width_scale)
	return region


func _check_tight_canyon() -> void:
	# Force both possible bonus sides, independent of the optional encounter roll.
	var plan := Review.Campaign.build(408)
	var region := _canyon_region(plan, 7)
	var x := -0.5 * (plan.tower_distances[5] + plan.tower_distances[6])
	for side: int in [-1, 1]:
		var lane := Terrain.Departures.bonus(Vector2(x, side * 1300.0), region, 7)
		for d in range(0, int(Terrain.World.Route.TOWER_DEPARTURE_M) + 1):
			var p := lane.site + lane.direction * d
			if region.plan.bank_distance(region.position.x - p.x, p.y) > -12.0:
				_check(false, "Seed 408, bonus 7 too close to the canyon bank")
				break
	region.free()


func _check_canyon_grades() -> void:
	# Measure both deck joints as well as the wash and jump. The blend behind
	# a bonus tower clipped the far abutment on seeds 15, 56, 62 and 101.
	var bridges := 0
	var jumps := 0
	# The last three also exercise uphill landings on banked S-bends.
	for value: int in [1, 15, 32, 47, 56, 62, 75, 80, 101, 125, 306, 438, 479]:
		var plan := Review.Campaign.build(value)
		for bonus in BonusTowerPlanner.plan(value):
			var level: int = bonus.source_level
			if plan.for_tower(level).biome != Biome.CANYONS:
				continue
			var region := _canyon_region(plan, level)
			var field := Terrain.Canyons.CourseField.new(value, region.plan)
			field.campaign_band = region.campaign_band
			var corridors := Terrain.Band.Corridors.new()
			field.campaign_band.corridors = corridors
			var request := Vector2(bonus.x_offset, bonus.z_offset)
			var lane := Terrain.Departures.bonus(request, region, level)
			corridors.add(request, lane)
			Terrain.Departures.check_grade(lane, field, region.position.x)
			for reach in region.plan.reaches:
				var g := reach.grade
				if g.bridge:
					var at := g.bridge.west
					_check(is_equal_approx(field.sample_height(-at, g.bridge.wash_z(at)), -3.0),
							"Seed %d filled an underpass" % value)
					for side: float in [-1.0, 1.0]:
						var end := at + side * g.bridge.HALF_SPAN
						var joint := field.sample_height(-end, g.bridge.upper_z(end))
						_check(absf(joint - g.bridge.DECK) < 0.5, "Seed %d cut a bridge joint" % value)
					bridges += 1
				if g.ledge_side != 0.0:
					var at := g.lip - 2.0
					var top := field.sample_height(-at, region.plan.route_z(at) + g.ledge_offset(at))
					at += 15.0
					var bottom := field.sample_height(-at, region.plan.route_z(at) + g.ledge_offset(at))
					_check(top - bottom > 11.0, "Seed %d flattened a rock jump" % value)
					jumps += 1
			region.free()
	_check(bridges >= 5 and jumps >= 4, "Lost bonus tower elevation coverage")


func _drive(value: int, number: int, biome: int, speeds: Array) -> void:
	var label := "Seed %d, Tower %d" % [value, number]
	var preview := review._preview
	var ground := preview.ground
	var tower: UpgradeTower
	for candidate: UpgradeTower in get_nodes_in_group("upgrade_tower"):
		if candidate.tower_index == number:
			tower = candidate
			break
	if not tower:
		_check(false, label + " missing tower")
		return
	var pos := tower.global_position
	var site := Vector2(pos.x, pos.z)
	var region := ground.region_at_x(pos.x)
	var actual := region.world_stretch.biome if region else Biome.DUNES
	_check(actual == biome, label + " no longer covers the intended biome")
	var heading := ground.tower_departure_direction(pos)
	var exit := PlayerRig.in_front_xz(pos, heading)
	_check(heading.is_normalized() and heading.x < -0.6, label + " invalid departure direction")
	_check(absf(exit.distance_to(site) - 25.0) < 0.02, label + " wrong release distance")
	var board := preview.rig.get_glider()
	await preview.skip_to(0, ground.transitions[0] + pos.x + 35.0, pos.z)
	await physics_frame
	await physics_frame
	if ground.spawn_progress() < 1.0 or board.global_position.distance_to(pos) > 100.0:
		_check(false, label + " missing colliders at checkpoint")
		return
	_check_surface(ground, pos, label + " after streaming")
	for speed: float in speeds:
		await _trial(label, pos, heading, speed)


func _check_surface(ground: Terrain, pos: Vector3, label: String) -> void:
	var heading := ground.tower_departure_direction(pos)
	var exit := PlayerRig.in_front_xz(pos, heading)
	for offset: float in [-12.0, 0.0, 12.0]:
		var start := exit + heading.orthogonal() * offset
		var height := ground.sample_height(start.x, start.y)
		for distance in range(1, CLEAR_M + 1):
			var p := start + heading * distance
			var next := ground.sample_height(p.x, p.y)
			if not is_finite(next) or next < -30.0 or absf(next - height) > 0.35:
				_check(false, "%s unsafe grade %d m after exit at offset %.1f" % [label, distance, offset])
				break
			height = next


func _trial(label: String, pos: Vector3, heading: Vector2, speed: float) -> void:
	var rig := review._preview.rig
	var board := rig.get_glider()
	var ground := review._preview.ground
	var state := get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	state.glider_speed_bonus = maxf(0.0, speed / GliderPhysics.flat_max_speed(true) - 1.0)
	board._charge = board.CHARGE_MAX
	board._overheat_timer = 0.0
	board.set_boost_unlocked(true)
	board.velocity = Vector3.LEFT * speed
	rig.teleport_in_front_of(pos)
	var forward := Vector3(heading.x, 0.0, heading.y)
	var start := board.global_position
	var exit := PlayerRig.in_front_xz(pos, heading)
	_check(Vector2(start.x, start.z).distance_to(exit) < 0.02, label + " wrong spawn point")
	_check(board.velocity.is_equal_approx(forward * speed), label + " wrong exit velocity")
	_check(MathUtil.yaw_forward(board.get_yaw()).dot(forward) > 0.999, label + " board facing away")
	_check(rig.get_follow_camera().get_forward_flat().dot(forward) > 0.999, label + " camera facing away")
	var travel := 0.0
	var slowest := speed
	Input.action_press("move_forward")
	if speed > 27.0:
		Input.action_press("boost")
	for tick in 720:
		await physics_frame
		travel = (board.global_position - start).dot(forward)
		var chunk := ground.chunk_at(ground._world_to_chunk(board.global_position))
		if not chunk or chunk.get_meta("collision_pending", true):
			_check(false, label + " drove without streamed collision")
			break
		slowest = minf(slowest, board.velocity.dot(forward))
		if board.is_run_ended() or travel >= CLEAR_M or paused:
			break
	Input.action_release("move_forward")
	Input.action_release("boost")
	var result := "%s at %.1f m/s drove %.1f m, minimum %.1f m/s" % [label, speed, travel, slowest]
	_check(not board.is_run_ended() and travel >= CLEAR_M and slowest >= 10.0, result)
	print(result)
