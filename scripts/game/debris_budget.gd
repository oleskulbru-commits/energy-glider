class_name DebrisBudget
extends Node

## World-scoped budgets for physics debris and transient combat visuals.

enum Priority { NORMAL, CRIT, KILL, DEATH_BURST }
enum Flash { MERGED, BILLBOARD, FULL }

## A secondary explosion is 6.6 m wide. Only combine substantially overlapping flashes.
const MERGE_RADIUS := 2.5
const FULL_FLASHES := 4
const MAX_FLASHES := 16
const MAX_SCORCHES := 64

const MAX_ACTIVE := 24
const MAX_SPAWN_PER_FRAME := 4
const MAX_SPAWN_PER_SECOND := 12
const RESERVE_FOR_KILL := 8

const _PHYSICS_DEBRIS_GROUP := &"physics_debris"
const _BUDGET_GROUP := &"debris_budget"

## Keep inactive nodes attached to this world. Never take a slot from a
## playing effect, which would let an earlier timer stop its replacement.
class EffectPool:
	var limit: int
	var active := 0
	var _idle: Array[Node3D] = []

	func _init(capacity: int) -> void:
		limit = capacity

	func has_idle() -> bool:
		return not _idle.is_empty()

	func acquire(parent: Node, make: Callable, reserve := 0) -> Node3D:
		if active >= limit - reserve:
			return null
		var effect: Node3D
		if _idle.is_empty():
			effect = make.call()
			parent.add_child(effect)
			effect.tree_exiting.connect(_discard.bind(effect), CONNECT_ONE_SHOT)
		else:
			effect = _idle.pop_back()
			effect.show()
		active += 1
		return effect

	func release(effect: Node3D) -> void:
		active -= 1
		effect.hide()
		_idle.append(effect)

	func _discard(effect: Node3D) -> void:
		if _idle.has(effect):
			_idle.erase(effect)
		else:
			active -= 1


var sparks := EffectPool.new(64)
var numbers := EffectPool.new(128)
var chain_lights := EffectPool.new(12)
var chain_billboards := EffectPool.new(32)
# These limits only bound retained emitters. Overflow still plays once.
var chain_embers := EffectPool.new(16)
var _dust_pools: Dictionary[int, EffectPool] = {}

var _entries: Array[Dictionary] = []
var _spawned_this_frame := 0
var _spawned_this_second := 0
var _second_timer := 0.0
var _flash_frame := -1
var _flashes: Array[Vector3] = []
var _chain_lights: Array[OmniLight3D] = []
var _base_energy := 0.0
var _scorches: Array[Node3D] = []


func dust_pool(preset: int) -> EffectPool:
	if not _dust_pools.has(preset):
		_dust_pools[preset] = EffectPool.new(96)
	return _dust_pools[preset]


func _ready() -> void:
	add_to_group(_BUDGET_GROUP)


func _physics_process(delta: float) -> void:
	_spawned_this_frame = 0
	_second_timer += delta
	if _second_timer >= 1.0:
		_second_timer = 0.0
		_spawned_this_second = 0
	_prune_invalid()


static func find_in_tree(tree: SceneTree) -> DebrisBudget:
	if tree == null:
		return null
	return tree.get_first_node_in_group(_BUDGET_GROUP) as DebrisBudget


func active_count() -> int:
	_prune_invalid()
	return _entries.size()


func reset() -> void:
	_flashes.clear()
	_chain_lights.clear()
	_entries.clear()
	_spawned_this_frame = 0
	_spawned_this_second = 0
	_second_timer = 0.0


## Visuals only. The combat queue always resolves every blast and every hit.
func request_chain_flash(center: Vector3) -> Flash:
	var frame := Engine.get_process_frames()
	if frame != _flash_frame:
		_flash_frame = frame
		_flashes.clear()
		_chain_lights.clear()
	if _flashes.size() >= MAX_FLASHES:
		return Flash.MERGED
	for other in _flashes:
		if center.distance_squared_to(other) < MERGE_RADIUS * MERGE_RADIUS:
			return Flash.MERGED
	_flashes.append(center)
	return Flash.FULL if _flashes.size() <= FULL_FLASHES else Flash.BILLBOARD


