extends "res://scripts/test/verify_canyons_combat.gd"

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyon_contacts.gd
const Board := preload("res://scripts/test/badlands_glider.gd")
const Effects := preload("res://scripts/player/player_effects.gd")
var board: Board
var hits: Array[float] = []
var slides := 0
var sounds: Array[StringName] = []
var effects: Effects


func _run() -> void:
	GameSettings.preferences["shake"] = true
	var scene := SCENE.instantiate()
	root.add_child(scene)
	current_scene = scene
	trial = scene.get_node("SubViewport/Course/EonDirector")
	if await _loaded():
		for system in ["TowerVisitController", "BossDirector", "EnemyStreamSpawner", "PlayerRig/GliderHUD"]:
			trial.get_node("../" + system).process_mode = Node.PROCESS_MODE_DISABLED
		board = trial._rig.get_glider()
		board.wall_contact.connect(_contact)
		effects = trial._rig.get_node("PlayerEffects")
		effects._audio.cue_started.connect(func(key): sounds.append(key))
		var pad := trial.towers[0].position
		await trial._start_at_distance(-pad.x - 22.0)
		# Allow top-speed tests without the normal starter loadout's 34.6 m/s cap.
		trial.upgrades.glider_speed_bonus = 2.0
		await physics_frame
		await _check_angles(Vector3(pad.x + 18.0, 8.0, 0))
		await _check_bridge()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Canyon contact verification passed.")
	quit(int(failed))


func _contact(_point: Vector3, _normal: Vector3, speed: float, slide: Vector3, _steel: bool) -> void:
	if speed > 0.0:
		hits.append(speed)
	if slide.length() > 3.0:
		slides += 1


func _launch(p: Vector3, speed: Vector3) -> void:
	board.teleport_to(p, atan2(speed.x, speed.z))
	board.linear_velocity = speed
	hits.clear()
	sounds.clear()
	slides = 0


