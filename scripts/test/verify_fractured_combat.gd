extends "res://scripts/test/verify_procedural_fractured.gd"

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_fractured_combat.gd
var _fired := {}
var _encountered := {}


func _verify_course() -> void:
	var scene := Fixture.fractured(true)
	root.add_child(scene)
	current_scene = scene
	_course = scene.get_node("SubViewport/Course")
	_terrain = _course.terrain as Terrain
	await _wait_for_load()
	var combat := _course._combat
	_check(combat.enabled and combat.kit == 0, "Missing starter kit")
	_check(combat._active.is_empty(), "Attacked before moving")
	combat.child_entered_tree.connect(_track_enemy)
	var rig := _course.rig
	rig.get_node("AutoRifle").fired.connect(func(_shot, _speed): _fired.rifle = true)
	rig.get_node("AutoTesla").struck.connect(func(_hops, _crit): _fired.tesla = true)
	rig.get_node("AutoShotgun").fired.connect(func(_follow, _crit): _fired.shotgun = true)
	rig.get_node("AutoLaser").beam_started.connect(func(_beam): _fired.laser = true)
	rig.get_node("AutoRocket").launched.connect(func(_rocket): _fired.rocket = true)
	await _ride(185)
	_check(not combat._active.is_empty(), "No ground enemies")
	var position := _course.glider.global_position
	var hp := combat.health.get_current()
	var cooldown := combat._spawn_cooldown
	_press(KEY_M)
	await _wait_for_load()
	for tick in 30:
		await physics_frame
	_check(_terrain.surveying and not _course._flight_hud.visible, "Map has combat HUD")
	_check(combat._spawn_cooldown == cooldown and combat.health.get_current() == hp, "Map ran combat")
	_check(position.is_equal_approx(_course.glider.global_position), "Moved during map")
	_press(KEY_M)
	await _wait_for_load()
	await _ride(330)
	_check(combat.kills > 0 and _fired.has_all(["rifle", "tesla"]), "Starter weapons did not engage")
	_check(_encountered.has_all(["crawler", "charger", "leaper", "drone"]), "Missing enemy type")

	_press(KEY_4)
	await _wait_for_load()
	_check(combat.kills == 0 and combat._active.is_empty(), "Checkpoint kept a wave")
	_press(KEY_V)
	await _ride(280)
	_check(_fired.has_all(["shotgun", "laser", "rocket"]), "Second kit did not fire")
	_press(KEY_V)
	_check(combat.upgrades.owned_weapon_ids().size() == 4, "Missing four-weapon kit")
	_press(KEY_B)
	await _ride(45)
	_check(not combat.enabled and combat.upgrades.owned_weapon_ids().is_empty(), "Still armed")
	_check(get_nodes_in_group("swarm_pill").is_empty() and combat._world_shots().is_empty(), "Stale combat")
	# A straight run at the fork can already be below the lip, where M is locked.
	_press(KEY_6)
	await _wait_for_load()
	_press(KEY_M)
	await _wait_for_load()
	_check(_terrain.surveying, "Map unavailable from the tower")
	_press(KEY_N)
	await scene_changed
	_course = current_scene.get_node("SubViewport/Course")
	_terrain = _course.terrain as Terrain
	await _wait_for_load()
	combat = _course._combat
	_check(_terrain.surveying and not combat.enabled and combat.kit == 2, "Seed change lost settings")
	_press(KEY_M)
	await _wait_for_load()
	_press(KEY_B)
	_check(combat.upgrades.owned_weapon_ids().size() == 4, "Loadout not restored")
	combat.health.take_damage(1000)
	for tick in 3:
		await physics_frame
	_check(_course._fall.visible and _course.glider.is_run_ended(), "Missing combat death")
	_press(KEY_7)
	await _wait_for_load()
	_check(not _course._fall.visible and not _course.glider.is_run_ended(), "Failed combat retry")
	_check(combat.health.get_current() == combat.health.get_max(), "Missing retry health")
	await _check_ramps()
	print("Fractured combat checked  ", _encountered.keys(), "  ", _fired.keys())


func _track_enemy(enemy: Node) -> void:
	if enemy is MachineGunDrone:
		_encountered.drone = true
	elif enemy is LeaperPill:
		_encountered.leaper = true
	elif enemy is ChargerPill:
		_encountered.charger = true
	elif enemy is SwarmPill:
		_encountered.crawler = true


func _ride(frames: int) -> void:
	Input.action_press("move_forward")
	for tick in frames:
		await physics_frame
	Input.action_release("move_forward")
