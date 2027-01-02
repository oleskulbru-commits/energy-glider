class_name CrawlerAnimController
extends Node

## Shared emergence gate and ordinary crawler locomotion. Chargers select their own gait.

signal spawn_finished

const SandImpactDustScript := preload("res://scripts/enemies/sand_impact_dust.gd")
const SandParticleVfxScript := preload("res://scripts/vfx/sand_particle_vfx.gd")

const ANIM_CLIMB := &"Crawler_ClimbUp"
const ANIM_FORWARD := &"Crawler_Forward"
const ANIM_IDLE := &"Crawler_Idle"
const ANIM_BITE := &"Crawler_Bite"
const REFERENCE_SPEED := SwarmPill.DEFAULT_SPEED
const STRIDE_SEC := 0.4

@export var animation_player_path: NodePath = ^"../Model/AnimationPlayer"
@export var climb_animation: StringName = ANIM_CLIMB
@export var after_spawn_animation: StringName = ANIM_FORWARD
## Set to zero for climbs with dust contacts in the animation.
@export var dig_dust_interval_sec := 0.12
@export var dig_dust_anchor_path: NodePath = ^"DigDustAnchor"

var _player: AnimationPlayer
var _spawn_active := false
var _spawn_begun := false
var _terrain: TerrainManager
var _host: Node3D
var _dig_anchor: Node3D
var _dig_dust_timer := 0.0


func configure_sand(terrain: TerrainManager, host: Node3D) -> void:
	_terrain = terrain
	_host = host
	_dig_anchor = get_node_or_null(dig_dust_anchor_path) as Node3D
	_try_begin_spawn()


func _ready() -> void:
	# Only the climb needs a per-frame dust timer.
	set_process(false)
	_player = get_node_or_null(animation_player_path) as AnimationPlayer
	if _dig_anchor == null:
		_dig_anchor = get_node_or_null(dig_dust_anchor_path) as Node3D
	if _player == null:
		push_warning("CrawlerAnimController: AnimationPlayer not found at %s" % animation_player_path)
		return
	if not _player.animation_finished.is_connected(_on_animation_finished):
		_player.animation_finished.connect(_on_animation_finished)


func _try_begin_spawn() -> void:
	if _spawn_begun or _host == null:
		return
	_spawn_begun = true
	begin_spawn()


func begin_spawn() -> void:
	_spawn_active = true
	_dig_dust_timer = 0.0
	if _player == null:
		_finish_spawn()
		return
	if not _player.has_animation(climb_animation):
		push_warning(
			"CrawlerAnimController: '%s' missing from AnimationPlayer; skipping spawn gate"
			% climb_animation
		)
		_spawn_climb_dust()
		_finish_spawn()
		return
	_player.play(climb_animation)
	set_process(dig_dust_interval_sec > 0.0)
	if dig_dust_interval_sec > 0.0:
		_spawn_climb_dust()
		_dig_dust_timer = dig_dust_interval_sec


func is_spawn_active() -> bool:
	return not _spawn_begun or _spawn_active


func set_move_speed(speed: float) -> void:
	if _player == null or _spawn_active:
		return
	var moving := speed > 0.0
	_player.speed_scale = speed / REFERENCE_SPEED if moving else 1.0
	if _player.current_animation == ANIM_BITE:
		return
	var clip := ANIM_FORWARD if moving else ANIM_IDLE
	if _player.current_animation == clip:
		return
	var from_bite := _player.assigned_animation == ANIM_BITE
	_player.play(clip, 0.065 if from_bite else 0.11)
	if moving:
		# Enter mid-support on either tripod. Spread simultaneous spawns over
		# four strides without consuming any of the gameplay random stream.
		var beat := 0
		if not from_bite:
			beat = posmod(hash(_host.global_position), 8)
		_player.seek((0.25 + 0.5 * beat) * STRIDE_SEC)


func play_bite() -> void:
	if _player == null or _spawn_active or not _player.has_animation(ANIM_BITE):
		return
	if _player.current_animation != ANIM_BITE:
		_player.play(ANIM_BITE, 0.055)


func pause_movement() -> void:
	if _player != null and not _spawn_active:
		_player.speed_scale = 0.0


func _process(delta: float) -> void:
	_dig_dust_timer -= delta
	if _dig_dust_timer > 0.0:
		return
	_dig_dust_timer = dig_dust_interval_sec
	_spawn_climb_dust()


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name != climb_animation:
		return
	_finish_spawn()


func _finish_spawn() -> void:
	if not _spawn_active:
		return
	_spawn_active = false
	set_process(false)
	if _player != null and _player.has_animation(after_spawn_animation):
		_player.play(after_spawn_animation)
	spawn_finished.emit()


func _spawn_climb_dust() -> void:
	var tree := get_tree()
	if tree == null:
		return
	if _host is SwarmPill and not (_host as SwarmPill).spawns_climb_dust():
		return
	var anchor: Node3D = _dig_anchor if _dig_anchor != null else _host
	if anchor == null:
		return
	var preset := SandParticleVfxScript.BurstPreset.DEATH
	var scale_mult := 1.0
	var shake_strength := 0.0
	var shake_radius_m := 0.0
	if _host is SwarmPill:
		var pill := _host as SwarmPill
		preset = pill.get_climb_dust_preset()
		scale_mult = pill.get_sand_burst_scale_mult()
		shake_strength = pill.get_climb_dust_shake_strength()
		shake_radius_m = pill.get_climb_dust_shake_radius_m()
	SandImpactDustScript.spawn(
		tree,
		anchor.global_position,
		_terrain,
		preset,
		scale_mult,
		shake_strength,
		shake_radius_m
	)
