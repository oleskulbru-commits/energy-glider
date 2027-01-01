extends Node

## One sampler for the active course. The terrain under each unit determines
## the reflected light. Even a large swarm shares one shader per finish.
const FINISH := preload("res://shaders/enemy_sandstone.gdshader")
const ARRIVALS_PER_TICK := 12
const CRAWLER := ^"Visual/Model/Crawler_Skeleton/Skeleton3D/Crawler_Model"
const LEAPER := ^"Visual/Model/Leaper_Rig/Skeleton3D/leaper_moidel"
const OPAQUE := [
	"res://assets/materials/enemies/crawler_shell.res",
	"res://assets/materials/enemies/charger_shell.res",
	"res://assets/materials/enemies/leaper_shell.res",
	"res://assets/materials/enemies/rebel_fleet.res",
	"res://assets/materials/enemies/racked_missile.res",
]

class Receiver:
	var originals: Dictionary[MeshInstance3D, StandardMaterial3D] = {}
	var light := Vector4.ZERO
	var slot: int

var _terrain: TerrainManager
var _clock: DayNightCycle
var _finishes: Dictionary[StandardMaterial3D, ShaderMaterial] = {}
var _receivers: Dictionary[SwarmPill, Receiver] = {}
var _next_slot := 0


func _init(terrain: TerrainManager, clock: DayNightCycle) -> void:
	name = "EnemyBounce"
	_terrain = terrain
	_clock = clock
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_physics_priority = 5
	# Prepare the shader and its shared bindings during scene loading. The
	# textures are the same resources referenced by the enemy scenes.
	for path: String in OPAQUE:
		var source := load(path) as StandardMaterial3D
		var material := ShaderMaterial.new()
		material.shader = FINISH
		material.set_shader_parameter(&"base_map", source.albedo_texture)
		material.set_shader_parameter(&"orm_map", source.roughness_texture)
		material.set_shader_parameter(&"normal_map", source.normal_texture)
		_finishes[source] = material


func set_active(active: bool) -> void:
	set_physics_process(active)
	if not active:
		_clear()


func _physics_process(_delta: float) -> void:
	if not _clock.has_terrain_bounce():
		_clear()
		return
	var tick := Engine.get_physics_frames()
	var eye := _terrain._get_track_position()
	# Bound first-time material changes when daylight returns over a full wave.
	var remaining := ARRIVALS_PER_TICK
	for actor in get_tree().get_nodes_in_group(&"swarm_pill"):
		var unit := actor as SwarmPill
		if not unit or unit._terrain != _terrain or unit.is_queued_for_deletion():
			continue
		var receiver: Receiver = _receivers.get(unit)
		# Favour fast airborne targets as they jump through a shaft or clear a ledge.
		if receiver:
			var age := tick + receiver.slot
			if age % 2 != 0:
				continue
			var airborne: bool = unit is CombatDrone or (unit is LeaperPill and unit.leap_state == LeaperPill.LeapState.LEAP)
			if not airborne:
				var period := 4 if eye.distance_squared_to(unit.global_position) <= 60.0 * 60.0 else 12
				if age % period != 0:
					continue
		else:
			if remaining == 0:
				continue
			if not (unit is CombatDrone or unit is LeaperPill or unit is ChargerPill or unit.is_in_group(&"swarm_crawler")):
				continue
		_sample(unit, receiver)
		if not receiver and _receivers.has(unit):
			remaining -= 1


func _sample(unit: SwarmPill, receiver: Receiver) -> void:
	# The flight controllers have already resolved ground clearance.
	var height := 0.0
	if unit is CombatDrone:
		height = unit.global_position.y - unit._ground_height
	elif unit is LeaperPill and unit.leap_state == LeaperPill.LeapState.LEAP:
		height = unit.leap_clearance
	var light := _terrain.sample_rider_bounce(unit.global_position, height)
	if light.x <= 0.0:
		if receiver:
			_restore(unit)
		return
	if not receiver:
		receiver = _bind(unit)
	if receiver.light.is_equal_approx(light):
		return
	receiver.light = light
	for mesh in receiver.originals:
		mesh.set_instance_shader_parameter(&"sandstone_bounce", light)


func _bind(unit: SwarmPill) -> Receiver:
	var receiver := Receiver.new()
	receiver.slot = _next_slot
	_next_slot += 1
	# Only the opaque body or weapon on surface zero. Damage overlays,
	# indicator lamps, exhaust and the other surfaces retain their own shaders.
	var parts: Array[Node]
	if unit is CombatDrone and unit.has_node("Visual"):
		parts = unit.get_node("Visual").find_children("*", "MeshInstance3D", true, false)
	else:
		parts.append(unit.get_node_or_null(LEAPER if unit is LeaperPill else CRAWLER))
	for mesh: MeshInstance3D in parts:
		if not mesh or not mesh.get_surface_override_material_count():
			continue
		var source := mesh.get_surface_override_material(0) as StandardMaterial3D
		if not source or not _finishes.has(source):
			continue
		receiver.originals[mesh] = source
		mesh.set_surface_override_material(0, _finishes[source])
	_receivers[unit] = receiver
	unit.tree_exiting.connect(_restore.bind(unit), CONNECT_ONE_SHOT)
	return receiver


func _restore(unit: SwarmPill) -> void:
	var receiver := _receivers[unit]
	_receivers.erase(unit)
	var cleanup := _restore.bind(unit)
	if unit.tree_exiting.is_connected(cleanup):
		unit.tree_exiting.disconnect(cleanup)
	if unit.is_queued_for_deletion():
		return
	for mesh in receiver.originals:
		if is_instance_valid(mesh):
			mesh.set_instance_shader_parameter(&"sandstone_bounce", null)
			mesh.set_surface_override_material(0, receiver.originals[mesh])


func _clear() -> void:
	if not _receivers.is_empty():
		for unit in _receivers.keys():
			_restore(unit)


func _exit_tree() -> void:
	_clear()
