extends SceneTree

const Tower := preload("res://scenes/world/upgrade_tower.tscn")
const Hangar := preload("res://scenes/world/home_tower.tscn")
const Lighting := preload("res://scripts/world/tower_floodlights.gd")

var _failed := false


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _spawn(parent: Node, index: int) -> Lighting:
	var tower := Tower.instantiate() as UpgradeTower
	parent.add_child(tower)
	# Same initialization order as OutpostSpawner.
	tower.tower_index = index
	tower.is_home = index == 0
	return tower.get_node("Floodlights")


func _check_lit(rig: Lighting, count: int, label: String) -> void:
	_check(rig.get_node("Beacon").visible == (count > 0), label + ": wrong beacon state")
	for i in rig._lights.size():
		var lit := i < count
		var light := rig._lights[i]
		_check(light.is_visible_in_tree() == lit, label + ": wrong lamp state")
		_check(light.get_node("Dust").is_visible_in_tree() == lit, label + ": detached dust shaft")


func _run() -> void:
	var clock := DayNightCycle.new()
	clock.day_phase_sec = 8.0
	clock.night_phase_sec = 8.0
	clock.start_offset_sec = 4.0
	root.add_child(clock)
	clock.set_process(false)
	var rig := _spawn(root, 1)
	var home := _spawn(root, 0)
	var solis := Hangar.instantiate() as UpgradeTower
	root.add_child(solis)
	var hangar_lights := solis.get_node("Floodlights") as Lighting
	var title := SubViewport.new()
	root.add_child(title)
	var backdrop := _spawn(title, 1)
	await process_frame
	_check(rig._lights.size() == 4, "Each upgrade tower needs four floodlights")
	_check(hangar_lights._lights.size() == 4 and not solis.is_upgrade_stop(), "Solis lighting or role changed")
	_check_lit(hangar_lights, 0, "Hangar by day")
	for i in rig._lights.size():
		var light := rig._lights[i]
		var ray := -light.global_basis.z
		var origin := light.global_position
		var target := origin + ray * (-origin.y / ray.y)
		var edge := target.normalized() * AntennaState.HUB_RADIUS_M
		var previous := rig._lights[i - 1].global_position
		_check(origin.is_equal_approx(previous.rotated(Vector3.UP, PI / 2.0)), "Unevenly spaced lamps")
		_check(ray.y < 0.0 and target.length() > Lighting.OutpostVisual.LEG_RADIUS, "Light hits a leg")
		_check(
			origin.distance_to(edge) < light.spot_range and ray.angle_to(edge - origin) < deg_to_rad(light.spot_angle),
			"Light should reach the hub edge"
		)
		_check(light.distance_fade_enabled, "Distant towers must fade out the ground lights")
	_check_lit(rig, 0, "Day")
	clock._process(4.1)
	var sequence := rig._sequence
	if sequence == null:
		push_error("Dusk should start the switch-on sequence")
		quit(1)
		return
	sequence.custom_step(0.01)
	_check_lit(rig, 1, "Dusk")
	sequence.custom_step(Lighting.SWITCH_INTERVAL)
	_check_lit(rig, 2, "Stagger")
	clock.skip_to_dawn()
	_check(not sequence.is_valid(), "Waiting until dawn must cancel delayed switches")
	_check_lit(rig, 0, "Skipped dawn")
	_check_lit(hangar_lights, 0, "Hangar at skipped dawn")
	clock._process(4.1)
	rig._sequence.custom_step(1.0)
	hangar_lights._sequence.custom_step(1.0)
	_check_lit(hangar_lights, 4, "Hangar at night")
	var late := _spawn(root, 2)
	await process_frame
	_check_lit(rig, 4, "Night")
	_check(late._lights.size() == 4, "Towers added at night must mount the lamps")
	_check_lit(late, 4, "Spawn at night")
	_check(home._lights.is_empty() and not home.get_node("Beacon").visible, "Home is not an upgrade stop")
	_check(backdrop._lights.is_empty() and not backdrop.get_node("Beacon").visible, "Run clock leaked into title")
	clock._process(8.0)
	_check_lit(rig, 0, "Natural dawn")
	_check_lit(hangar_lights, 0, "Hangar at dawn")
	_check_lit(late, 0, "Natural dawn after spawning at night")
	if not _failed:
		print("Tower lighting verification passed.")
	quit(1 if _failed else 0)
