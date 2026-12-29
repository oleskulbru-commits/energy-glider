extends EnemyStreamSpawner

## F6 only. A short combat run with no campaign director, saves or shop.
const PLAYER := preload("res://scenes/player/player_rig.tscn")
const Terrain := preload("res://scripts/test/procedural_fractured_terrain.gd")
const Board := preload("res://scripts/test/fractured_wasteland_glider.gd")
const KITS := [
	[&"rifle", &"tesla"],
	[&"shotgun", &"laser", &"rocket"],
	[&"rifle", &"tesla", &"laser", &"rocket"],
]
# The baseline rifle should still one-shot an ordinary crawler.
const LEVEL := 2
const MAX_GROUND := 10
const WAVE_INTERVAL := 1.25
const DRONE_INTERVAL := 18.0

var enabled := true
var kit := 0
var kit_label := ""
var kills := 0
var _started := false
var _wave := 0
var _drone_left := 0.0
var _paused_for_map := false

@onready var upgrades: RunUpgradeState = $RunUpgradeState
@onready var health: PlayerHealth = $"../PlayerRig/PlayerHealth"


# Use the same weapon nodes, polyphonic audio, health and HUD as the campaign.
# The course already owns its specialised board and the input node.
static func install_player_systems(rig: PlayerRig) -> void:
	var source := PLAYER.instantiate()
	for part in source.get_children():
		if not rig.has_node(NodePath(part.name)):
			part.owner = null
			part.reparent(rig, false)
	source.free()


class PlateLeaper extends LeaperPill:
	func _leap_loft_m() -> float:
		# A predicted intercept can be in the void. Find the nearest rock
		# back along the leap before solving the normal ballistic arc.
		var field := _terrain as Terrain
		var aim := _leap_impact
		var steps := maxi(1, ceili(Vector2(aim.x - _leap_origin.x, aim.z - _leap_origin.z).length() / 2.0))
		for i in steps + 1:
			var point := aim.lerp(_leap_origin, float(i) / steps)
			var floor_y := field.sample_height(point.x, point.z)
			if field.lip_height(point.x, point.z) - floor_y <= Terrain.OPEN_DROP:
				_leap_impact = Vector3(point.x, floor_y - _collision_bottom_y + GROUND_CLEARANCE_M, point.z)
				break
		return super._leap_loft_m()


class PlateDrone extends MachineGunDrone:
	# The standard low pass tracks the ground, including the bottom of a
	# fissure. Keep the drone above the rim even if it locks over a gap.
	func _snap_to_cruise_height(instant: bool, delta: float = 0.016) -> void:
		var field := _terrain as Terrain
		var p := global_position
		var surface := maxf(field.lip_height(p.x, p.z), field.sample_height(p.x, p.z))
		var altitude := surface + CRUISE_HEIGHT_M
		global_position.y = altitude if instant else move_toward(p.y, altitude, HEIGHT_FOLLOW_RATE * delta)
		velocity.y = 0.0


func _ready() -> void:
	super._ready()
	# Inspect the enemies after their movement, before the next targeting scan.
	process_physics_priority = 3
	_rig.get_node("GliderHUD/TopCenter").hide()
	_equip()
	reset_encounter()


func _equip() -> void:
	upgrades.reset_run()
	var names := PackedStringArray()
	if enabled:
		# The two-weapon kit uses ricochets to keep up with the larger kits.
		if kit == 0:
			upgrades.bounce_count = 1
		for family in KITS[kit]:
			upgrades.grant_weapon(family)
			names.append(UpgradeCatalog.display_name(UpgradeCatalog.unlock_id_for(family)))
		upgrades.add_extra_projectile()
		upgrades.upgrades_changed.emit()
	kit_label = "  +  ".join(names)


func toggle() -> void:
	enabled = not enabled
	_equip()
	reset_encounter()


func cycle_kit() -> void:
	kit = (kit + 1) % KITS.size()
	_clear_shots()
	_equip()


func reset_encounter() -> void:
	clear_stream()
	_clear_shots()
	health.reset_full()
	kills = 0
	_wave = 0
	_started = false
	_spawn_cooldown = 0.0
	_drone_left = 6.0
	_rng.seed = _terrain.world_seed


func _on_run_ended() -> void:
	super._on_run_ended()
	_clear_shots()


