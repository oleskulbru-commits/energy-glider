extends SceneTree

## godot --headless --script res://scripts/ui/verify_flight_projection.gd
const RIG := preload("res://scenes/player/player_rig.tscn")

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _run() -> void:
	var rig := RIG.instantiate() as PlayerRig
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(rig)
	await process_frame
	var hud := rig.get_node("GliderHUD") as GliderHUD
	var gauges := hud._projection
	var board := rig.get_glider()
	var camera := rig.get_follow_camera()
	var health := rig.get_node("PlayerHealth") as PlayerHealth
	var bar := board.get_node("PlayerHealthBar") as PlayerHealthBar
	gauges.preferences(1.0, false)
	camera.global_transform = Transform3D(Basis.IDENTITY, board.global_position + Vector3(0, 1, 6))
	hud._update_instruments(0.1)
	_check(gauges.visible and gauges._hp == health.current and gauges._hp_ratio == 1.0, "Health on spawn")
	_check(hud._readouts._battery == roundi(board.get_battery_ratio() * 100), "Battery on spawn")

	var rest := gauges.position
	var normal_scale := gauges.scale.x
	var height := rest.y / gauges.get_viewport_rect().size.y
	_check(height > 0.69 and height < 0.72, "Projection should start at the lower riding height")
	camera.global_position.y += 2.0
	hud._aim_active = true
	hud._update_instruments(0.5)
	_check(gauges.position.y == rest.y, "Vertical camera travel and aiming must not lift or dip the gauges")
	hud._aim_active = false
	camera.global_position.y -= 2.0
	var alpha := gauges.modulate.a
	health.invulnerable = true
	health.take_damage(3)
	_check(gauges._hit == 0.0 and gauges._hp == health.current, "Blocked damage must not disturb instruments")
	health.invulnerable = false
	health.take_damage(health.current - 8)
	hud._update_instruments(0.04)
	_check(gauges._hp == 8 and gauges._hp_ratio == health.get_ratio(), "Hit updates projected health")
	_check(gauges._left.get_shader_parameter("tint") == gauges.CRITICAL_RED, "Critical health tint")
	_check(gauges._left.get_shader_parameter("hit") > 0.0 and gauges.modulate.a == alpha,
		"Only the holographic arcs should flicker on damage")
	_check(gauges.position.y == rest.y, "Taking damage must not lower the projection")
	health.heal(28)
	_check(gauges._hp == 36 and gauges._heal > 0.0, "Healing restores health and pulses")
	_check(not bar._bg.visible and not bar._fill.visible, "Old health meshes must stay hidden")
	hud._update_instruments(2.0)
	_check(gauges._heal == 0 and gauges._left.get_shader_parameter("hit") == 0.0 and gauges.modulate.a == alpha, "Feedback expires")
	_check(gauges._left.get_shader_parameter("tint") == gauges.MINT, "Recovery clears critical tint")

	rig.get_node("GliderInput").set_locomotion_enabled(true)
	_verify_energy(hud, board)
	Input.action_press("brake")
	hud._update_instruments(0.1)
	_check(board.is_braking() and gauges._mode == "BRAKE", "The brake action must still work without STOP")
	Input.action_release("brake")
	_check(not board.is_braking(), "Releasing the brake should resume riding")
	Input.action_press("steer_right")
	hud._update_instruments(0.1)
	_check(gauges.position.x > rest.x and gauges.position.y == rest.y and gauges.rotation == 0, "Right sway only")
	Input.action_release("steer_right")
	Input.action_press("steer_left")
	hud._update_instruments(0.2)
	_check(gauges.position.x < rest.x and gauges.position.y == rest.y and gauges.rotation == 0, "Left sway only")
	gauges.preferences(1.4, true)
	health.take_damage(2)
	hud._update_instruments(0.1)
	Input.action_release("steer_left")
	_check(gauges._hp == 34 and gauges._hit == 0 and gauges.position.is_equal_approx(rest),
		"Reduced motion keeps live values without flicker or sway")
	_check(is_equal_approx(gauges.scale.x, normal_scale * 1.4), "HUD size preference")
	_verify_radar(hud)
	_verify_weapon_tray(hud)
	await _verify_biome_title(hud._readouts)

	rig.queue_free()
	await process_frame
	await process_frame
	if not _failed:
		print("Flight projection and bonus tower verification passed.")
	quit(int(_failed))