func register_chain_light(light: OmniLight3D) -> void:
	_base_energy = light.light_energy
	_chain_lights.append(light)


## Redirect some of a secondary blast's light to nearby flashes from the
## same frame. Cap the peak to avoid washing out the sand under a dense pack.
func share_chain_light(center: Vector3) -> void:
	for light in _chain_lights:
		if not is_instance_valid(light):
			continue
		var dist_sq := center.distance_squared_to(light.global_position)
		var falloff := maxf(0.0, 1.0 - dist_sq / 100.0)
		light.light_energy = minf(_base_energy * 2.5, light.light_energy + _base_energy * 0.25 * falloff)


func register_scorch(effect: Node3D) -> void:
	if _scorches.size() >= MAX_SCORCHES:
		var oldest: Node3D = _scorches.pop_front()
		oldest.queue_free()
	_scorches.append(effect)
	effect.tree_exiting.connect(_forget_scorch.bind(effect), CONNECT_ONE_SHOT)


func _forget_scorch(effect: Node3D) -> void:
	_scorches.erase(effect)


func request_spawn(count: int, priority: Priority) -> int:
	if count <= 0:
		return 0
	var allowed := mini(count, _rate_limit_remaining())
	if allowed <= 0:
		return 0

	_prune_invalid()
	var room := _room_for_priority(priority)
	if room < allowed:
		_evict_for(priority, allowed - room)
		room = _room_for_priority(priority)

	allowed = mini(allowed, room)
	if allowed > 0:
		_spawned_this_frame += allowed
		_spawned_this_second += allowed
	return allowed


func register(body: RigidBody3D, priority: Priority) -> void:
	if body == null:
		return
	body.add_to_group(_PHYSICS_DEBRIS_GROUP)
	_entries.append({
		"body": body,
		"priority": priority,
		"spawn_time": Time.get_ticks_msec(),
	})
	if not body.tree_exited.is_connected(_on_body_exited):
		body.tree_exited.connect(_on_body_exited.bind(body))


func _on_body_exited(body: Node) -> void:
	for i in range(_entries.size() - 1, -1, -1):
		if _entries[i].get("body") == body:
			_entries.remove_at(i)
			return


func _prune_invalid() -> void:
	for i in range(_entries.size() - 1, -1, -1):
		var body: RigidBody3D = _entries[i].get("body")
		if body == null or not is_instance_valid(body):
			_entries.remove_at(i)


func _rate_limit_remaining() -> int:
	var frame_room := MAX_SPAWN_PER_FRAME - _spawned_this_frame
	var second_room := MAX_SPAWN_PER_SECOND - _spawned_this_second
	return maxi(mini(frame_room, second_room), 0)


func _room_for_priority(priority: Priority) -> int:
	var cap := MAX_ACTIVE
	if not _is_high_priority(priority):
		cap -= RESERVE_FOR_KILL
	return maxi(cap - _entries.size(), 0)


func _is_high_priority(priority: Priority) -> bool:
	return priority == Priority.KILL or priority == Priority.DEATH_BURST


func _evict_for(priority: Priority, need: int) -> void:
	if need <= 0 or not _is_high_priority(priority):
		return
	var freed := 0
	for evict_priority in [Priority.NORMAL, Priority.CRIT]:
		while freed < need:
			var idx := _oldest_entry_index(evict_priority)
			if idx < 0:
				break
			var body: RigidBody3D = _entries[idx].get("body")
			_entries.remove_at(idx)
			if body != null and is_instance_valid(body):
				body.queue_free()
			freed += 1


func _oldest_entry_index(priority: Priority) -> int:
	var best_idx := -1
	var best_time := INF
	for i in _entries.size():
		if int(_entries[i].get("priority", Priority.NORMAL)) != priority:
			continue
		var spawn_time: float = _entries[i].get("spawn_time", 0.0)
		if spawn_time < best_time:
			best_time = spawn_time
			best_idx = i
	return best_idx
