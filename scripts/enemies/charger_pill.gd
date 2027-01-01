class_name ChargerPill
extends SwarmPill

## Larger charger. Charges at 2x speed within 15 m and hits harder.

const SandImpactDustScript := preload("res://scripts/enemies/sand_impact_dust.gd")

const CRAWLER_VISUAL_SCALE_MULT := 3.0
const CHARGER_CONTACT_DAMAGE := 12
const CHARGER_MAX_HEALTH := 33
const AGGRO_RANGE_M := 15.0
const WINDUP_LEAD_SEC := 0.62
const WINDUP_MAX_M := 24.0
## 2x base (6 → 12 m/s) while aggro'd.
const AGGRO_SPEED_MULT := 2.0
const AGGRO_RAMP_SEC := 0.45
## Keep 2x after the player leaves aggro range (not player-speed matching).
const AGGRO_LINGER_SEC := 3.0
const CHARGE_DUST_INTERVAL_SEC := 0.1
const CHARGE_DUST_MIN_SPEED := 4.0

# The left foreleg, right middle and left rear are under the body at this
# point in the walk. Start here when leaving a stationary, six-foot stance.
const WALK_ENTRY_SEC := 0.25
const WALK := &"charger/HeavyWalk"
const IDLE := &"charger/Idle"
const CLIMB := &"charger/ClimbUp"
const WINDUP := &"charger/Windup"
const CHARGE := &"charger/Charge"
const RECOVERY := &"charger/Recovery"

var _speed_mult := 1.0
var _aggro_linger_left := 0.0
var _aggro_latched := false
var _charge_dust_timer := 0.0
var _previous_range := INF
var _winding_up := false
var _windup_played := false

@onready var _motion := get_node_or_null(^"Visual/Model/AnimationPlayer") as AnimationPlayer


func _ready() -> void:
	super._ready()
	add_to_group("charger_pill")
	_insect_loop = &"charger_run"
	_contact_sound = &"charger_hit"
	_hurt_sound = &"charger_hurt"
	_death_sound = &"charger_death"
	contact_damage = CHARGER_CONTACT_DAMAGE
	_max_health = CHARGER_MAX_HEALTH
	_hp = get_max_health()


func _get_crawler_visual_scale_mult() -> float:
	return CRAWLER_VISUAL_SCALE_MULT


func _sync_anim_speed() -> void:
	if _motion == null or _is_spawn_active():
		return
	# These are in-place strides authored for 6 and 12 m/s respectively.
	# Only scale cadence for changes to base speed. The charge has its own gait.
	var cadence := move_speed / DEFAULT_SPEED
	if velocity.is_zero_approx() or cadence <= 0.0:
		_play_motion(IDLE)
	elif _aggro_latched:
		_play_motion(CHARGE, cadence)
	elif _winding_up and (not _windup_played or _motion.current_animation == WINDUP):
		# If the rider matches our speed the warning can outlast the one-shot.
		# Resume walking until the range actually closes.
		_windup_played = true
		_play_motion(WINDUP)
	elif chase_speed_mult > 1.0 and _motion.current_animation in [CHARGE, RECOVERY]:
		_play_motion(RECOVERY)
	else:
		_play_motion(WALK, cadence)


func _play_motion(clip: StringName, rate := 1.0) -> void:
	_motion.speed_scale = rate
	if _motion.current_animation == clip:
		return

	# assigned_animation still identifies the source pose after a one-shot ends.
	var source := _motion.assigned_animation
	var blend := _motion.playback_default_blend_time
	var entry := 0.0
	if clip == WALK:
		if source == CLIMB or source == IDLE:
			entry = WALK_ENTRY_SEC
			blend = 0.20
		elif source == RECOVERY:
			# The recovery already ends on the first walking pose.
			blend = 0.06
		elif source == WINDUP:
			# Match the first left/right footfalls in both clips (seconds).
			# Pulling away mid-brace must not plant the same foot twice.
			var elapsed := _motion.current_animation_position
			entry = clampf(remap(elapsed, 0.022, 0.257, 0.032, 0.457), 0.0, 0.60)
	elif clip == CHARGE and source == WINDUP:
		# Only a completed brace matches the lunge. Ease in longer if interrupted.
		var remaining := WINDUP_LEAD_SEC - _motion.current_animation_position
		blend = lerpf(0.04, blend, smoothstep(0.0, 0.24, remaining))

	_motion.play(clip, blend)
	if entry > 0.0:
		_motion.seek(entry)


