class_name CrawlerSandFootsteps
extends Node

## Keyed foot contacts for both insects, with marker fallback for the imported skin.

const SandImpactDustScript := preload("res://scripts/enemies/sand_impact_dust.gd")
const SandParticleVfxScript := preload("res://scripts/vfx/sand_particle_vfx.gd")

const ANIM_FORWARD := &"Crawler_Forward"
const MIN_MOVE_SPEED := 0.75
const STEP_CROSS_EPSILON := 0.0005

@export var animation_player_path: NodePath = ^"../Model/AnimationPlayer"
@export var anim_controller_path: NodePath = ^"../CrawlerAnimController"
@export var foot_markers: Array[NodePath] = []
@export var step_times: PackedFloat32Array = PackedFloat32Array([0.12, 0.37, 0.62, 0.87])

var _terrain: TerrainManager
var _player: AnimationPlayer
var _anim: CrawlerAnimController
var _host: CharacterBody3D
var _prev_norm_time := -1.0
var _marker_nodes: Array[Node3D] = []
var _skeleton: Skeleton3D


func configure(terrain: TerrainManager, host: CharacterBody3D) -> void:
	_terrain = terrain
	_host = host
	var forward := _player.get_animation(ANIM_FORWARD) if _player != null else null
	if host is ChargerPill or (forward != null and forward.find_track(^"../CrawlerSandFootsteps", Animation.TYPE_METHOD) >= 0):
		_skeleton = get_node_or_null(^"../Model/Crawler_Skeleton/Skeleton3D") as Skeleton3D
		set_physics_process(false)


func _ready() -> void:
	_player = get_node_or_null(animation_player_path) as AnimationPlayer
	_anim = get_node_or_null(anim_controller_path) as CrawlerAnimController
	_resolve_markers()


func _resolve_markers() -> void:
	_marker_nodes.clear()
	for path in foot_markers:
		var marker := get_node_or_null(path) as Node3D
		if marker != null:
			_marker_nodes.append(marker)


func _physics_process(_delta: float) -> void:
	if _terrain == null or _host == null or _player == null or _anim == null:
		return
	if _anim.is_spawn_active():
		_prev_norm_time = -1.0
		return
	if _player.current_animation != ANIM_FORWARD or not _player.is_playing():
		_prev_norm_time = -1.0
		return
	var flat_speed := Vector2(_host.velocity.x, _host.velocity.z).length()
	if flat_speed < MIN_MOVE_SPEED:
		_prev_norm_time = -1.0
		return
	if _marker_nodes.is_empty() or step_times.is_empty():
		return

	var anim_len := _player.current_animation_length
	if anim_len <= 0.0:
		return
	var norm_time := fposmod(_player.current_animation_position / anim_len, 1.0)
	if _prev_norm_time < 0.0:
		_prev_norm_time = norm_time
		return

	var count := mini(_marker_nodes.size(), step_times.size())
	for i in count:
		if _crossed_threshold(_prev_norm_time, norm_time, step_times[i]):
			_spawn_at_marker(_marker_nodes[i])

	_prev_norm_time = norm_time


func _crossed_threshold(prev_time: float, current_time: float, threshold: float) -> bool:
	if absf(current_time - prev_time) <= STEP_CROSS_EPSILON:
		return false
	if prev_time <= current_time:
		return prev_time < threshold and current_time >= threshold
	return prev_time < threshold or current_time >= threshold


func _spawn_at_marker(marker: Node3D) -> void:
	_spawn_at_position(marker.global_position)


func charger_step(foot: StringName, source: StringName) -> void:
	crawler_step(foot, source)


func crawler_step(foot: StringName, source: StringName) -> void:
	# Both clips can fire method keys during a crossfade. Only the incoming
	# gait owns the impact, dust and camera shake.
	if _player == null or _player.current_animation != source:
		return
	if _skeleton == null or _terrain == null or _host == null or _anim.is_spawn_active():
		return
	if Vector2(_host.velocity.x, _host.velocity.z).length() < MIN_MOVE_SPEED:
		return
	var bone := _skeleton.find_bone(foot)
	if bone >= 0:
		_spawn_at_position(_skeleton.to_global(_skeleton.get_bone_global_pose(bone).origin))


func charger_dig(bone_name: StringName, intensity: float) -> void:
	crawler_dig(bone_name, intensity)


func crawler_dig(bone_name: StringName, intensity: float) -> void:
	var pill := _host as SwarmPill
	if pill == null or _skeleton == null or _terrain == null or not _anim.is_spawn_active():
		return
	if not pill.spawns_climb_dust():
		return
	var bone := _skeleton.find_bone(bone_name)
	if bone < 0:
		return
	# Project buried limbs onto the sand. Throw the sand away from the body.
	var offset := _skeleton.to_global(_skeleton.get_bone_global_pose(bone).origin) - pill.global_position
	offset = offset.slide(pill.global_basis.y)
	var shake := pill.get_climb_dust_shake_strength() if intensity >= 1.0 else 0.0
	SandImpactDustScript.spawn(
		get_tree(), pill.global_position + offset, _terrain, pill.get_climb_dust_preset(),
		pill.get_sand_burst_scale_mult() * intensity, shake, pill.get_climb_dust_shake_radius_m(),
		offset.normalized(), SandParticleVfx.charger_breach if pill is ChargerPill else SandParticleVfx.digging
	)


func _spawn_at_position(world_pos: Vector3) -> void:
	var tree := get_tree()
	if tree == null:
		return
	SandImpactDustScript.spawn(
		tree,
		world_pos,
		_terrain,
		_get_walk_dust_preset(),
		_get_walk_dust_scale_mult(),
		_get_walk_dust_shake_strength(),
		_get_walk_dust_shake_radius_m(),
		Vector3.ZERO,
		SandParticleVfx.charger_step if _host is ChargerPill else SandParticleVfx.crawler
	)


func _get_walk_dust_shake_strength() -> float:
	if _host != null and _host.has_method(&"get_walk_dust_shake_strength"):
		return _host.call(&"get_walk_dust_shake_strength") as float
	return 0.0


func _get_walk_dust_shake_radius_m() -> float:
	if _host != null and _host.has_method(&"get_walk_dust_shake_radius_m"):
		return _host.call(&"get_walk_dust_shake_radius_m") as float
	return 0.0


func _get_walk_dust_preset() -> SandParticleVfx.BurstPreset:
	if _host != null and _host.has_method(&"get_walk_dust_preset"):
		return _host.call(&"get_walk_dust_preset") as SandParticleVfx.BurstPreset
	return SandParticleVfxScript.BurstPreset.HEAVY


func _get_walk_dust_scale_mult() -> float:
	if _host != null and _host.has_method(&"get_sand_burst_scale_mult"):
		return _host.call(&"get_sand_burst_scale_mult") as float
	return 1.0