func _verify_biome_title(readouts: GliderHUD.Readouts) -> void:
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	var title := readouts.biome_title
	var dunes := PackedStringArray(["Dunes", "Drifts"])
	var salt := PackedStringArray(["Salt Flats", "Shoreline"])
	var flats := PackedStringArray(["Salt Flats", "Mirror Flats"])
	title.observe(PackedStringArray(["Dunes", "Crescents"]))
	title.observe(dunes)
	_check(not title.is_processing() and not title.announcing and not title._chime.playing,
			"Spawn and subregions should be quiet")
	title.observe(salt)
	title._process(0.14)
	_check(title.location == dunes and title.self_modulate.a > 0 and title.self_modulate.a < 1,
			"The old region must fade before the next one appears")
	title.observe(dunes)
	title._process(0.5)
	_check(not title.is_processing() and not title.announcing and not title._chime.playing
			and title.self_modulate.a == 1, "Brief crossing failed to restore the compass quietly")
	title.observe(salt)
	title._process(0.3)
	_check(title.location == dunes and is_zero_approx(title.self_modulate.a)
			and not title._chime.playing, "Compass revealed the next biome too early")
	title._process(0.06)
	_check(title.announcing and title.location == salt and title.place == "Terra Sirenum",
			"Missing first Salt Flats arrival")
	_check(title._chime.playing and title._chime.bus == &"UI" and title._chime.volume_db == -9.0
			and title._chime.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "Arrival sound mix or playback")
	audio.track(title)
	title.observe(flats)
	title._process(title.DURATION)
	_check(not title.announcing and title.location == flats and is_zero_approx(title.self_modulate.a),
			"Compass must stay hidden until the reveal finishes")
	title._process(0.25)
	_check(title.self_modulate.a > 0 and title.self_modulate.a < 1, "Missing compass fade-in")
	title._process(0.5)
	_check(not title.is_processing() and title.self_modulate.a == 1, "Compass did not settle")
	title.observe(dunes, 1)
	title._process(title.SETTLE_SEC)
	_check(title.announcing and title.place == "Abalos Undae", "Missing second Dunes name")
	audio.track(title)
	title.observe(salt)
	title._process(title.SETTLE_SEC)
	_check(title.place == "Terra Sirenum", "Backtracking changed the place name")
	audio.track(title)
	title.reset()
	title.observe(salt)
	_check(not title.announcing and not title.is_processing() and not title._chime.playing,
			"Retry carried an arrival forward")
	_check(await audio.wait_for_release(self), "Biome audio survived reset")


func _verify_weapon_tray(hud: GliderHUD) -> void:
	var state := RunUpgradeState.new()
	root.add_child(state)
	hud._connect_weapon_tray()
	var tray := hud._readouts
	state.grant_weapon(&"rocket")
	state._apply_upgrade(UpgradeCatalog.ID_EXTRA_PROJECTILE)
	_check(tray._weapons.size() == 1 and tray._weapons[0].label == "LVL 1",
		"An extra projectile must not change the weapon level")
	var launcher := tray._weapons[0]
	var rocket := UpgradeCatalog.encode_weapon_offer(&"rocket_common", &"damage_common", &"attack_speed_common")
	state._apply_upgrade(StringName(rocket))
	_check(tray._weapons[0].label == "LVL 2" and tray._weapons[0].symbol == launcher.symbol
		and tray._weapons[0].accent != launcher.accent, "Leveling up should recolor the same weapon symbol")
	for family in [&"rifle", &"tesla", &"shotgun"]:
		state.grant_weapon(family)
	for i in 4:
		state._raise_weapon_level(&"tesla")
	var legendary := tray._weapons[2]
	for i in 5:
		state._raise_weapon_level(&"tesla")
	_check(tray._weapons.size() == 4 and tray._weapons[2].label == "LVL 10"
		and tray._weapons[2].symbol == legendary.symbol and tray._weapons[2].accent == legendary.accent,
		"Four weapons must keep their order and show levels beyond the last color tier")
	var columns := [&"rifle", &"shotgun", &"rocket", &"laser", &"tesla"]
	var cell := tray.WeaponReadout.SYMBOLS.get_size() / Vector2(columns.size(), 2)
	for i in columns.size():
		var family: StringName = columns[i]
		state.grant_starter(family)
		var item := tray._weapons[0]
		_check(tray._weapons.size() == 1 and item.symbol.has_area()
			and item.symbol == Rect2(Vector2(i * cell.x, 0), cell), "Wrong HUD symbol for " + String(family))
	state.reset_run()
	_check(tray._weapons.is_empty(), "New game must clear the weapon tray")
	state.queue_free()