func get_walk_dust_preset() -> SandParticleVfx.BurstPreset:
	return SandParticleVfx.BurstPreset.MG


func get_climb_dust_preset() -> SandParticleVfx.BurstPreset:
	return SandParticleVfx.BurstPreset.CLIMB


func get_charge_dust_preset() -> SandParticleVfx.BurstPreset:
	return SandParticleVfx.BurstPreset.MG


func get_walk_dust_shake_strength() -> float:
	return 0.14


func get_walk_dust_shake_radius_m() -> float:
	return 12.0


func get_climb_dust_shake_strength() -> float:
	return 0.65


func get_climb_dust_shake_radius_m() -> float:
	return 28.0


func get_charge_dust_shake_strength() -> float:
	return 0.11


func get_charge_dust_shake_radius_m() -> float:
	return 16.0


func _update_chase(delta: float) -> void:
	var dist := INF
	if _target != null and is_instance_valid(_target):
		var delta_pos := _target.global_position - global_position
		dist = Vector2(delta_pos.x, delta_pos.z).length()

	_update_windup(dist, delta)
	if dist <= AGGRO_RANGE_M:
		if not _aggro_latched:
			EnemyAudio.play(self, &"charger_charge", global_position)
		_aggro_latched = true
		_aggro_linger_left = AGGRO_LINGER_SEC
		_speed_mult = AGGRO_SPEED_MULT
	elif _aggro_latched:
		_aggro_linger_left = maxf(_aggro_linger_left - delta, 0.0)
		if _aggro_linger_left <= 0.0:
			_aggro_latched = false

	if _aggro_latched:
		_speed_mult = AGGRO_SPEED_MULT
	else:
		_speed_mult = speed_mult_step(_speed_mult, false, AGGRO_RAMP_SEC, delta)
	chase_speed_mult = _speed_mult
	_update_charge_dust(delta)


# Predict entry into charge range, including a rider boosting toward us.
# This is a tell only. The charge still starts at the original distance.
func _update_windup(dist: float, delta: float) -> void:
	var closing := (_previous_range - dist) / maxf(delta, 0.001) if is_finite(_previous_range) else 0.0
	_previous_range = dist
	var remaining := dist - AGGRO_RANGE_M
	var blocked := _aggro_latched or _is_spawn_active() or is_stunned() or remaining <= 0.0
	if _winding_up:
		if blocked or closing < -1.0 or remaining > WINDUP_MAX_M:
			EnemyAudio.stop(self, &"charger_windup")
			_winding_up = false
			_windup_played = false
		return
	if blocked or closing <= 0.0 or remaining > minf(closing * WINDUP_LEAD_SEC, WINDUP_MAX_M):
		return
	_winding_up = true
	EnemyAudio.follow(self, &"charger_windup")
	_spawn_charge_dust(true)


func _update_charge_dust(delta: float) -> void:
	if _is_spawn_active() or is_stunned() or not _aggro_latched:
		_charge_dust_timer = 0.0
		return
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	if flat_speed < CHARGE_DUST_MIN_SPEED:
		return
	_charge_dust_timer -= delta
	if _charge_dust_timer > 0.0:
		return
	_charge_dust_timer = CHARGE_DUST_INTERVAL_SEC
	_spawn_charge_dust()


func _spawn_charge_dust(windup := false) -> void:
	var tree := get_tree()
	if tree == null or _terrain == null:
		return
	var skin := get_node_or_null("Visual") as Node3D
	var anchor_pos := global_position
	if skin != null:
		var dig := skin.get_node_or_null("DigDustAnchor") as Node3D
		if dig != null:
			anchor_pos = dig.global_position
	SandImpactDustScript.spawn(
		tree,
		anchor_pos,
		_terrain,
		get_climb_dust_preset() if windup else get_charge_dust_preset(),
		get_sand_burst_scale_mult() * (0.65 if windup else 1.0),
		get_charge_dust_shake_strength(),
		get_charge_dust_shake_radius_m(),
		-velocity.normalized(),
		SandParticleVfx.charger
	)


func _get_move_speed() -> float:
	return move_speed * chase_speed_mult


## Ramp speed multiplier toward 2x when aggro, else back to 1x.
static func speed_mult_step(
	current: float,
	in_aggro: bool,
	ramp_sec: float,
	delta: float,
	aggro_mult: float = AGGRO_SPEED_MULT
) -> float:
	var target := aggro_mult if in_aggro else 1.0
	var rate := absf(aggro_mult - 1.0) / maxf(ramp_sec, 0.001)
	return move_toward(current, target, rate * delta)
