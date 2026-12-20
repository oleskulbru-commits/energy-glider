extends RefCounted

enum Kind { CRAWLER, LEAPER, CHARGER, GUN, LASER, MISSILE }

const SCENES := [
	preload("res://scenes/enemies/crawler/swarm_pill.tscn"),
	preload("res://scenes/enemies/leaper_pill.tscn"),
	preload("res://scenes/enemies/crawler/charger_pill.tscn"),
	preload("res://scenes/enemies/rebel_drones/machine_gun_drone.tscn"),
	preload("res://scenes/enemies/rebel_drones/laser_drone.tscn"),
	preload("res://scenes/enemies/rebel_drones/missile_drone.tscn"),
]
const WEIGHTS := [40, 20, 15, 8, 7, 5]
const SPAWN_RANGE := 500.0
const ENCOUNTER_RANGE := 180.0

var encountered := {}
var level := 1
var units: Array[SwarmPill] = []
var deployed := false


static func kind_of(enemy: Node) -> int:
	# Only exact enemy scripts qualify. Bosses and their parts also extend SwarmPill.
	return [SwarmPill, LeaperPill, ChargerPill, MachineGunDrone, LaserDrone, MissileDrone].find(enemy.get_script())


func observe(tree: SceneTree, player: Vector3) -> void:
	if encountered.size() == SCENES.size():
		return
	for enemy in tree.get_nodes_in_group("swarm_pill"):
		var kind := kind_of(enemy)
		if kind < 0 or encountered.has(kind) or not enemy.is_visible_in_tree():
			continue
		if enemy.global_position.distance_squared_to(player) <= ENCOUNTER_RANGE * ENCOUNTER_RANGE:
			encountered[kind] = true


func size_for_level() -> int:
	return 12 + 2 * clampi(level, 1, 40)


func composition() -> Array[int]:
	var counts: Array[int] = []
	counts.resize(SCENES.size())
	var weight := 0
	for kind in SCENES.size():
		if encountered.has(kind) or (encountered.is_empty() and kind == Kind.CRAWLER):
			counts[kind] = 1
			weight += WEIGHTS[kind]
	# Give each remaining slot to the most underrepresented eligible type.
	var total := size_for_level()
	for slot in range(maxi(1, encountered.size()), total):
		var best := -1
		var deficit := -INF
		for kind in SCENES.size():
			if counts[kind] == 0:
				continue
			var score: int = total * WEIGHTS[kind] - counts[kind] * weight
			if score > deficit:
				deficit = score
				best = kind
		counts[best] += 1
	return counts


func deploy(parent: Node, terrain: TerrainManager, player: Node3D, eon: Node3D) -> void:
	if deployed:
		return
	deployed = true
	var counts := composition()
	var radius := 5.0 + sqrt(float(size_for_level()))
	var middle := counts[Kind.LEAPER] + counts[Kind.CHARGER]
	var air := counts[Kind.GUN] + counts[Kind.LASER] + counts[Kind.MISSILE]
	var ground_index := 0
	var air_index := 0
	for kind in counts.size():
		for i in counts[kind]:
			var offset: Vector3
			match kind:
				Kind.CRAWLER:
					# Golden angle spreads attackers across the inner disk.
					var r := lerpf(3.0, radius, sqrt(float(i) / counts[kind]))
					offset = Vector3.RIGHT.rotated(Vector3.UP, i * 2.399963) * r
				Kind.LEAPER, Kind.CHARGER:
					var angle := TAU * ground_index / middle
					offset = Vector3.RIGHT.rotated(Vector3.UP, angle) * (radius * 1.65 + ground_index % 2 * 3)
					ground_index += 1
				_:
					offset = Vector3.RIGHT.rotated(Vector3.UP, TAU * air_index / air) * radius * 2.1
					air_index += 1
			var unit := SCENES[kind].instantiate() as SwarmPill
			parent.add_child(unit)
			unit.global_position = eon.global_position + offset
			unit.configure(terrain, player)
			unit.apply_level_hp(level)
			unit.guard_eon(eon, offset, units.size() * 1.7, kind == Kind.CRAWLER)
			units.append(unit)


func strength() -> float:
	if not deployed:
		return 1.0
	var alive := 0
	for unit in units:
		if is_instance_valid(unit) and not unit.is_queued_for_deletion() and unit.is_alive():
			alive += 1
	return float(alive) / size_for_level()


func clear() -> void:
	for unit in units:
		if is_instance_valid(unit):
			unit.queue_free()
	units.clear()
	deployed = false
