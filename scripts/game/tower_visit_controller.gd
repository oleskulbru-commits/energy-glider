class_name TowerVisitController
extends Node

## Opens the upgrade menu the first time a west tower is entered within 20 m this life.
## Also heals once per tower per life: tower N restores N * 5 HP (capped at max).
## A bonus on level N uses the same heal as westbound tower N.
## The first E.O.N pickup for this run unlocks towers. Try Again keeps that unlock
## even while the E.O.N is on the ground again.

const VISIT_RADIUS_M := 20.0
const VISIT_HEAL_PER_TOWER_INDEX := 5

@export var player_rig_path: NodePath
@export var run_upgrade_state_path: NodePath
@export var menu_path: NodePath

var _rig: PlayerRig
var _state: RunUpgradeState
var _menu: UpgradeTowerMenu


func _ready() -> void:
	if player_rig_path != NodePath():
		_rig = get_node_or_null(player_rig_path) as PlayerRig
	if run_upgrade_state_path != NodePath():
		_state = get_node_or_null(run_upgrade_state_path) as RunUpgradeState
	if menu_path != NodePath():
		_menu = get_node_or_null(menu_path) as UpgradeTowerMenu


func _process(_delta: float) -> void:
	if get_tree().paused:
		return
	if _menu != null and _menu.is_open():
		return
	if _rig == null or _state == null or _menu == null:
		return
	if not can_open_upgrades(_has_collected_eon()):
		return
	var glider := _rig.get_glider()
	if glider == null or glider.is_run_ended():
		return
	var tower := find_visit_tower(get_tree(), glider.global_position)
	if tower == null:
		return
	if _state.has_visited_this_life(tower.tower_index):
		return
	_state.mark_visited_this_life(tower.tower_index)
	var restored := _apply_visit_heal(tower)
	_menu.open_for(tower, _state, _rig, restored)


func open_boss_reward(tower: UpgradeTower) -> void:
	if tower == null or _state == null or _menu == null:
		return
	if _menu.is_open():
		return
	if not can_open_upgrades(_has_collected_eon()):
		return
	if _rig != null:
		var glider := _rig.get_glider()
		if glider != null and glider.is_run_ended():
			return
	if _state.has_visited_this_life(tower.tower_index):
		return
	_state.mark_visited_this_life(tower.tower_index)
	var restored := _apply_visit_heal(tower)
	_menu.open_for(tower, _state, _rig, restored)


## True after the first E.O.N pickup this run, including after Try Again.
static func can_open_upgrades(has_collected_eon: bool) -> bool:
	return has_collected_eon


func _has_collected_eon() -> bool:
	var director := get_tree().get_first_node_in_group("eon_director")
	if director == null or not director.has_method("has_collected_eon"):
		return false
	return bool(director.has_collected_eon())


static func visit_heal_amount(tower_index: int) -> int:
	return maxi(tower_index, 0) * VISIT_HEAL_PER_TOWER_INDEX


func _apply_visit_heal(tower: UpgradeTower) -> int:
	var amount := visit_heal_amount(tower.visit_heal_level())
	if _state != null:
		amount = _state.tower_healing(amount, tower.tower_index, tower.is_bonus)
	if amount <= 0:
		return 0
	var health := _rig.get_node_or_null("PlayerHealth") as PlayerHealth if _rig != null else null
	if health == null:
		health = get_tree().get_first_node_in_group("player_health") as PlayerHealth
	if health != null:
		var before := health.current
		health.heal(amount)
		return health.current - before
	return 0


static func xz_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func find_visit_tower(tree: SceneTree, origin: Vector3) -> UpgradeTower:
	if tree == null:
		return null
	if _is_boss_blocking_upgrades(tree):
		return null
	var best: UpgradeTower = null
	var best_dist := VISIT_RADIUS_M
	for node in tree.get_nodes_in_group("upgrade_tower"):
		var tower := node as UpgradeTower
		if tower == null or not tower.is_upgrade_stop():
			continue
		if tower.is_bonus and _is_bonus_visit_locked(tree, tower):
			continue
		var dist := xz_distance(origin, tower.global_position)
		if dist <= best_dist:
			best_dist = dist
			best = tower
	return best


static func _is_bonus_visit_locked(tree: SceneTree, tower: UpgradeTower) -> bool:
	var garrison := tree.get_first_node_in_group("bonus_tower_garrison")
	if garrison == null or not garrison.has_method("is_visit_locked"):
		return false
	return bool(garrison.is_visit_locked(tower))


static func _is_boss_blocking_upgrades(tree: SceneTree) -> bool:
	var director := tree.get_first_node_in_group("boss_director")
	if director == null or not director.has_method("is_blocking_upgrades"):
		return false
	return bool(director.is_blocking_upgrades())
