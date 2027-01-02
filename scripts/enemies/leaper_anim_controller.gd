class_name LeaperAnimController
extends Node

## Drives the Leaper from its first breach through the landing and recovery.

signal spawn_finished

const SandImpactDustScript := preload("res://scripts/enemies/sand_impact_dust.gd")
const SandParticleVfxScript := preload("res://scripts/vfx/sand_particle_vfx.gd")

const ANIM_CLIMB := &"Leaper_ClimbUp"
const ANIM_START_RUN := &"Leaper_Start_Run"
const ANIM_RUN := &"Leaper_Run"
const ANIM_STOP_RUN := &"Leaper_StopRun"
const ANIM_JUMP := &"Leaper_Jump"
const ANIM_AIR := &"Leaper_Air"
const ANIM_LAND := &"Leaper_Landing"
const ANIM_STAND := &"Leaper_StandUp"

const STATE_CLIMB := &"climb"
const STATE_START_RUN := &"start_run"
const STATE_RUN := &"run"
const STATE_STOP_RUN := &"stop_run"
const STATE_JUMP := &"jump"
const STATE_AIR := &"air"
const STATE_LAND := &"land"
const STATE_STAND := &"stand_up"

const PARAM_PLAYBACK := "parameters/playback"
const PARAM_RUN_SCALE := "parameters/run/time_scale/scale"
const PARAM_BRAKE_SCALE := "parameters/stop_run/time_scale/scale"
const PARAM_AIR_SCALE := "parameters/air/time_scale/scale"
const RUN_XFADE := 0.12
const AIR_XFADE := 0.15
const LAND_XFADE := 0.08
const AUTO_XFADE := 0.08

@export var animation_tree_path: NodePath = ^"../AnimationTree"
@export var animation_player_path: NodePath = ^"../Model/AnimationPlayer"
@export var run_reference_speed := 8.0

var _tree: AnimationTree
var _player: AnimationPlayer
var _playback: AnimationNodeStateMachinePlayback
var _spawn_active := false
var _spawn_begun := false
var _recover_active := false
var _recover_seen_land := false
var _terrain: TerrainManager
var _host: SwarmPill
var _skeleton: Skeleton3D
var _used_climb_anim := false


func configure_sand(terrain: TerrainManager, host: SwarmPill) -> void:
	_terrain = terrain
	_host = host
	_try_begin_spawn()


func _enter_tree() -> void:
	_tree = get_node_or_null(animation_tree_path) as AnimationTree
	_player = get_node_or_null(animation_player_path) as AnimationPlayer
	_skeleton = get_node_or_null("../Model/Leaper_Rig/Skeleton3D") as Skeleton3D
	if _skeleton != null:
		for side in [".L", ".R"]:
			_attach_tip("toe" + side, "foot" + side)
			_attach_tip("hand" + side + ".003", "hand" + side + ".002")
	if _tree != null and _player != null:
		_tree.anim_player = _tree.get_path_to(_player)
		_build_tree()
		_tree.active = true
		_playback = _tree.get(PARAM_PLAYBACK) as AnimationNodeStateMachinePlayback


## The imported IK targets carry mesh weights. Make them rigid children of
## the blades and feet once, preserving the bind pose through every crossfade.
func _attach_tip(tip_name: String, parent_name: String) -> void:
	var tip := _skeleton.find_bone(tip_name)
	var limb := _skeleton.find_bone(parent_name)
	if tip < 0 or limb < 0 or _skeleton.get_bone_parent(tip) == limb:
		return
	var origin := _skeleton.get_bone_global_rest(limb)
	var local := origin.affine_inverse() * _skeleton.get_bone_global_rest(tip)
	_skeleton.set_bone_parent(tip, limb)
	_skeleton.set_bone_rest(tip, local)
	_skeleton.reset_bone_pose(tip)


func _ready() -> void:
	if _tree != null and not _tree.animation_finished.is_connected(_on_animation_finished):
		_tree.animation_finished.connect(_on_animation_finished)
	elif _player != null and not _player.animation_finished.is_connected(_on_animation_finished):
		_player.animation_finished.connect(_on_animation_finished)


func _try_begin_spawn() -> void:
	if _spawn_begun or _host == null:
		return
	_spawn_begun = true
	begin_spawn()


func begin_spawn() -> void:
	_spawn_active = true
	_used_climb_anim = false
	if _playback == null or _player == null or not _player.has_animation(String(ANIM_CLIMB)):
		_finish_spawn()
		return
	_used_climb_anim = true
	_playback.start(STATE_CLIMB)


