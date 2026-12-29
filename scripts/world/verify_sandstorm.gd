extends SceneTree

## godot --headless --max-fps 90 --script res://scripts/world/verify_sandstorm.gd
var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _check_compass(bar: CompassBar) -> void:
	var heading := bar.yaw_rad
	bar.update_signal(0.1, 0.6, 0.0, false)
	_check(absf(bar._error_deg) < 2.0 and bar.tracker_signal == 1.0, "Approach guidance")
	bar.update_signal(0.25, 1.0, 1.0, false)
	_check(absf(bar._error_deg) > 90.0 and bar._hide_markers, "Impact spin")
	bar.update_signal(3.35, 1.0, 1.0, false)
	_check(bar.tracker_signal == 0.0 and bar.yaw_rad == heading, "Dropout preserves real heading")
	bar.update_signal(1.0, 1.0, 1.0, false)
	_check(bar.tracker_signal == 1.0, "Beacon returns during storm")
	bar.update_signal(0.1, 1.0, 1.0, true)
	_check(bar._error_deg == 0.0 and bar._hide_markers, "Reduced motion avoids spin")
	bar.update_signal(0.1, 0.0, 0.0, false)
	_check(bar._error_deg == 0.0 and not bar._hide_markers and bar.self_modulate.a == 1.0, "Compass recovery")


func _check_push(storm: GliderPlayer.Sandstorm) -> void:
	var point := storm.global_position
	point.y = 20.0
	var direction := storm.global_basis.x
	var previous_age := storm._age
	storm._age = 0.0
	var steady := storm.push_velocity(point, false, 0.0)
	_check(storm.push_velocity(point, false, 0.0, 0.5).is_equal_approx(steady * 0.5), "Half steady push")
	_check(storm.push_velocity(point, false, 0.0, 1.0).is_zero_approx(), "No steady push")
	storm._age = 0.4
	var gust := storm.push_velocity(point, false, 0.0) - steady
	_check(gust.length() > 0.0 and storm.push_velocity(point, false, 0.0, 1.0).is_equal_approx(gust), "Full gust")
	storm._age = previous_age
	var speed := storm.push_velocity(point, false, 0.0).length()
	_check(is_equal_approx(speed, clampf(speed, 15.6, 26.0)), "Ground wind range")
	_check(storm.push_velocity(point, false, 1.0).is_equal_approx(direction * speed * 0.4), "Brake resistance")
	_check(storm.push_velocity(point, true, 0.0).is_equal_approx(direction * speed * 1.25), "Airborne drift")
	var edge := point + direction * 241.0
	var partial := storm.push_velocity(edge, false, 0.0).length()
	_check(partial > 0.0 and partial < speed, "Wind ramps at storm edge")
	_check(storm.push_velocity(point - direction * 2500.0, false, 0.0).is_zero_approx(), "Release wind in wake")


func _check_sizes(storm: GliderPlayer.Sandstorm) -> void:
	var counts := {}
	for roll in 100:
		var index := GliderPlayer.Sandstorm.size_for_roll(roll)
		counts[index] = counts.get(index, 0) + 1
	_check(counts == {0: 30, 1: 30, 2: 20, 3: 15, 4: 5}, "Storm weights")
	var entry := storm.to_global(Vector3(239.5, -235.0, 0.0))
	for index in 5:
		var seconds: int = [18, 24, 32, 40, 50][index]
		storm._set_size(index)
		var exit := entry - storm.global_basis.x * seconds * GliderPlayer.Sandstorm.SPEED
		_check(absf(storm.exposure(entry) - 0.5) < 0.001, "Fixed storm front")
		_check(absf(storm.exposure(exit) - 0.5) < 0.001, "Storm duration %s" % seconds)