func _verify_energy(hud: GliderHUD, board: GliderPlayer) -> void:
	var gauges := hud._projection
	var drive := gauges._right
	var cycle := DayNightCycle.new()
	board._day_night = cycle
	board._charge = 0.17
	board._overheat_timer = board.THRUSTER_OVERHEAT_DURATION
	hud._update_instruments(0.1)
	_check(gauges._charge == 17 and gauges._mode == "COOLING", "Thruster charge and cooldown")
	_check(drive.get_shader_parameter("cooling") == 0.0, "Cooldown starts empty")
	board._update_overheat(board.THRUSTER_OVERHEAT_DURATION * 0.5)
	hud._update_instruments(0.1)
	_check(drive.get_shader_parameter("cooling") == 0.5 and drive.get_shader_parameter("solar_head") == -1.0,
		"Overheat takes priority over sunlight")
	_check(is_equal_approx(drive.get_shader_parameter("fill"), 0.17), "Cooling must not inflate charge")
	board._update_overheat(board.THRUSTER_OVERHEAT_DURATION * 0.5)
	hud._update_instruments(0.3)
	var head: float = drive.get_shader_parameter("solar_head")
	hud._update_instruments(0.3)
	_check(drive.get_shader_parameter("cooling") == -1.0 and head > 0 and drive.get_shader_parameter("solar_head") > head,
		"The solar glint should advance even between charge percentage changes")
	Input.action_press("boost")
	hud._update_instruments(0.1)
	_check(gauges._mode == "BOOST" and drive.get_shader_parameter("solar_head") == -1.0, "No sunlight while boosting")
	Input.action_release("boost")
	cycle.time_normalized = 0.9
	board._battery = 1.0
	board._update_charge(0.2)
	hud._update_instruments(0.2)
	_check(board.get_charge_ratio() > 0.17 and drive.get_shader_parameter("solar_head") == -1.0,
		"Night battery transfer must not look like solar charging")
	cycle.time_normalized = 0.2
	gauges.preferences(1.0, true)
	hud._update_instruments(0.2)
	_check(is_equal_approx(drive.get_shader_parameter("solar_head"), board.get_charge_ratio()),
		"Reduced motion holds the glint at the charge level")
	gauges.preferences(1.0, false)
	var readouts := hud._readouts
	var icon := gauges._charge_icon
	var corner := readouts._charge_icon
	readouts.preferences(1.0, false)
	board._battery = 0.0
	board._charge = board.CHARGE_MAX * 0.999
	hud._update_instruments(0.1)
	_check(gauges._charge == 99 and gauges._mode.is_empty() and not readouts._solar,
		"Nearly full boost must not signal battery charging early")
	board._charge = board.CHARGE_MAX
	hud._update_instruments(0.1)
	_check(gauges._charge == 100 and gauges._mode == "CHARGING" and icon.visible and corner.visible
			and icon.self_modulate.a == corner.self_modulate.a and readouts._solar
			and readouts._battery == 0 and drive.get_shader_parameter("solar_head") == -1.0
			and drive.get_shader_parameter("tint") == gauges.ICE,
		"Show battery charging beside full boost even before the first bar fills")
	Input.action_press("brake")
	var before_brake := corner.self_modulate.a
	hud._update_instruments(0.1)
	_check(gauges._mode == "BRAKE" and not icon.visible and readouts._solar
			and corner.visible and corner.self_modulate.a != before_brake,
		"Braking hides the rider's icon while the corner battery keeps pulsing")
	Input.action_release("brake")
	hud._update_instruments(0.1)
	_check(icon.visible and icon.self_modulate.a == corner.self_modulate.a,
		"The rider's icon rejoins the current pulse after braking")
	cycle.time_normalized = 0.9
	hud._update_instruments(0.1)
	_check(gauges._mode.is_empty() and not icon.visible and not corner.visible and not readouts._solar,
		"Full boost at night is not charging")
	cycle.time_normalized = 0.2
	board._battery = board.BATTERY_MAX * 0.62
	hud._update_instruments(0.1)
	_check(gauges._mode == "CHARGING" and readouts._solar, "Both indicators return in sunlight")
	var fill := readouts._battery_fill.material as ShaderMaterial
	var start: float = fill.get_shader_parameter("pulse_phase")
	var bright := icon.self_modulate.a
	var gauge_alpha := gauges.modulate.a
	hud._update_instruments(readouts.CHARGE_PULSE_SEC * 0.5)
	_check(start >= 0.0 and is_equal_approx(fill.get_shader_parameter("pulse_phase"), start + 0.5),
		"Charging wave advances between percentage changes")
	_check(icon.visible and icon.self_modulate.a >= 0.8 and icon.self_modulate.a < bright
			and icon.self_modulate.a == corner.self_modulate.a and gauges.modulate.a == gauge_alpha,
		"Both charging icons dim together without dimming the gauge")
	hud._update_instruments(readouts.CHARGE_PULSE_SEC * 0.5)
	_check(is_equal_approx(fill.get_shader_parameter("pulse_phase"), start)
			and is_equal_approx(icon.self_modulate.a, bright) and corner.self_modulate.a == icon.self_modulate.a,
		"Both icons and the charging wave loop together")
	gauges.preferences(1.0, true)
	readouts.preferences(1.0, true)
	hud._update_instruments(0.5)
	_check(readouts._solar and gauges._mode == "CHARGING" and fill.get_shader_parameter("pulse_phase") == -1.0
			and icon.visible and corner.visible and icon.self_modulate.a == 1.0 and corner.self_modulate.a == 1.0,
		"Reduced motion keeps both icons and bars steady")
	gauges.preferences(1.0, false)
	readouts.preferences(1.0, false)
	hud._update_instruments(readouts.CHARGE_PULSE_SEC * 0.5)
	_check(fill.get_shader_parameter("pulse_phase") == 0.5 and icon.self_modulate.a < bright,
		"Charging wave and icon restart when motion is enabled")
	board._battery = board.BATTERY_MAX * 0.999
	hud._update_instruments(0.1)
	_check(readouts._battery == 99 and gauges._mode == "CHARGING", "Reserve 100% until charging finishes")
	board._battery = board.BATTERY_MAX
	hud._update_instruments(0.1)
	_check(readouts._battery == 100 and not readouts._solar and gauges._mode.is_empty()
			and drive.get_shader_parameter("solar_head") == -1.0, "Both stores full")
	_check(fill.get_shader_parameter("pulse_phase") == -1.0 and not icon.visible and not corner.visible,
		"A full battery stops pulsing immediately")
	board._day_night = null
	cycle.free()