func is_spawn_active() -> bool:
	return not _spawn_begun or _spawn_active


func is_air_streak_active() -> bool:
	var node := _current_state()
	return node == STATE_JUMP or node == STATE_AIR


func is_recover_active() -> bool:
	return _recover_active


func recover_duration() -> float:
	return _clip_length(ANIM_LAND) + _clip_length(ANIM_STAND) + LAND_XFADE


func set_run_speed(speed: float) -> void:
	if _tree == null or _spawn_active:
		return
	_tree.set(PARAM_RUN_SCALE, speed / maxf(run_reference_speed, 0.001))
	# Hold the two planted feet through the recovery timer and any remaining stun.
	if speed > 0.0 and not _recover_active and _current_state() == STATE_STAND:
		_travel(STATE_RUN)


func play_stop_run() -> void:
	set_charge_paused(false)
	_travel(STATE_STOP_RUN)


func set_charge_paused(paused: bool) -> void:
	if _tree != null:
		_tree.set(PARAM_BRAKE_SCALE, 0.0 if paused else 1.0)


func stop_run_duration() -> float:
	return _clip_length(ANIM_STOP_RUN)


func play_leap(air_sec: float) -> void:
	_set_air_scale(air_sec)
	if _player != null and _player.has_animation(String(ANIM_JUMP)):
		_travel(STATE_JUMP)
	else:
		_travel(STATE_AIR)


func play_land() -> void:
	_recover_active = true
	_recover_seen_land = false
	_travel(STATE_LAND)


func _set_air_scale(air_sec: float) -> void:
	if _tree == null:
		return
	var length := _clip_length(ANIM_AIR)
	if length <= 0.001 or air_sec <= 0.001:
		_tree.set(PARAM_AIR_SCALE, 1.0)
		return
	# Physics starts the arc at Jump. Air starts during the tail of that clip.
	# Its last pose reaches for the sand, so play it once in the remaining time.
	var launch_sec := maxf(_clip_length(ANIM_JUMP) - AIR_XFADE, 0.0)
	_tree.set(PARAM_AIR_SCALE, length / maxf(air_sec - launch_sec, 0.001))


func _process(_delta: float) -> void:
	if _spawn_active and _used_climb_anim:
		var spawn_node := _current_state()
		if spawn_node == STATE_START_RUN or spawn_node == STATE_RUN:
			_finish_spawn()
	if _recover_active:
		var node := _current_state()
		if node == STATE_LAND or node == STATE_STAND:
			_recover_seen_land = true
		elif _recover_seen_land:
			_recover_active = false


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name == ANIM_CLIMB:
		_finish_spawn()
	elif anim_name == ANIM_STAND:
		_recover_active = false


func _finish_spawn() -> void:
	if not _spawn_active:
		return
	_spawn_active = false
	_used_climb_anim = false
	if _playback != null:
		if _player != null and _player.has_animation(String(ANIM_START_RUN)):
			_playback.travel(STATE_START_RUN)
		else:
			_playback.travel(STATE_RUN)
	spawn_finished.emit()


func _travel(state: StringName) -> void:
	if _playback == null:
		return
	if _current_state() == state:
		return
	_playback.travel(state)


func _current_state() -> StringName:
	if _playback == null:
		return &""
	return StringName(_playback.get_current_node())


func _clip_length(clip_name: StringName) -> float:
	if _player == null or not _player.has_animation(String(clip_name)):
		return 0.0
	var anim := _player.get_animation(String(clip_name))
	if anim == null:
		return 0.0
	return anim.length


## Method keys follow individual claw strikes and foot plants. Outgoing clips
## can still dispatch keys in a crossfade, so only the incoming pose owns dust.
func sand_contact(clip: StringName, bone_name: StringName, intensity: float) -> void:
	if _terrain == null or _host == null or _skeleton == null:
		return
	var state := _current_state()
	if clip == ANIM_CLIMB and (state != STATE_CLIMB or not _host.spawns_climb_dust()):
		return
	if clip == ANIM_STOP_RUN and state != STATE_STOP_RUN:
		return
	if clip == ANIM_RUN and (state != STATE_RUN or _host.velocity.is_zero_approx()):
		return
	var bone := _skeleton.find_bone(bone_name)
	if bone < 0:
		return
	var contact := _skeleton.to_global(_skeleton.get_bone_global_pose(bone).origin)
	var spray := _host.global_basis.z
	if clip == ANIM_CLIMB:
		var offset := (contact - _host.global_position).slide(_host.global_basis.y)
		spray = offset.normalized()
		contact = _host.global_position + offset
	SandImpactDustScript.spawn(
		get_tree(), contact, _terrain, SandParticleVfxScript.BurstPreset.MG,
		intensity * _host.get_sand_burst_scale_mult(), 0.0, 0.0, spray, SandParticleVfxScript.leaper
	)