func _check_angles(origin: Vector3) -> void:
	# Isolate approach angle on the level tower pad with the normal board,
	# input, hover springs, camera and feedback running in the test scene.
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1, 9, 50)
	wall.add_child(shape)
	wall.add_to_group(&"canyon_solid")
	board.get_parent().get_parent().add_child(wall)
	wall.global_position = origin + Vector3(-0.5, 3, 0)
	await physics_frame
	var health := trial._rig.get_node("PlayerHealth") as PlayerHealth
	var hp := health.current
	for speed: Vector3 in [Vector3(-4, 0, 40), Vector3(-16, 0, 30), Vector3(-42, 0, 0), Vector3(-95, 0, 0)]:
		_launch(origin + Vector3(1.5, 0.75, -10), speed)
		var peak := 0.0
		var nearest := INF
		var shake := 0.0
		var lean := 0.0
		var grinding := false
		var audio := false
		for i in 25:
			await physics_frame
			shake = maxf(shake, trial._rig.get_follow_camera().get_impact_trauma())
			lean = maxf(lean, board._rider_motion._recoil.length())
			grinding = grinding or (effects._contacts.grind != null and effects._contacts.grind.emitting)
			audio = audio or board.get_node("HoverboardAudio/Scrape").playing
			peak = maxf(peak, board.global_position.y - origin.y)
			nearest = minf(nearest, board.global_position.x - origin.x)
		print("Approach ", speed, " exit ", board.velocity, " hits ", hits, " slide ticks ", slides, " peak ", peak, " nearest ", nearest)
		_check(nearest > 0.3 and peak < 1.5, "Wall penetration or launch at %s" % speed)
		_check(health.current == hp, "Environmental hit changed HP")
		if speed.x == -4:
			_check(hits.is_empty() and slides > 0 and board.velocity.z > 35.0, "A brush should carry speed")
			_check(grinding and audio and not sounds.has(&"rock_impact"), "Scrape loop or sparks missing")
		else:
			_check(hits.size() == 1 and absf(hits[0] + speed.x) < 3.0, "Impact must use closing speed once")
			_check(sounds.count(&"rock_impact") == 1 and not sounds.has(&"steel_impact"), "Wrong impact sound")
			_check(lean > 0.01 and shake > 0.0 and effects._contacts.sparks.direction.x > 0.5, "Missing rider, camera or spark response")
			if speed.z > 0:
				_check(board.velocity.z > 19.0 and board.velocity.z < 30.0, "Glancing blow lost the slide")
			else:
				_check(effects._contacts.chips != null and effects._contacts.chips.direction.x > 0.5, "Missing stone chips")
				_check(board.get_horizontal_speed() < 6.0, "Hard crash bounced or slid away")
	_check(not effects._contacts.grind.emitting and not board.get_node("HoverboardAudio/Scrape").playing, "Scrape survived separation")
	await _check_escape(origin, wall)
	# The same sensor must ignore shields and unrelated solid bodies.
	wall.remove_from_group(&"canyon_solid")
	_launch(origin + Vector3(1.5, 0.75, -10), Vector3.LEFT * 32)
	for i in 10:
		await physics_frame
	_check(hits.is_empty() and slides == 0, "Unrelated contact reported as a cliff")
	wall.add_to_group(&"canyon_solid")
	shape.shape.size = Vector3(8, 4, 12)
	wall.global_position = origin + Vector3.UP * 2.0
	await physics_frame
	_launch(origin + Vector3.UP * 7, Vector3.DOWN * 11)
	board._state = GliderPlayer.State.GLIDING
	for tick in 50:
		await physics_frame
	var gap := board.global_position.y - origin.y - 4.0
	print("Rock top hover ", gap)
	_check(board.is_grounded() and gap > 0.4 and gap < 1.1 and hits.is_empty(), "Rock top did not support the board")
	board.linear_velocity = Vector3.BACK * 20
	var takeoff := INF
	for tick in 30:
		await physics_frame
		if board.is_gliding() and is_inf(takeoff):
			takeoff = board.velocity.y
	print("Rock exit ", board.global_position - origin, " lift at edge ", takeoff, " end velocity ", board.velocity)
	_check(board.is_gliding() and takeoff <= 0.2 and board._wall.top == Vector3.INF,
			"Leaving a raised rock should release hover support without a kick")
	wall.queue_free()


func _check_escape(origin: Vector3, wall: StaticBody3D) -> void:
	# Driving into a raked bank must not function as a second jump,
	# even with the thruster held against it after the first impact.
	wall.rotation.z = deg_to_rad(24.0)
	wall.global_position = origin + Vector3(-0.55, 0.75, 0)
	_launch(origin + Vector3(3.0, 0.75, -10), Vector3.LEFT * 46)
	board.set_boost_unlocked(true)
	Input.action_press("move_forward")
	Input.action_press("boost")
	var peak := 0.0
	for tick in 55:
		await physics_frame
		peak = maxf(peak, board.global_position.y - origin.y)
	print("Held boost against slope, peak ", peak, " hits ", hits, " speed ", board.velocity)
	_check(board.is_boost_active() and peak < 1.5 and hits.size() == 1, "Held boost launched or repeated a crash")
	Input.action_press("steer_left")
	for tick in 72:
		await physics_frame
	for action in ["move_forward", "boost", "steer_left"]:
		Input.action_release(action)
	print("Steering recovery ", board.velocity)
	_check(board.velocity.z > 5.0 and board.global_position.y - origin.y < 1.5, "Steering did not recover")
	wall.rotation.z = 0.0
	wall.global_position = origin + Vector3(-0.5, 3, 0)