func _verify_radar(hud: GliderHUD) -> void:
	var radar := hud._radar
	var entry := BonusTowerPlanner.plan(42)[0]
	hud._bonus_radar_entry = entry
	radar.ping(false)
	_check(radar.visible and not radar._north and radar._range.is_empty(), "Ping reveals only the bearing")
	hud._begin_bonus_radar_scan()
	hud._bonus_radar_failed = false
	hud._update_bonus_radar(GliderHUD.BONUS_RADAR_SCAN_SEC)
	_check(not radar._range.is_empty() and not radar._attacker.is_empty() and not radar._reward.is_empty(),
		"Successful scan should reveal range, attacker and upgrade count")
	hud._update_bonus_radar(GliderHUD.BONUS_RADAR_HOLD_SEC)
	_check(radar.visible and radar._pinned and hud._bonus_objective_index == entry.tower_index,
		"Results collapse to the matching objective")
	hud._clear_bonus_radar_pings()
	_check(not radar.visible and hud._bonus_objective_index < 0, "Retry must clear a pinned result")
	radar.ping(true)
	radar.report(42, entry, true)
	radar.pin()
	_check(radar._north and radar._range.is_empty() and radar._attacker.is_empty() and radar._reward.is_empty(),
		"Failed scans must not disclose the previous tower's information")