func _check_lightning(wall: GliderPlayer.Sandstorm) -> void:
	const Bolt = preload("res://scripts/world/storm_lightning.gd")
	var bolt := wall._lightning as Bolt
	var counts := {}
	bolt._rng.seed = 17
	for roll in 100:
		var band := Bolt.band_for_roll(roll)
		counts[band] = counts.get(band, 0) + 1
		for origin in [Vector3.ZERO, Vector3(230, 0, 1400), Vector3(-620, 0, -1400)]:
			var point := bolt._sample_band(origin, band, 1600.0, 630.5)
			var radius := point.distance_to(origin)
			_check(radius >= band.x and radius <= band.y, "Lightning stays in the selected band")
	_check(counts == {Vector2(0, 40): 25, Vector2(40, 200): 40, Vector2(200, 1500): 35}, "Strike odds")
	# Pick a repeatable nearby roll for the spatial audio and timing checks.
	for seed_value in 100:
		bolt._rng.seed = seed_value
		if bolt._rng.randi_range(0, 99) < 25:
			bolt._rng.seed = seed_value
			break
	bolt._next = 0.0
	wall._process(0.0)
	var target := bolt._target
	wall._process(0.49)
	_check(bolt._pending and bolt._elapsed > 0.5, "No discharge before half a second")
	wall._process(0.011)
	_check(not bolt._pending and bolt._target == target and bolt._elapsed == 0.0, "Fixed world strike after delay")


