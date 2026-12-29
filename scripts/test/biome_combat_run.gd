@abstract
extends EonDirector

## Shortcuts and retries are local to this F6 scene. Skip the opening pickup,
## weapon history and campaign save. Combat uses the regular player rig.
const Ground := preload("res://scripts/test/biome_preview_terrain.gd")
const Tower := preload("res://scenes/world/upgrade_tower.tscn")
const Hud := preload("res://scripts/ui/flight_hud_style.gd")
const Warmup := preload("res://scripts/vfx/combat_warmup.gd")

## Shortcut numbers are local to the test. Actual towers retain campaign IDs.
@export_range(1, 40) var start_tower := 1
@onready var enemies: EnemyStreamSpawner = $"../EnemyStreamSpawner"
@onready var boss: BossDirector = $"../BossDirector"
@onready var stats: RunDamageStats = $"../RunDamageStats"
@onready var upgrades: RunUpgradeState = $"../RunUpgradeState"
@onready var loadout: WeaponSelectMenu = $"../WeaponSelectMenu"
@onready var progress: LevelProgress = $"../LevelProgress"
@onready var loading: Control = $"../TestUI/Loading"
@onready var tips: Label = $"../TestUI/Controls/Hint"

var towers: Array[UpgradeTower] = []
var first_tower_index := 1
var _loading := true


@abstract func _tower_sites() -> Array[Vector2]
@abstract func _route_z(west: float) -> float


func _boot() -> void:
	# Let the player rig finish setting up its normal spawn before moving it.
	get_tree().paused = true
	$"../DayNightCycle".set_process(false)
	var visit := (_terrain as Ground).world_stretch
	if visit:
		first_tower_index = visit.legs[0].tower
	Hud.lettering(tips, 19, Hud.WHITE)
	Hud.lettering($"../TestUI/Loading/Label", 26, Hud.GOLD)
	tips.get_parent().add_theme_stylebox_override("panel", Hud.plate(Hud.GOLD, 14, 6))
	for point in _tower_sites():
		var tower := Tower.instantiate() as UpgradeTower
		tower.position = Vector3(point.x, 0.0, point.y)
		tower.tower_index = towers.size() + first_tower_index
		get_parent().add_child(tower)
		towers.append(tower)
	start_tower = clampi(start_tower, 1, towers.size())
	_connect_player()
	_connect_level_progress()
	await get_tree().process_frame
	if visit:
		# Apply progression after PlayerRig has requested its local spawn.
		_terrain.run_origin.x = visit.origin_m
	if visit and start_tower == 1:
		# Enter on the departure side of the preceding tower. A checkpoint
		# just before the next tower can skip several kilometres of terrain.
		await _start_at_distance(48.0)
	else:
		await _start_at(start_tower)


func _unhandled_key_input(event: InputEvent) -> void:
	if _loading or not event.pressed or event.is_echo() or get_tree().paused:
		return
	if event.keycode >= KEY_1 and event.keycode <= KEY_9 and event.keycode - KEY_1 < towers.size():
		_start_at(event.keycode - KEY_1 + 1)
	elif event.keycode == KEY_0 and towers.size() >= 10:
		_start_at(10)
	elif event.keycode == KEY_R:
		_start_at(_checkpoint())
	elif event.keycode == KEY_H:
		tips.get_parent().visible = not tips.get_parent().visible
	elif event.keycode == KEY_L:
		# A quick way to put the late-game weapons under load at any tower.
		for family in [&"tesla", &"laser", &"rocket", &"rifle"]:
			upgrades.grant_weapon(family)
	else:
		return
	get_viewport().set_input_as_handled()


func _checkpoint() -> int:
	return clampi(progress.get_current_level() - first_tower_index + 1, 1, towers.size())


func course_complete() -> bool:
	if towers.is_empty():
		return false
	var last := towers[-1].tower_index
	return boss.is_defeated(last) if BossDirector.is_boss_tower(last) else upgrades.has_visited_this_life(last)


func _start_at(number: int) -> void:
	var lead := 320.0 if number == 1 else 520.0
	await _start_at_distance(-towers[number - 1].position.x - lead)


func _start_at_distance(west: float) -> void:
	_loading = true
	loading.show()
	get_tree().paused = true
	_cancel_death_timers()
	awaiting_death_choice = false
	enemies.clear_stream()
	boss._defeated.clear()
	# A later encounter requires all earlier bosses, including those outside
	# the test, to be defeated. Rebuild that state on every checkpoint jump.
	var target := maxi(first_tower_index, LevelLayout.level_at_world_x(-west, _terrain.run_origin.x))
	for index in BossDirector.BOSS_TOWER_INDEXES:
		if index < target:
			boss._defeated[index] = true
	(_rig.get_node("AutoLaser") as AutoLaser)._abort()
	for child in get_parent().get_children():
		if child is DroneRocket or child is DroneMgRound or child is DroneLaserBlast \
				or child is RifleBullet or child is RocketMissile or child is ShotgunPellet:
			child.queue_free()
	stats.reset()
	furthest_west = 0.0
	integrity = INTEGRITY_START
	var glider := _get_glider()
	glider.freeze = true
	var z := _route_z(west)
	var yaw := atan2(-36.0, _route_z(west + 36.0) - z)
	var point := Vector3(-west, _terrain.sample_height(-west, z) + GliderPhysics.BASE_HEIGHT, z)
	glider.teleport_to(point, yaw)
	_terrain.ensure_loaded_at(point)
	if not startup_complete:
		await Warmup.run(get_viewport())
	# TerrainManager streams while paused. Never spawn into a stale grid.
	await get_tree().process_frame
	while not (_terrain as Ground).course_ready():
		await get_tree().process_frame
	for tower in towers:
		tower.snap_to_terrain()
	glider.reset_for_respawn()
	_rig.get_node("PlayerHealth").reset_full()
	var camera := _rig.get_follow_camera()
	camera.reset_follow_state()
	camera.snap_follow_yaw(yaw)
	_rig.snap_camera_now()
	progress._refresh_level()
	if startup_complete:
		# The picker listens for new attempts and skips existing loadouts.
		attempt_started.emit()
	else:
		loadout.open()
	_on_eon_collected()
	enemies._grace_left = 1.25
	startup_complete = true
	loading.hide()
	glider.freeze = false
	_loading = false
	if not loadout.is_open():
		get_tree().paused = false
		_rig.capture_look_mouse()


func _sync_next_tower_label(level: int = -1) -> void:
	var target := progress.get_current_level() if level < 1 else level
	next_upgrade_tower_label = str(clampi(target, first_tower_index, first_tower_index + towers.size() - 1))


func _soft_retry() -> void:
	_start_at(_checkpoint())


func request_restart() -> void:
	upgrades.reset_run()
	_start_at(start_tower)


func _save_distance() -> void:
	# Checkpoint jumps must not count toward the player's personal best.
	pass
