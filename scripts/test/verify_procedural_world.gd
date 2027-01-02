extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_world.gd
const Map := preload("res://scenes/test/procedural_world_test.tscn")
const Browser := preload("res://scripts/test/procedural_world_test.gd")
const Run := Browser.Run
const Spec := Browser.Spec
const Route := Browser.World.Route
const Dunes := preload("res://scripts/test/dunes_combat_terrain.gd")
const Badlands := preload("res://scripts/test/badlands_combat_height.gd")
const Salt := preload("res://scripts/test/salt_flats_combat_terrain.gd")
const Fractures := preload("res://scripts/test/fractured_combat_terrain.gd")
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _press(key: Key, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	event.shift_pressed = shift
	root.push_input(event)


func _run() -> void:
	var scene := Map.instantiate()
	root.add_child(scene)
	current_scene = scene
	await process_frame
	var browser := current_scene as Browser
	var initial := browser.plan
	_press(KEY_N)
	_check(browser.world_seed == initial.world_seed + 1, "Could not change seed")
	_press(KEY_N, true)
	_check(browser.world_seed == initial.world_seed, "Could not restore seed")
	await process_frame
	if "--transfers-only" not in OS.get_cmdline_user_args():
		_check_arenas()
		await _check_checkpoints(initial)
	if not failed:
		await _check_departures()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Procedural world playtest passed.")
	quit(int(failed))


func _check_arenas() -> void:
	# Two consecutive boss towers with a normal tower on either side.
	for kind in [Spec.Biome.BADLANDS, Spec.Biome.SALT_FLATS, Spec.Biome.FRACTURED_WASTELAND]:
		var visit := Route.build(7241, [Spec.new(kind, 4)], 7)[0]
		var sites := visit.boss_sites()
		_check(sites.size() == 2, "Missing boss site")
		var value := visit.seed_value
		if kind == Spec.Biome.BADLANDS:
			var badlands := Badlands.new(value, null, visit)
			for center in sites:
				_check(not badlands.course.clear_of_landmarks(center, 1.0), "Unprotected Badlands arena")
				for mesa in badlands.course.mesas:
					_check(mesa.clearance(center) >= 440.0, "Mesa in boss arena")
		elif kind == Spec.Biome.SALT_FLATS:
			var plan := Salt.Plan.new(value, visit.tower_offsets(), visit)
			var lake := Salt.CourseField.new(value, plan)
			for center in sites:
				for pier in plan.works:
					_check(pier.point.distance_to(center) >= Salt.Plan.ARENA_M, "Waterworks in boss arena")
				for i in 36:
					var p := center + Vector2.from_angle(i * TAU / 36.0) * 240.0
					_check(not plan.clear_for_rock(p, 1.0) and absf(lake.sample_height(p.x, p.y) - Salt.Field.FLOOR_M) < 0.6,
							"Uneven or obstructed Salt Flats arena")
		else:
			var plan := Fractures.Course.new(value, visit.tower_offsets(), visit)
			var field := Fractures.CourseField.new(value, plan)
			for center in sites:
				for i in 36:
					var p := center + Vector2.from_angle(i * TAU / 36.0) * 240.0
					_check(field.badlands_weight(p.x, p.y) == 0.0, "Fracture in boss arena")


func _check_checkpoints(initial: Browser.World.Plan) -> void:
	for visit in initial.stretches:
		# Exercise late checkpoints well beyond the reference courses.
		var tower := visit.legs[-1].tower
		if not await _launch(tower):
			break
		var trial: Run = current_scene.get_node("SubViewport/Course/EonDirector")
		var terrain := trial._terrain as Run.Ground
		_check(terrain.world_stretch.seed_value == visit.seed_value, "Wrong visit loaded")
		_check(terrain.run_origin.x == visit.origin_m, "Wrong campaign origin")
		_check(trial.towers.size() == visit.legs.size(), "Tower count changed")
		for i in trial.towers.size():
			var site := trial.towers[i]
			_check(site.tower_index == visit.legs[i].tower and site.position.x == -visit.legs[i].end_m, "Tower mismatch")
		_check(trial.progress.current_level == tower, "Wrong level at %d" % tower)
		_check(trial.loadout.is_open() and trial.loadout._god_mode_button.is_visible_in_tree(), "Missing loadout")
		trial.loadout._rifle_button.pressed.emit()
		trial.loadout._start_button.pressed.emit()
		for frame in 8:
			await physics_frame
		var board := trial._get_glider()
		_check(not paused and board.global_position.is_finite(), "Could not start playing")
		if terrain is Dunes:
			_check_sand_preview(terrain)
		_check(absf(board.global_position.y - terrain.sample_height(board.global_position.x, board.global_position.z)) < 8.0, "Unsafe spawn")
		print("Tower ", tower, ", biome ", visit.biome, ", player at ", board.global_position)
		_press(KEY_M)
		if not await _wait_for_map():
			break
		var browser := current_scene as Browser
		_check(browser.plan.world_seed == initial.world_seed and browser.focus_tower == tower, "Lost selection on return")


func _check_sand_preview(dunes: Dunes) -> void:
	var tint: Color = dunes._surface.get_shader_parameter("sand_tint")
	_check(not dunes._drifts.columns.is_empty(), "Dunes visit missing sand drifts")
	for mode in [1, 2, 0]:
		_press(KEY_V)
		_check(dunes._surface.get_shader_parameter("dune_preview") == mode
				and dunes._shale.get_shader_parameter("dune_preview") == mode,
				"V should change the sand and shale together")
		_check(dunes._surface.get_shader_parameter("sand_tint") == tint, "Preview recoloured the sand")


func _check_departures() -> void:
	# Force short visits in a different order. Drive the real tower reward
	# flow across both kinds of departure and check the new scene's bindings.
	var browser := current_scene as Browser
	browser.itinerary = [Spec.new(Spec.Biome.DUNES, 1), Spec.new(Spec.Biome.BADLANDS, 1),
			Spec.new(Spec.Biome.CANYONS, 1), Spec.new(Spec.Biome.SALT_FLATS, 1),
			Spec.new(Spec.Biome.FRACTURED_WASTELAND, 2), Spec.new(Spec.Biome.DUNES, 34)]
	browser._refresh()
	if not await _launch(1):
		return
	var trial: Run = current_scene.get_node("SubViewport/Course/EonDirector")
	var inventory := trial.upgrades
	trial.loadout._god_mode_button.pressed.emit()
	var god := trial.loadout._god_mode_menu
	god._weapon_checks[&"laser"].button_pressed = true
	god._upgrade_rows_by_family[&"health"].spin.value = 15
	god._start_button.pressed.emit()
	for index in [1, 2, 3, 4, 6]:
		var tower := trial.towers[-1]
		var menu := trial.get_node("../UpgradeTowerMenu") as UpgradeTowerMenu
		trial._get_glider().teleport_to(tower.global_position + Vector3(16, 3, 0), PlayerRig.SPAWN_YAW_WEST)
		for tick in 300:
			await process_frame
			if menu.is_open() and menu._reels.is_empty():
				break
		_check(menu.is_open() and paused, "Missing upgrade menu")
		if not menu.is_open():
			return
		for slot in inventory.get_offers(index).size():
			menu._on_card_pressed(slot)
			if menu._selected_slots.size() == menu._pick_limit:
				break
		for tick in 300:
			if not menu._rolling_rewards:
				break
			await process_frame
		menu._confirm_and_close(index % 2 == 0)
		print("Departing tower ", index)
		if not await _wait_for_course(current_scene, index + 1):
			return
		trial = current_scene.get_node("SubViewport/Course/EonDirector")
		_check(trial.progress.current_level == index + 1 and not paused, "Incorrect departure level")
		_check(trial.upgrades == inventory and inventory.has_laser and inventory.max_health_bonus >= 15,
				"Lost loadout or upgrades")
		_check(get_first_node_in_group("run_upgrade_state") == inventory and inventory.has_visited_this_life(index),
				"Lost campaign inventory or visit history")
		_check(not trial.loadout.is_open() and absf(trial._get_glider().global_position.x + 48.0) < 1.0, "Wrong arrival")
	_press(KEY_M)
	if await _wait_for_map():
		_check((current_scene as Browser).itinerary.size() == 6, "Lost custom itinerary")


func _launch(tower: int) -> bool:
	var browser := current_scene as Browser
	print("Launching tower ", tower)
	for button: Button in browser._visits.find_children("*", "Button", true, false):
		if button.text == "%02d" % tower:
			button.pressed.emit()
			break
	return await _wait_for_course(browser, tower)


func _wait_for_course(previous: Node, tower: int) -> bool:
	for frame in 12000:
		await process_frame
		if current_scene != null and current_scene != previous:
			var trial: Run = current_scene.get_node("SubViewport/Course/EonDirector")
			if trial.startup_complete and not trial._loading:
				return true
		OS.delay_msec(3)
	_check(false, "Timeout starting %d" % tower)
	return false


func _wait_for_map() -> bool:
	for frame in 3000:
		await process_frame
		if current_scene is Browser:
			return true
		OS.delay_msec(3)
	_check(false, "Timeout returning to map")
	return false