func _run() -> void:
	var world := preload("res://scenes/game_world.tscn").instantiate()
	root.add_child(world)
	for i in 65:
		await process_frame
	world.get_node("WeaponSelectMenu")._close()
	world.get_node("PlayerRig").teleport_in_front_of(Vector3.ZERO)
	for i in 24:
		await process_frame

	var field := world.get_node("SandstormField")
	const Field = preload("res://scripts/world/sandstorm_field.gd")
	var counts := {}
	for roll in 100:
		_check(Field.eligible(roll, false, 1, 0) == (roll < 5), "Normal storm odds")
		_check(Field.eligible(roll, true, 12, 6) == (roll < 10), "Recovery storm odds")
		_check(not Field.eligible(roll, true, 11, 6), "Five quiet levels")
		_check(not Field.is_wrath(roll, false), "Wrath requires EON recovery")
		_check(Field.is_wrath(roll, true) == (roll < 20), "Wrath share during recovery")
		var direction := Field.travel_direction(roll)
		counts[direction] = counts.get(direction, 0) + 1
	_check(counts == {Vector3.RIGHT: 50, Vector3.FORWARD: 20, Vector3.BACK: 20, Vector3.LEFT: 10}, "Source weights")
	var point := Field.predict(Vector3.RIGHT * 1197.0, Vector3.LEFT, 26.6, 45.0)
	_check(point.length() < 0.001, "Intercept at normal cruise")
	_check(not world.has_node("Sandstorm"), "No preview before collecting EON")
	const Tunnel = preload("res://scripts/vfx/wind_tunnel.gd")
	const Funnels = preload("res://scripts/world/whirlwind_field.gd")
	var event := Funnels.Encounter.new()
	event.first = 450.0
	event.last = 600.0
	event.count = 3
	field._funnels._spawn(event, Vector2.ZERO)
	var route := Tunnel.Route.new(Vector2(-100, 0), Vector2(-220, 0))
	var tunnel := Tunnel.new()
	field._tunnels.add_child(tunnel)
	tunnel.build(world.get_node("TerrainManager"), route)
	field._tunnels._live[route] = tunnel
	_check(tunnel.is_in_group("wind_tunnels") and get_nodes_in_group("active_whirlwinds").size() == 3, "Weather fixture")
	field._spawn(point, Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(19.0)), 33.21, 0)
	var storm := world.get_node("Sandstorm")
	_check(storm._howl == null, "Ordinary storms have no Wrath howl")
	_check(field._funnels.storm_active and field._tunnels.storm_active, "Suppress competing weather")
	field._tunnels.refresh(Vector2.ZERO)
	_check(field._tunnels._live.is_empty() and field._tunnels._swept.has(route), "Remove active routes")
	_check(get_nodes_in_group("active_whirlwinds").is_empty() and not tunnel.is_in_group("wind_tunnels"), "Stop wind forces")
	_check_compass(world.get_node("PlayerRig/GliderHUD/%CompassBar") as CompassBar)
	var board := world.get_node("PlayerRig/Glider") as GliderPlayer
	var spawner := world.get_node("EnemyStreamSpawner") as EnemyStreamSpawner
	var health := get_first_node_in_group("player_health")
	var enemy := preload("res://scenes/enemies/crawler/charger_pill.tscn").instantiate() as SwarmPill
	world.add_child(enemy)
	enemy.configure(world.get_node("TerrainManager"), board, 10.0)
	enemy.set_physics_process(false)
	storm.set_process(false)
	_check_sizes(storm)
	for step in range(5):
		var front := step * 225.0
		var tint: float = storm.core_tint(front, 900.0 - front)
		_check(is_equal_approx(tint, [0.0, 0.5, 1.0, 0.5, 0.0][step]), "Storm depth tint")
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	for age in [2.0, 37.0, 94.0]:
		var inside := is_equal_approx(age, 37.0)
		storm._age = age
		storm._process(0.0)
		board._charge = 0.0
		board._update_charge(1.0)
		var expected := GliderPlayer.CHARGE_SOLAR_RECHARGE * (0.1 if inside else 1.0)
		_check(is_equal_approx(board._charge, expected), "Unexpected solar charge at %s" % age)
		spawner._spawn_cooldown = 2.0
		spawner._physics_process(1.0)
		_check(is_equal_approx(spawner._spawn_cooldown, 1.75 if inside else 1.0), "Spawn rate")
		enemy.global_position = board.global_position + Vector3.RIGHT * 5.0
		enemy.velocity = Vector3.RIGHT
		_check(enemy._shelter_from_storm(0.1) == inside, "Enemy shelter at %s" % age)
		if inside:
			_check_push(storm)
			_check(enemy.velocity.is_zero_approx(), "Charger should stop")
			_check(storm._gale.playing and storm._impact.playing, "Storm audio should be active")
			audio.track(storm)
			enemy.global_position = board.global_position
			var before: int = health.current
			for i in 90:
				enemy._physics_process(1.0 / 60.0)
			_check(before - health.current == roundi(enemy.contact_damage * 0.5), "One half-damage hit")
	enemy.queue_free()
	# Keep the rider in the core at matching speed until the storm expires.
	var entry_time: float = storm._entered_at
	_check(entry_time == 37.0, "First entry starts lifetime")
	for index in 5:
		storm._set_size(index)
		var limit: float = [64, 64, 64, 80, 100][index]
		for remaining: float in [10.0, 5.0, 1.0]:
			storm._age = entry_time + limit - remaining
			storm._origin = Vector3(0, 255, 0) - storm.global_basis.x * ((storm._age - storm.lead_seconds) * 50.0 - 239.5)
			storm._process(0.0)
			_check(is_equal_approx(storm.exposure(Vector3.ZERO), smoothstep(0.0, 10.0, remaining)), "Lifetime fade")
	storm._age = entry_time + 100.0
	storm._process(0.0)
	_check(storm.is_queued_for_deletion(), "Riding the storm cannot extend its lifetime")
	for i in 150:
		await process_frame
	_check(not field._funnels.storm_active and not field._tunnels.storm_active, "Weather resumes after passage")
	field._last_storm = 0
	field._spawn(board.global_position, Vector3.RIGHT, 35.0, 0, true)
	_check(field._last_storm > 0, "Wrath starts the shared storm cooldown")
	field._wall._age = 40.0
	_check_lightning(field._wall)
	_check(field._wall._howl.playing, "Wrath howl starts")
	var reports: Array[Node] = field._wall.find_children("*", "AudioStreamPlayer3D", false, false)
	_check(reports.size() == 1, "Nearby flash has one immediate crack")
	await create_timer(0.25).timeout
	reports = field._wall.find_children("*", "AudioStreamPlayer3D", false, false)
	_check(reports.size() == 2, "Delayed thunder follows the crack")
	var wrath := field._wall as GliderPlayer.Sandstorm
	var weather_bus := wrath._weather_bus
	_check(wrath._chime.playing and wrath._howl.bus == weather_bus, "Opening cue and isolated Wrath mix")
	wrath._update_opening(2.5)
	var pos := board.global_position
	var local := wrath.to_local(pos)
	var centre := local.z - (wrath._passage_center(wrath.FRONT_M - local.x) - wrath._opening_z)
	wrath._opening_z = centre + wrath.PASSAGE_RADIUS + 1.0
	var full_push := wrath.push_velocity(pos, false, 0.0)
	var full_drift := wrath.crosswind(pos, Vector3.BACK)
	wrath._opening_z = centre
	for side in [-1.0, 1.0]:
		var aim := pos + wrath.global_basis.z * float(side) * 5.0
		var contact := wrath.intercept_lightning(aim)
		_check(is_equal_approx(wrath.to_local(contact).z - local.z, float(side) * wrath.PASSAGE_RADIUS), "Lightning caught on nearest curtain")
		_check(wrath._passage_material.get_shader_parameter("strike_side") == side, "Only the struck curtain responds")
		var outside := pos + wrath.global_basis.z * float(side) * 30.0
		_check(wrath.intercept_lightning(outside) == outside, "Outside lightning keeps its target")
	wrath._mix_grace(0.5)
	_check(wrath._haven.playing and wrath._haven.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Looping passage ambience")
	_check(wrath._haven.bus == &"SFX" and wrath._muffle.cutoff_hz < 500.0, "Only the storm is muffled")
	_check(wrath._chime.playing and wrath._chime.pitch_scale < 0.7, "Lower entry chime")
	_check(wrath.exposure(pos) >= 0.5 and wrath.rider_exposure(pos) == 0.0, "Passage shelters only the rider")
	_check(wrath.interference(pos) == 0.0, "Compass restored")
	_check(wrath.push_velocity(pos, false, 0.0).is_equal_approx(full_push * 0.2), "Passage retains light wind")
	_check(is_equal_approx(wrath.crosswind(pos, Vector3.BACK), full_drift * 0.2), "Passage reduces steering drift")
	health.current = 50
	wrath._tick_damage(2.0)
	wrath._on_bolt(PackedVector3Array([pos + Vector3.UP * 30.0, pos, pos + Vector3.DOWN]))
	_check(health.current == 50, "Passage blocks attrition and direct lightning")
	board._charge = 0.0
	board._update_charge(1.0)
	_check(board._charge > 0.0 and board._solar_multiplier() == 1.0, "Passage restores solar charging")
	wrath._opening_z = centre - wrath.PASSAGE_RADIUS - 1.0
	wrath._mix_grace(0.7)
	_check(wrath._muffle.cutoff_hz > 19000.0, "Storm returns outside the passage")
	_check(wrath.interference(pos) > 0.0 and wrath.rider_exposure(pos) >= 0.5, "Leaving restores compass disruption")
	board._charge = 0.0
	board._update_charge(1.0)
	_check(board._charge == 0.0 and not board.is_solar_charging(), "Wrath shuts down solar charging")
	board._charge = board.CHARGE_MAX
	board._battery = 0.0
	board._update_charge(1.0)
	_check(board._battery == 0.0, "Wrath stops battery charging")
	health.current = 50
	field._wall._damage_time = 0.0
	field._wall._tick_damage(0.75)
	_check(health.current == 50, "No early damage")
	field._wall._tick_damage(1.25)
	_check(health.current == 48, "One damage per second")
	field._wall._on_bolt(PackedVector3Array([pos + Vector3(4, 30, 0), pos + Vector3(4, -1, 0)]))
	_check(health.current == 48, "Lightning near miss")
	field._wall._on_bolt(PackedVector3Array([pos + Vector3.UP * 30.0, pos, pos + Vector3.DOWN]))
	_check(health.current >= 8 and health.current <= 23, "One lightning hit per bolt")
	audio.track(field._wall)
	var cycle := world.get_node("DayNightCycle") as DayNightCycle
	_check(cycle.storm_dust > 0.0, "Storm active before tower rest")
	paused = true
	world.get_node("UpgradeTowerMenu")._wait_until_dawn()
	_check(field._wall == null and GliderPlayer.Sandstorm.at(board) == null, "Rest removes the wall immediately")
	_check(AudioServer.get_bus_index(weather_bus) == -1, "Rest releases the Wrath audio bus")
	_check(cycle.storm_shadow == 0.0 and cycle.storm_dust == 0.0, "Dawn clears storm lighting")
	_check(not field._funnels.storm_active and not field._tunnels.storm_active, "Rest restores weather spawning")
	field._spawn(board.global_position, Vector3.RIGHT, 35.0, 0, true)
	_check(not field._wall.wrath, "A second Wrath becomes an ordinary storm even after resting")
	field._wall._age = 20.0
	field._wall._process(0.0)
	_check(field._wall._passage_material == null, "Ordinary storms have no passage")
	field._on_time_skip()
	field._on_eon_collected()
	field._spawn(board.global_position, Vector3.RIGHT, 35.0, 0, true)
	_check(field._wall.wrath, "EON pickup restores Wrath eligibility")
	field._wall._age = 20.0
	field._wall._process(0.0)
	_check(field._wall._passage_material != null, "The next recovery's Wrath also opens a passage")
	field._on_time_skip()
	paused = false

	# Free every scene audio owner before waiting on the mixer's real-time clock.
	audio.track(world)
	world.free()
	_check(await audio.wait_for_release(self), "Audio playback survived world teardown")
	if not _failed:
		print("Sandstorm verification passed.")
	quit(int(_failed))