func _world_shots() -> Array[Node3D]:
	var shots: Array[Node3D] = []
	for shot in get_parent().get_children():
		if shot is RifleBullet or shot is RocketMissile or shot is ShotgunPellet or shot is DroneMgRound:
			shots.append(shot)
	return shots


func _clear_shots() -> void:
	(_rig.get_node("AutoLaser") as AutoLaser)._abort()
	for shot in _world_shots():
		shot.queue_free()


func pause_for_map(value: bool) -> void:
	if value == _paused_for_map:
		return
	_paused_for_map = value
	visible = not value
	process_mode = PROCESS_MODE_DISABLED if value else PROCESS_MODE_INHERIT
	_rig.process_mode = process_mode
	for shot in _world_shots():
		shot.process_mode = process_mode
		shot.visible = not value


func _physics_process(delta: float) -> void:
	var board := _get_glider() as Board
	if not enabled or board.freeze or board.is_run_ended():
		return
	# Let the rider study a checkpoint before starting an encounter.
	if not _started:
		if board.get_horizontal_speed() < 2.0:
			return
		_started = true
	_cull_active(false)
	var field := _terrain as Terrain
	for unit: SwarmPill in _active:
		var p := unit.global_position
		# Ground chasers snap to the terrain. Retire falls here so they
		# can't chase along the chasm floor and reappear on the far lip.
		if p.y < field.lip_height(p.x, p.z) - Terrain.OPEN_DROP:
			unit.queue_free()
	if board.fall_depth > 0:
		return
	_spawn_cooldown -= delta
	_drone_left -= delta
	if _spawn_cooldown > 0.0:
		return
	_spawn_cooldown = WAVE_INTERVAL
	var counts := _ground_counts()
	if _active.size() < MAX_GROUND:
		if _wave % 6 == 3 and counts.z < 2:
			_spawn_ground(board, LeaperPillScene, 120.0, 175.0)
		else:
			var charger := _wave % 3 == 2 and counts.y < 2
			_spawn_ground(board, ChargerPillScene if charger else SwarmPillScene, 48.0, 78.0)
			if _wave % 2 == 0 and _active.size() < MAX_GROUND:
				_spawn_ground(board, SwarmPillScene, 60.0, 94.0)
		_wave += 1
	# The strafing drone lines up on a westbound lane before committing.
	if _drone_left <= 0.0 and _active_drones.is_empty() and _facing_xz().x < -0.5:
		_spawn_strafe(board)
		_drone_left = DRONE_INTERVAL


func _spawn_strafe(board: GliderPlayer) -> void:
	var drone := MachineGunDroneScene.instantiate() as MachineGunDrone
	drone.set_script(PlateDrone)
	add_child(drone)
	drone.global_position = _machine_gun_drone_spawn_position(board, CombatDrone.spawn_ahead_m())
	drone.configure(_terrain, board, CombatDrone.move_speed_for_drone_level(LEVEL))
	_apply_enemy_scaling(drone, LEVEL)
	drone.died.connect(_on_kill)
	_active_drones.append(drone)


func _spawn_ground(board: GliderPlayer, scene: PackedScene, near_m: float, far_m: float) -> void:
	var field := _terrain as Terrain
	var facing := _facing_xz()
	for attempt in 10:
		var offset := spawn_offset_along_facing(near_m, far_m, 22.0, _rng, facing)
		var p := board.global_position + Vector3(offset.x, 0, offset.y)
		p.y = field.sample_height(p.x, p.z)
		if field.lip_height(p.x, p.z) - p.y > Terrain.OPEN_DROP:
			continue
		if absf(field.sample_height(p.x - facing.x * 4.0, p.z - facing.z * 4.0) - p.y) > 2.0:
			continue
		if _near_tower(p):
			continue
		var unit := scene.instantiate() as SwarmPill
		if scene == LeaperPillScene:
			unit.set_script(PlateLeaper)
		add_child(unit)
		unit.global_position = p
		unit.configure(field, board, SwarmPill.move_speed_for_level(LEVEL))
		_apply_enemy_scaling(unit, LEVEL)
		unit.died.connect(_on_kill)
		_active.append(unit)
		return


func _near_tower(p: Vector3) -> bool:
	for tower: Node3D in get_tree().get_nodes_in_group("upgrade_tower"):
		if p.distance_squared_to(tower.global_position) < 18.0 * 18.0:
			return true
	return false


func _on_kill() -> void:
	kills += 1