func _build_tree() -> void:
	var sm := AnimationNodeStateMachine.new()
	sm.add_node(STATE_CLIMB, _make_clip(ANIM_CLIMB), Vector2(0, 80))
	sm.add_node(STATE_START_RUN, _make_clip(ANIM_START_RUN), Vector2(220, 80))
	sm.add_node(STATE_RUN, _make_timescaled_clip(ANIM_RUN), Vector2(440, 80))
	sm.add_node(STATE_STOP_RUN, _make_timescaled_clip(ANIM_STOP_RUN), Vector2(440, 220))
	sm.add_node(STATE_JUMP, _make_clip(ANIM_JUMP), Vector2(660, 220))
	sm.add_node(STATE_AIR, _make_timescaled_clip(ANIM_AIR), Vector2(880, 220))
	sm.add_node(STATE_LAND, _make_clip(ANIM_LAND), Vector2(880, 80))
	sm.add_node(STATE_STAND, _make_clip(ANIM_STAND), Vector2(660, 80))

	sm.add_transition("Start", STATE_CLIMB, _make_transition(0.0, false, false))
	sm.add_transition(STATE_CLIMB, STATE_START_RUN, _make_transition(AUTO_XFADE, true, true))
	sm.add_transition(STATE_START_RUN, STATE_RUN, _make_transition(AUTO_XFADE, true, true))
	sm.add_transition(STATE_START_RUN, STATE_STOP_RUN, _make_transition(RUN_XFADE, false, false))
	sm.add_transition(STATE_RUN, STATE_STOP_RUN, _make_transition(RUN_XFADE, false, false))
	sm.add_transition(STATE_STOP_RUN, STATE_JUMP, _make_transition(AUTO_XFADE, false, false))
	sm.add_transition(STATE_JUMP, STATE_AIR, _make_transition(AIR_XFADE, true, true))
	# A shield can ground the Leaper during the windup or the initial kick.
	sm.add_transition(STATE_STOP_RUN, STATE_LAND, _make_transition(RUN_XFADE, false, false))
	sm.add_transition(STATE_JUMP, STATE_LAND, _make_transition(LAND_XFADE, false, false))
	sm.add_transition(STATE_AIR, STATE_LAND, _make_transition(LAND_XFADE, false, false))
	sm.add_transition(STATE_LAND, STATE_STAND, _make_transition(AUTO_XFADE, true, true))
	sm.add_transition(STATE_STAND, STATE_RUN, _make_transition(RUN_XFADE, false, false))
	sm.add_transition(STATE_STOP_RUN, STATE_RUN, _make_transition(RUN_XFADE, false, false))
	sm.add_transition(STATE_CLIMB, STATE_RUN, _make_transition(RUN_XFADE, false, false))

	_ensure_loop(ANIM_RUN)
	_tree.tree_root = sm


func _ensure_loop(clip_name: StringName) -> void:
	if _player == null or not _player.has_animation(String(clip_name)):
		return
	var anim := _player.get_animation(String(clip_name))
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR


func _make_clip(clip_name: StringName) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip_name
	return node


func _make_timescaled_clip(clip_name: StringName) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	var clip := _make_clip(clip_name)
	var time_scale := AnimationNodeTimeScale.new()
	tree.add_node("clip", clip, Vector2(0, 0))
	tree.add_node("time_scale", time_scale, Vector2(220, 0))
	tree.connect_node(&"time_scale", 0, &"clip")
	tree.connect_node(&"output", 0, &"time_scale")
	return tree


func _make_transition(
	xfade: float, auto_advance: bool, at_end: bool
) -> AnimationNodeStateMachineTransition:
	var trans := AnimationNodeStateMachineTransition.new()
	trans.xfade_time = xfade
	if auto_advance:
		trans.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	else:
		trans.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED
	if at_end:
		trans.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
	else:
		trans.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
	return trans
