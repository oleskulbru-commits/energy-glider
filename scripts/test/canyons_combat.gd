extends Node3D

## The campaign spreads enemies around the player's heading. Here the next
## few metres can be a cliff, so place each pack along the chosen channel.
const Terrain := preload("res://scripts/test/canyons_terrain.gd")
const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const CHARGER := preload("res://scenes/enemies/crawler/charger_pill.tscn")
const LEAPER := preload("res://scenes/enemies/leaper_pill.tscn")
const PACK_SPACING := 105.0

@onready var terrain: Terrain = $"../TerrainManager"
@onready var glider: GliderPlayer = $"../PlayerRig/Glider"
@onready var health: PlayerHealth = $"../PlayerRig/PlayerHealth"
@onready var rifle: AutoRifle = $"../PlayerRig/AutoRifle"
@onready var sounds: EnemyAudio = $"../PlayerRig/EnemyAudio"
var _next_west := 0.0
var _pack := 0


func _ready() -> void:
	# No upgrade shops in the course. Give the rifle enough time for a
	# second burst before a pack passes the rider at cruising speed.
	var upgrades: RunUpgradeState = $"../RunUpgradeState"
	upgrades.grant_starter(UpgradeCatalog.FAMILY_RIFLE)
	upgrades.add_extra_projectile()
	upgrades.attack_speed_reduction = 0.35
	glider.run_ended.connect(_clear)


func reset() -> void:
	_clear()
	health.reset_full()
	rifle._cooldown = 0.0
	rifle._burst_remaining = 0
	rifle._burst_gap = 0.0
	rifle.get_node("RifleAudio").stop()
	sounds._silence()
	_next_west = 0.0
	_pack = 0


func _clear() -> void:
	for enemy in get_children():
		enemy.queue_free()
	for shot in get_tree().get_nodes_in_group(WeaponTargeting.RETICLE_SOURCES):
		if shot is RifleBullet:
			shot.queue_free()


func set_active(active: bool) -> void:
	visible = active
	process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	rifle.process_mode = process_mode
	sounds.process_mode = process_mode
	# Tracers are added to the world by the weapon, outside this subtree.
	for shot in get_tree().get_nodes_in_group(WeaponTargeting.RETICLE_SOURCES):
		if shot is RifleBullet:
			shot.process_mode = process_mode
			shot.visible = active


func _physics_process(_delta: float) -> void:
	if glider.is_run_ended():
		return
	var p := glider.global_position
	var west := -p.x
	if west < _next_west:
		return
	var plan := terrain.plan_at(p.z)
	var reach := plan.reach_at(west)
	# Keep the towers clear and give a stationary player a finite encounter.
	if west < reach.start or west > reach.finish - 65.0 or plan.bank_distance(west, p.z) > 0.0:
		return
	var inside := absf(p.z - plan.route_z(west, true)) < absf(p.z - plan.route_z(west))
	var flank := 1.0 if _pack % 2 == 0 else -1.0
	_spawn(CRAWLER, plan, inside, west + 46.0, -5.0 * flank)
	_spawn(CRAWLER, plan, inside, west + 56.0, 5.0 * flank)
	if _pack % 2 == 1:
		_spawn(LEAPER, plan, inside, minf(west + 145.0, reach.finish), 0.0)
	else:
		# Make the rider read the charge across the bend instead of always
		# meeting a charger head-on on the centre line.
		_spawn(CHARGER, plan, inside, west + 65.0, 5.5 if _pack % 4 < 2 else -5.5)
	_next_west = west + PACK_SPACING
	_pack += 1


func _spawn(scene: PackedScene, plan: Terrain.Plan, inside: bool, west: float, side: float) -> void:
	var bug := scene.instantiate() as SwarmPill
	add_child(bug)
	bug.global_position = Vector3(-west, 0.0, plan.route_z(west, inside) + side)
	bug.configure(terrain, glider)