func _check_bridge() -> void:
	for span in trial.terrain.plan.spans:
		var crossing := span.crossing
		if not crossing:
			continue
		await trial._start_at_distance(crossing.west)
		await physics_frame
		var at := Vector3(-crossing.west, 0.0, crossing.bend)
		var space := board.get_world_3d().direct_space_state
		var roof := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 4, at + Vector3.UP * crossing.DECK, 1))
		_check(not roof.is_empty(), "Missing streamed bridge underside")
		if roof.is_empty():
			return
		var roof_y: float = roof.position.y
		_launch(at + Vector3.UP * (roof_y - 3.5), Vector3.UP * 21.0)
		board._state = GliderPlayer.State.GLIDING
		var highest := 0.0
		for tick in 20:
			await physics_frame
			highest = maxf(highest, board.global_position.y)
			_check(not board._on_bridge, "Jump below the span snapped to its deck")
		print("Roof clearance ", roof_y - highest, " hits ", hits)
		_check(roof_y - highest >= 1.6 and hits.size() == 1 and board.velocity.y <= 0, "Missed the underside or caught the mast")
		_launch(at + Vector3.UP * (crossing.DECK + 3.5), Vector3.DOWN * 13.0)
		board._state = GliderPlayer.State.GLIDING
		for tick in 35:
			await physics_frame
		_check(board._on_bridge and board.is_grounded() and hits.is_empty(), "Deck landing registered as a wall")
		var wave := board._landing_wave
		_check(wave.visible and is_equal_approx(wave.global_position.y, crossing.DECK),
				"Hard landing dust should stay on the bridge above the wash")
		for tick in 20:
			await physics_frame
		var bed := trial.terrain.sample_height(at.x, at.z)
		_launch(at + Vector3.UP * (bed + 4.0), Vector3(-30.0, -18.9, 0.0))
		board._state = GliderPlayer.State.GLIDING
		for tick in 20:
			await physics_frame
		_check(board.is_grounded() and not board._on_bridge and wave.visible
				and absf(wave.global_position.y - bed) < 0.3,
				"Hard landing below the bridge should kick up a ring on the wash")
		var dust := board.get_node("HoverDust") as HoverDust
		var spray := dust._particles.process_material as ParticleProcessMaterial
		var origin := wave.global_position
		var width := spray.emission_box_extents.x
		_check(dust._particles.emitting and dust.global_position.distance_to(origin) > 2.0
				and width > dust._footprint.x + 0.3, "Spray should widen under the moving board during compression")
		for tick in 30:
			await physics_frame
		_check(wave.visible and wave.global_position.is_equal_approx(origin)
				and spray.emission_box_extents.x < width and spray.scale_max > dust._scale_max_base,
				"Spray should taper while the first ring hangs over the landing site")
		for tick in 36:
			await physics_frame
		_check(not wave.visible and is_equal_approx(spray.scale_max, dust._scale_max_base),
				"Landing spray should return to cruise size after recovery")
		await _check_banks(crossing)
		return
	_check(false, "Default playtest is missing its rideable span")


func _check_banks(crossing: Board.Crossing) -> void:
	var space := board.get_world_3d().direct_space_state
	# Find an actual exposed shelf beside the approach. The ray originates
	# in the wash so buried detail cannot make this check pass.
	for step in range(80, 176, 2):
		var west := crossing.west - step
		var z := crossing.wash_z(west)
		var floor_y := trial.terrain.sample_height(-west, z)
		for lift: float in [4, 7, 10, 13]:
			var from := Vector3(-west, floor_y + lift, z)
			var ray := PhysicsRayQueryParameters3D.create(from, from + Vector3.BACK * signf(crossing.bend) * 30.0, 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or hit.collider.name != &"BankCollision" or absf(hit.normal.y) > 0.45:
				continue
			var travel := Vector3.BACK * signf(crossing.bend)
			_launch(hit.position - travel * 3.0, travel * 32.0)
			board._state = GliderPlayer.State.GLIDING
			var peak := 0.0
			for tick in 15:
				await physics_frame
				peak = maxf(peak, board.velocity.y)
			print("Exposed sandstone ", hit.position, " hits ", hits, " peak ascent ", peak)
			_check(not hits.is_empty() and peak < 4.0, "Missed exposed rock or launched off its side")
			return
	_check(false, "No solid rock beside the approach")
