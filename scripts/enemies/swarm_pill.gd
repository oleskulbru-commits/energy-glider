class_name SwarmPill
extends CharacterBody3D

signal died
signal damage_confirmed(critical: bool, lethal: bool)

## Stream enemy: animated crawler that chases the player and deals contact damage.

const CrawlerDeathBurstScript := preload("res://scripts/enemies/crawler_death_burst.gd")
const Sandstorm := preload("res://scripts/world/sandstorm_wall.gd")
const CrawlerSandFootstepsScript := preload("res://scripts/enemies/crawler_sand_footsteps.gd")
const DebrisBudgetScript := preload("res://scripts/game/debris_budget.gd")
const EnemyHitFragmentVfxScript := preload("res://scripts/vfx/enemy_hit_fragment_vfx.gd")
const RunDamageStatsScript := preload("res://scripts/game/run_damage_stats.gd")
const SandParticleVfxScript := preload("res://scripts/vfx/sand_particle_vfx.gd")
const UpgradeCatalogScript := preload("res://scripts/game/upgrade_catalog.gd")
const VestigeDropScript := preload("res://scripts/game/vestige_drop.gd")

const SAND_MARKER_NAMES := [
	"DigDustAnchor",
	"FootFrontLeft",
	"FootFrontRight",
	"FootRearLeft",
	"FootRearRight",
]

## Fine-tune below 1.0 if the Blender-sized import still reads large in-game.
const CRAWLER_SIZE_MULT := 0.85
const CRAWLER_LIVING_SCALE := CRAWLER_SIZE_MULT * 0.5
const CRAWLER_FRACTURED_BURST_MULT := 1.0
const GROUND_CLEARANCE_M := 0.02
const TERRAIN_NORMAL_EPSILON := 2.0
const TERRAIN_ALIGN_BLEND := 0.25
# Keep full slope precision around the rider. Beyond that, reuse a slope
# for less than half a metre of travel across the four-metre sampling span.
const DETAILED_SLOPE_RANGE_M := 32.0
const SLOPE_REFRESH_M := 0.35
const BEHIND_MARGIN_M := 50.0
const MAX_DESPAWN_DISTANCE_M := 1000.0
const KNOCKBACK_SPEED := 10.0
const KNOCKBACK_UP_SPEED := 1.5
const DAMAGE_INTERVAL_SEC := 0.5
const CONTACT_DAMAGE := 5
const CONTACT_RADIUS_M := 1.35
const COLLISION_RADIUS := 0.3
const COLLISION_HEIGHT := 0.6
const COLLISION_CENTER_Y := 0.32
## Ignore hits when the player is clearly jumping/flying over the pill.
const CONTACT_MAX_ABOVE_M := 1.2
const DEFAULT_SPEED := 6.0
const SPAWN_AHEAD_MIN_LEVEL_1_M := 50.0
const SPAWN_AHEAD_MIN_LEVEL_40_M := 40.0
const SPAWN_AHEAD_MAX_M := 200.0
const MAX_HEALTH := 20
const HIT_KNOCKBACK_SPEED := 12.0
const HIT_KNOCKBACK_DECAY_SEC := 0.3
const DAMAGE_FLOAT_HEIGHT_M := 1.55
const GARRISON_AGGRO_M := 30.0
const GARRISON_LEASH_M := 180.0
const GARRISON_SHIELD_LAYER := 16
const LOCK_DOT_TEX_PX := 64
const LOCK_DOT_PIXEL_SIZE := 0.015
const LOCK_DOT_CLEARANCE_M := 0.85
const LOCK_DOT_COLOR := Color(1.0, 0.12, 0.1)
const HIT_FRAGMENT_COOLDOWN_SEC := 0.12
const HIT_FRAGMENT_HIT_OFFSET_M := 0.35
const HIT_FRAGMENT_SCALE_MULT := 1.25
const HIT_FRAGMENT_KILL_SCALE_MULT := 1.75
const DEATH_BURST_MAX_SHARDS := 4

var move_speed := DEFAULT_SPEED
var contact_damage := CONTACT_DAMAGE
var contact_radius_m := CONTACT_RADIUS_M
var contact_max_above_m := CONTACT_MAX_ABOVE_M

var _target: Node3D
var _terrain: TerrainManager
var _height_at := Vector2.INF
var _ground_height := 0.0
var _slope_at := Vector2.INF
var _slope_step := SLOPE_REFRESH_M
var _ground_normal := Vector3.UP
var _in_contact := false
var _damage_timer := 0.0
var _last_seek_dir := Vector3.ZERO
## Subclasses (charger) multiply base move_speed while aggro'd.
var chase_speed_mult := 1.0
var _max_health := MAX_HEALTH
var _hit_shape: CollisionShape3D
var _hp := MAX_HEALTH
var _hit_velocity := Vector3.ZERO
var _shield_velocity := Vector3.ZERO
const SHIELD_PUSH_SPEED := 85.0
const SHIELD_PUSH_SEC := 0.56
var _anim: CrawlerAnimController
var _sand_footsteps: CrawlerSandFootstepsScript
var _collision_bottom_y := 0.0
var _rng := RandomNumberGenerator.new()
var _stun_left := 0.0
var _guarded_eon: Node3D
var _attacks_eon := false
var _intercepting := false
var _attack_offset := Vector3.ZERO
var _strike_phase := 0.0
var garrisoned := false
var garrison_anchor := Vector3.ZERO
var garrison_home := Vector3.ZERO
var garrison_tower_index := -1
var _garrison_aggroed := false
var _garrison_shield: Node3D
var _lock_dot: Sprite3D
var _hit_fragment_cooldown_left := 0.0
var _goo_cooldown_left := 0.0
var death_sparks_emitted := false
var _sand_marker_base_positions: Dictionary = {}
# Drones and boss parts also use SwarmPill's damage model. Only insects opt in.
var _insect_loop: StringName
var _contact_sound := &"crawler_bite"
var _spawn_sound := &"crawler_spawn"
var _hurt_sound := &"bug_hit"
var _death_sound := &"bug_death"


func _ready() -> void:
	add_to_group("swarm_pill")
	# The garrison marker is the only work outside the physics tick.
	set_process(garrisoned)
	motion_mode = MOTION_MODE_GROUNDED
	_hp = get_max_health()
	_apply_visual_scale()
	_apply_hitbox_scale()
	_collision_bottom_y = _compute_collision_bottom_y()
	_anim = _find_anim_controller()
	_sand_footsteps = _find_sand_footsteps()
	if _anim != null:
		_insect_loop = &"crawler_scuttle"
		if not _anim.spawn_finished.is_connected(_on_spawn_finished):
			_anim.spawn_finished.connect(_on_spawn_finished)
	_rng.randomize()


func _process(_delta: float) -> void:
	if garrisoned:
		_place_lock_dot()


func configure(terrain: TerrainManager, target: Node3D, speed: float = DEFAULT_SPEED) -> void:
	_terrain = terrain
	_height_at = Vector2.INF
	_slope_at = Vector2.INF
	_target = target
	move_speed = speed
	_configure_sand_vfx()
	_snap_to_terrain()
	if _is_spawn_active():
		EnemyAudio.play(self, _spawn_sound, global_position)


func _configure_sand_vfx() -> void:
	if _anim != null:
		_anim.configure_sand(_terrain, self)
	if _sand_footsteps != null:
		_sand_footsteps.configure(_terrain, self)


func guard_eon(eon: Node3D, offset: Vector3, phase: float, attacks_eon := false) -> void:
	_guarded_eon = eon
	_attack_offset = offset
	_strike_phase = phase
	_attacks_eon = attacks_eon
	if _attacks_eon:
		global_basis = Basis.looking_at(-offset.normalized(), Vector3.UP)


func _rescue_distance() -> float:
	return MathUtil.horizontal_distance(_target.global_position, _guarded_eon.global_position)


func _hold_perimeter() -> bool:
	if not is_instance_valid(_guarded_eon) or _intercepting:
		return false
	if not is_instance_valid(_target):
		return false
	if _rescue_distance() <= 75.0:
		_intercepting = true
		return false
	_align_to_terrain(_attack_offset.normalized())
	return true


func set_target(target: Node3D) -> void:
	_target = target


func set_move_speed(speed: float) -> void:
	move_speed = speed


func bind_garrison(anchor: Vector3, tower_index: int = -1, shield: Node3D = null) -> void:
	garrisoned = true
	set_process(true)
	garrison_anchor = Vector3(anchor.x, 0.0, anchor.z)
	garrison_home = Vector3(global_position.x, 0.0, global_position.z)
	garrison_tower_index = tower_index
	_garrison_shield = shield
	_garrison_aggroed = false
	collision_mask |= GARRISON_SHIELD_LAYER
	_ensure_lock_dot()


func is_garrison_aggroed() -> bool:
	return _garrison_aggroed


func set_garrison_aggroed(on: bool) -> void:
	var was := _garrison_aggroed
	_garrison_aggroed = on
	if on and not was:
		reset_garrison_weapons()


func reset_garrison_weapons() -> void:
	pass


func garrison_shield() -> Node3D:
	return _garrison_shield


func get_health() -> int:
	return _hp


func get_max_health() -> int:
	return _max_health


func _collision_shape() -> CollisionShape3D:
	if not is_instance_valid(_hit_shape) or _hit_shape.get_parent() != self:
		_hit_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	return _hit_shape


## World-space center of the hitbox. Follows the shape, not the body's yaw/tilt.
func hit_center() -> Vector3:
	var col := _collision_shape()
	if col != null:
		return col.global_position
	return global_position


## Sphere that contains the hitbox at any orientation.
func hit_radius() -> float:
	return aim_bounds_radius(false)


## The search grid needs the real hitbox even when a boss overrides hit_radius.
func aim_bounds_radius(include_scale := true) -> float:
	var col := _collision_shape()
	if col == null or col.shape == null:
		return 0.0
	if col.shape is BoxShape3D:
		var half := (col.shape as BoxShape3D).size * 0.5
		if not include_scale:
			return half.length()
		var basis := col.global_basis
		return basis.x.length() * half.x + basis.y.length() * half.y + basis.z.length() * half.z
	if col.shape is CapsuleShape3D:
		return (col.shape as CapsuleShape3D).height * 0.5
	if col.shape is SphereShape3D:
		return (col.shape as SphereShape3D).radius
	return 0.0


## Closest point on the hitbox to `from`. Inside the volume, returns `from`.
func closest_aim_point(from: Vector3) -> Vector3:
	var col := _collision_shape()
	if col == null:
		return global_position
	var shape := col.shape
	if shape is CapsuleShape3D:
		return closest_point_on_capsule(from, col.global_transform, shape)
	if shape is SphereShape3D:
		return closest_point_on_sphere(from, col.global_position, shape.radius)
	if shape is BoxShape3D:
		return closest_point_on_box(from, col.global_transform, shape)
	return col.global_position


## Chain reactions test the entire pack. Only hits near the blast boundary
## need the closest point on a capsule. Keep the exact test for boxes and edges.
func within_blast(center: Vector3, radius: float) -> bool:
	var col := _collision_shape()
	if col == null:
		return global_position.distance_to(center) <= radius
	var distance := col.global_position.distance_to(center)
	if distance < radius - 0.01:
		return true
	var shape := col.shape
	if shape is CapsuleShape3D and distance > radius + shape.height * 0.5 + 0.01:
		return false
	return distance_to_hitbox(center) <= radius


func distance_to_hitbox(from: Vector3) -> float:
	return from.distance_to(closest_aim_point(from))


static func closest_point_on_capsule(
	from: Vector3, xf: Transform3D, capsule: CapsuleShape3D
) -> Vector3:
	var radius := maxf(capsule.radius, 0.0)
	var half_cyl := maxf(capsule.height * 0.5 - radius, 0.0)
	var axis := xf.basis.y
	if axis.length_squared() < 0.0001:
		axis = Vector3.UP
	else:
		axis = axis.normalized()
	var a := xf.origin + axis * half_cyl
	var b := xf.origin - axis * half_cyl
	var on_axis := Geometry3D.get_closest_point_to_segment(from, a, b)
	return closest_point_on_sphere(from, on_axis, radius)


static func closest_point_on_sphere(from: Vector3, center: Vector3, radius: float) -> Vector3:
	var rad := maxf(radius, 0.0)
	var delta := from - center
	var dist := delta.length()
	if dist <= rad:
		return from
	if dist < 0.0001:
		return center
	return center + delta * (rad / dist)


static func closest_point_on_box(from: Vector3, xf: Transform3D, box: BoxShape3D) -> Vector3:
	var local := xf.affine_inverse() * from
	var half := box.size * 0.5
	var clamped := Vector3(
		clampf(local.x, -half.x, half.x),
		clampf(local.y, -half.y, half.y),
		clampf(local.z, -half.z, half.z)
	)
	return xf * clamped


## Extra HP percent added when entering this level (L1=0, L7+=8%).
static func hp_increment_for_level(level: int) -> float:
	match maxi(level, 0):
		0, 1:
			return 0.0
		2:
			return 0.01
		3:
			return 0.02
		4:
			return 0.03
		5:
			return 0.05
		6:
			return 0.07
		_:
			return 0.08


## Running HP bonus at `level` (L6=18%, then +8% of base per level).
static func hp_bonus_for_level(level: int) -> float:
	var lv := maxi(level, 1)
	if lv <= 1:
		return 0.0
	if lv >= 6:
		return 0.18 + 0.08 * float(lv - 6)
	var total := 0.0
	for n in range(2, lv + 1):
		total += hp_increment_for_level(n)
	return total


static func scaled_health_for_level(base: int, level: int) -> int:
	var scaled := roundf(float(base) * (1.0 + hp_bonus_for_level(level)))
	if base > 0:
		return maxi(int(scaled), 1)
	return 0


## Scale current max HP by the run level curve. No-op at level 1.
func apply_level_hp(level: int) -> void:
	var scaled := scaled_health_for_level(_max_health, level)
	if scaled == _max_health:
		return
	_max_health = scaled
	_hp = _max_health


## Scale speed / contact damage / HP by retry difficulty (floor). No-op at 0%.
func apply_difficulty(bonus: float) -> void:
	if bonus <= 0.0:
		return
	move_speed = float(_scaled_stat(move_speed, bonus))
	contact_damage = _scaled_stat(float(contact_damage), bonus)
	_max_health = _scaled_stat(float(_max_health), bonus)
	_hp = _max_health


static func _scaled_stat(base: float, bonus: float) -> int:
	var scaled := floorf(base * (1.0 + maxf(bonus, 0.0)))
	if base > 0.0:
		return maxi(int(scaled), 1)
	return 0


func is_alive() -> bool:
	return _hp > 0


## Returns true if the pill died from this hit. Lethal hits skip knockback.
func take_damage(
	amount: int,
	hit_dir: Vector3 = Vector3.ZERO,
	is_crit: bool = false,
	knockback_speed: float = HIT_KNOCKBACK_SPEED,
	weapon_family: StringName = &""
) -> bool:
	if amount <= 0 or _hp <= 0:
		return false
	var state: RunUpgradeState
	if weapon_family != &"" and is_inside_tree():
		state = get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
		if state != null:
			var boss := is_in_group("boss")
			if not state.permanent_bonuses.is_empty():
				amount = state.permanent_damage(amount, _hp, get_max_health(), boss)
			amount = state.combat_bonus.outgoing(get_tree(), amount, _hp, get_max_health(), boss)
	var dealt := mini(amount, _hp)
	var stats: RunDamageStatsScript = null
	if weapon_family != StringName():
		stats = RunDamageStatsScript.find_in_tree(get_tree())
		if stats != null:
			stats.record(weapon_family, dealt)
	_hp = maxi(_hp - amount, 0)
	if dealt > 0:
		damage_confirmed.emit(is_crit, _hp == 0)
	if state != null:
		state.apply_vampirism(dealt, self)
	# Show rolled hit damage (incl. crit / overkill), not HP remaining.
	_spawn_damage_float(amount, is_crit)
	if garrisoned:
		_alert_garrison_pack()
	var is_lethal := _hp <= 0
	if _insect_loop != &"":
		EnemyAudio.play(self, _death_sound if is_lethal else _hurt_sound, global_position)
	if not is_lethal:
		if dealt > 0 and _goo_cooldown_left <= 0.0:
			var blood_scale := _blood_scale()
			if blood_scale > 0.0:
				CrawlerGoo.spawn_hit(self, hit_dir, blood_scale)
				_goo_cooldown_left = HIT_FRAGMENT_COOLDOWN_SEC
		_try_spawn_hit_fragments(hit_dir, is_crit, weapon_family, false)
	_try_spawn_hit_sparks(hit_dir, is_crit, weapon_family, is_lethal)
	if is_lethal:
		if stats != null:
			stats.record_kill(weapon_family)
		var from_pos := global_position
		if hit_dir.length_squared() > 0.0001:
			from_pos = global_position - hit_dir.normalized()
		var center := hit_center()
		var max_hp := get_max_health()
		_die(from_pos, weapon_family)
		if state != null:
			state.combat_bonus.on_kill(state.get_tree(), center, weapon_family, max_hp)
		return true
	if hit_dir.length_squared() > 0.0001:
		_hit_velocity = hit_knockback_velocity_for(hit_dir, knockback_speed)
	return false


func apply_stun(duration_sec: float) -> void:
	if _hp <= 0:
		return
	_stun_left = maxf(_stun_left, maxf(duration_sec, 0.0))


func is_stunned() -> bool:
	return _stun_left > 0.0


func _spawn_damage_float(amount: int, is_crit: bool = false) -> void:
	DamageFloat.spawn_world(self, amount, DAMAGE_FLOAT_HEIGHT_M, is_crit)


func _tick_hit_effect_cooldowns(delta: float) -> void:
	_goo_cooldown_left = maxf(_goo_cooldown_left - delta, 0.0)
	_hit_fragment_cooldown_left = maxf(_hit_fragment_cooldown_left - delta, 0.0)


func repel_from_shield(origin: Vector3) -> void:
	var away := (global_position - origin).slide(Vector3.UP)
	if away.is_zero_approx():
		away = Vector3.RIGHT.rotated(Vector3.UP, float(get_instance_id() % 360) * PI / 180.0)
	_shield_velocity = away.normalized() * SHIELD_PUSH_SPEED
	_hit_velocity = Vector3.ZERO


func _shield_motion(delta: float) -> Vector3:
	var start := _shield_velocity
	_shield_velocity = start.move_toward(Vector3.ZERO, SHIELD_PUSH_SPEED * delta / SHIELD_PUSH_SEC)
	return (start + _shield_velocity) * 0.5 * delta


func _tick_shield_push(delta: float, grounded := true) -> bool:
	if _shield_velocity.is_zero_approx():
		return false
	velocity = Vector3.ZERO
	move_and_collide(_shield_motion(delta))
	if grounded:
		_snap_to_terrain()
	return true


func _shelter_from_storm(delta: float) -> bool:
	var storm = Sandstorm.at(self)
	if storm == null or storm.exposure(global_position) < 0.5:
		return false
	velocity = Vector3.ZERO
	_hit_velocity = Vector3.ZERO
	_tick_hit_effect_cooldowns(delta)
	# A stationary enemy hurts on impact only, without a bite or repeated hits.
	var touching := contact_damage > 0 and _is_touching_target()
	if touching and not _in_contact:
		_apply_contact_damage(0.5)
		_damage_timer = DAMAGE_INTERVAL_SEC
	_in_contact = touching
	return true


func _physics_process(delta: float) -> void:
	if not _shelter_from_storm(delta):
		_tick_swarm(delta)


func _tick_swarm(delta: float) -> void:
	_tick_hit_effect_cooldowns(delta)
	if _tick_shield_push(delta):
		return
	if _target == null or not is_instance_valid(_target):
		queue_free()
		return

	if not _blocks_behind_despawn() and should_despawn_enemy(
		_target.global_position, _target_facing_xz(), global_position
	):
		queue_free()
		return

	_update_chase(delta)
	var to_target := _seek_offset_xz()
	to_target.y = 0.0

	if _is_spawn_active():
		velocity = Vector3.ZERO
		velocity += _hit_velocity
		_hit_velocity = _hit_velocity.move_toward(
			Vector3.ZERO,
			HIT_KNOCKBACK_SPEED / maxf(HIT_KNOCKBACK_DECAY_SEC, 0.001) * delta
		)
		move_and_slide()
		_snap_to_terrain()
		_align_to_terrain(_flat_seek_to_target())
		_after_move(delta)
		return

	_stun_left = maxf(_stun_left - delta, 0.0)
	if _stun_left > 0.0:
		velocity = Vector3.ZERO
		_hit_velocity = Vector3.ZERO
		move_and_slide()
		_snap_to_terrain()
		_update_contact(delta)
		_after_move(delta)
		return

	var seek := Vector3(to_target.x, 0.0, to_target.z)
	if _attacks_eon and is_instance_valid(_guarded_eon):
		# Lunge inward in staggered waves and remain dangerous to passing players.
		_strike_phase += delta * 3.5
		var goal := _guarded_eon.global_position + _attack_offset * (0.81 + 0.19 * cos(_strike_phase))
		velocity = ((goal - global_position) * 6.0).limit_length(move_speed)
		velocity.y = 0.0
	elif seek.length_squared() > 0.01:
		_last_seek_dir = seek.normalized()
		velocity = _last_seek_dir * _get_move_speed()
	elif _last_seek_dir.length_squared() > 0.01:
		# On top of / overlapping the player — keep charging; don't drop to a standstill.
		velocity = _last_seek_dir * _get_move_speed()
	else:
		velocity = Vector3.ZERO
	velocity += _hit_velocity
	_hit_velocity = _hit_velocity.move_toward(
		Vector3.ZERO,
		HIT_KNOCKBACK_SPEED / maxf(HIT_KNOCKBACK_DECAY_SEC, 0.001) * delta
	)

	move_and_slide()
	_snap_to_terrain()
	_align_to_terrain(_flat_seek_to_target() if _attacks_eon else _flat_velocity_dir())
	_sync_anim_speed()
	_update_contact(delta)
	_after_move(delta)


func _is_spawn_active() -> bool:
	return _anim != null and _anim.is_spawn_active()


func get_sand_burst_scale_mult() -> float:
	return _get_crawler_visual_scale_mult()


func get_hit_fragment_kit() -> PackedScene:
	return preload("res://assets/vfx/meshes/enemy_fragments/crawler_fragments.glb")


func get_hit_fragment_scale_mult(is_lethal: bool = false) -> float:
	var size_mult := (
		HIT_FRAGMENT_KILL_SCALE_MULT if is_lethal else HIT_FRAGMENT_SCALE_MULT
	)
	return get_sand_burst_scale_mult() * size_mult


func get_hit_fragment_count(
	is_crit: bool,
	_weapon_family: StringName = &"",
	is_lethal: bool = false
) -> int:
	# Lethal crawlers use CrawlerDeathBurst (fractured GLB), not hit-fragment chips.
	if is_lethal:
		return 0
	if is_crit:
		return 1
	return 0


func _hit_fragment_priority(is_crit: bool, is_lethal: bool) -> DebrisBudgetScript.Priority:
	if is_lethal:
		return DebrisBudgetScript.Priority.KILL
	if is_crit:
		return DebrisBudgetScript.Priority.CRIT
	return DebrisBudgetScript.Priority.NORMAL


func _try_spawn_hit_fragments(
	hit_dir: Vector3,
	is_crit: bool,
	weapon_family: StringName,
	is_lethal: bool = false
) -> void:
	if not is_lethal and _hit_fragment_cooldown_left > 0.0:
		return
	var kit := get_hit_fragment_kit()
	if kit == null:
		return
	var hit_pos := _hit_fragment_spawn_pos(hit_dir)
	var count := get_hit_fragment_count(is_crit, weapon_family, is_lethal)
	if count <= 0:
		return
	EnemyHitFragmentVfxScript.spawn(
		get_tree(),
		kit,
		hit_pos,
		hit_dir,
		count,
		get_hit_fragment_scale_mult(is_lethal),
		_terrain,
		is_lethal,
		weapon_family,
		Color(0.0, 0.0, 0.0, 0.0),
		false,
		_hit_fragment_priority(is_crit, is_lethal)
	)
	_hit_fragment_cooldown_left = HIT_FRAGMENT_COOLDOWN_SEC


func _hit_fragment_spawn_pos(hit_dir: Vector3) -> Vector3:
	if hit_dir.length_squared() > 0.0001:
		return global_position - hit_dir.normalized() * HIT_FRAGMENT_HIT_OFFSET_M
	return global_position + Vector3(0.0, 0.4, 0.0)


func _try_spawn_hit_sparks(
	_hit_dir: Vector3,
	_is_crit: bool,
	_weapon_family: StringName,
	_is_lethal: bool
) -> void:
	pass


func spawns_climb_dust() -> bool:
	return true


func get_climb_dust_preset() -> SandParticleVfx.BurstPreset:
	return SandParticleVfx.BurstPreset.CLIMB


func get_walk_dust_preset() -> SandParticleVfx.BurstPreset:
	return SandParticleVfx.BurstPreset.HEAVY


func get_walk_dust_shake_strength() -> float:
	return 0.035


func get_walk_dust_shake_radius_m() -> float:
	return 8.0


func get_climb_dust_shake_strength() -> float:
	return 0.22


func get_climb_dust_shake_radius_m() -> float:
	return 18.0


func _get_crawler_visual_scale_mult() -> float:
	return 1.0


func _blood_scale() -> float:
	# Other damage recipients (drones, bosses, etc.) share this base class.
	if is_in_group(&"swarm_crawler") or is_in_group(&"charger_pill"):
		return _get_crawler_visual_scale_mult()
	return 0.0


func _apply_visual_scale() -> void:
	var model := _get_crawler_model()
	var mult := _get_crawler_visual_scale_mult()
	if model != null:
		var base := CrawlerScaleUtil.animated_model_scale(CRAWLER_LIVING_SCALE)
		model.scale = Vector3.ONE * base * mult
	_apply_sand_marker_positions(mult)


func _apply_sand_marker_positions(mult: float) -> void:
	var skin := get_node_or_null("Visual") as Node3D
	if skin == null:
		return
	for marker_name in SAND_MARKER_NAMES:
		var marker := skin.get_node_or_null(marker_name) as Node3D
		if marker == null:
			continue
		var key := marker.get_instance_id()
		if not _sand_marker_base_positions.has(key):
			_sand_marker_base_positions[key] = marker.position
		marker.position = _sand_marker_base_positions[key] * mult


func _apply_hitbox_scale() -> void:
	var mult := _get_crawler_visual_scale_mult()
	contact_radius_m = CONTACT_RADIUS_M * mult
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null or not col.shape is CapsuleShape3D:
		return
	var capsule := (col.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
	capsule.radius = COLLISION_RADIUS * mult
	capsule.height = COLLISION_HEIGHT * mult
	col.shape = capsule
	col.position.y = COLLISION_CENTER_Y * mult


func _get_crawler_model() -> Node3D:
	var visual := get_node_or_null("Visual") as Node3D
	if visual == null:
		return null
	return visual.get_node_or_null("Model") as Node3D


func _get_death_burst_transform() -> Transform3D:
	var model := _get_crawler_model()
	if model != null:
		return CrawlerScaleUtil.death_burst_transform(model)
	return global_transform


func _find_anim_controller() -> CrawlerAnimController:
	var skin := get_node_or_null("Visual")
	if skin == null:
		return null
	return skin.find_child("CrawlerAnimController", true, false) as CrawlerAnimController


func _find_sand_footsteps() -> CrawlerSandFootstepsScript:
	var skin := get_node_or_null("Visual")
	if skin == null:
		return null
	return skin.find_child("CrawlerSandFootsteps", true, false) as CrawlerSandFootstepsScript


func _on_spawn_finished() -> void:
	_sync_anim_speed()
	EnemyAudio.follow(self, _insect_loop)


func _sync_anim_speed() -> void:
	if _anim == null or _is_spawn_active():
		return
	_anim.set_move_speed(_get_move_speed())


func _orient_toward_target() -> void:
	_align_to_terrain(_flat_seek_to_target())


func _orient_to_velocity() -> void:
	_align_to_terrain(_flat_velocity_dir())


func _flat_seek_to_target() -> Vector3:
	return _seek_offset_xz()


func _seek_offset_xz() -> Vector3:
	if _target == null or not is_instance_valid(_target):
		return Vector3.ZERO
	var goal := _target.global_position
	if _attacks_eon and is_instance_valid(_guarded_eon):
		goal = _guarded_eon.global_position
	elif garrisoned:
		goal = _garrison_goal_xz()
	var to_target := goal - global_position
	to_target.y = 0.0
	return to_target


func _garrison_goal_xz() -> Vector3:
	tick_garrison_aggro(_target.global_position)
	if _garrison_aggroed:
		return Vector3(_target.global_position.x, 0.0, _target.global_position.z)
	return _garrison_idle_goal_xz()


func _garrison_idle_goal_xz() -> Vector3:
	return garrison_anchor


func tick_garrison_aggro(player_pos: Vector3) -> void:
	if not garrisoned:
		return
	var to_me := Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z).length()
	if to_me <= GARRISON_AGGRO_M:
		_alert_garrison_pack()


func _alert_garrison_pack() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var garrison := tree.get_first_node_in_group("bonus_tower_garrison")
	if garrison != null and garrison.has_method("alert_from_unit"):
		garrison.alert_from_unit(self)


func _ensure_lock_dot() -> void:
	if _lock_dot != null and is_instance_valid(_lock_dot):
		_place_lock_dot()
		return
	_lock_dot = Sprite3D.new()
	_lock_dot.name = "GarrisonLockDot"
	_lock_dot.texture = _lock_dot_texture()
	_lock_dot.pixel_size = LOCK_DOT_PIXEL_SIZE
	_lock_dot.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_lock_dot.shaded = false
	_lock_dot.no_depth_test = true
	_lock_dot.double_sided = true
	_lock_dot.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	_lock_dot.modulate = LOCK_DOT_COLOR
	_lock_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lock_dot.top_level = true
	add_child(_lock_dot)
	_place_lock_dot()


func _place_lock_dot() -> void:
	if _lock_dot == null or not is_instance_valid(_lock_dot) or not is_inside_tree():
		return
	_lock_dot.global_position = global_position + Vector3(0.0, _lock_dot_world_height(), 0.0)


func _lock_dot_world_height() -> float:
	var visual_top := _visual_top_offset_y()
	if visual_top > 0.2:
		return visual_top + LOCK_DOT_CLEARANCE_M
	return _collision_top_offset_y() + LOCK_DOT_CLEARANCE_M


func _visual_top_offset_y() -> float:
	var model := _get_crawler_model()
	if model != null and is_inside_tree():
		var aabb := CrawlerScaleUtil.combined_mesh_global_aabb(model)
		if aabb.size.y > 0.05:
			return aabb.position.y + aabb.size.y - global_position.y
	var cube := get_node_or_null("Cube") as MeshInstance3D
	if cube != null and cube.mesh is BoxMesh:
		return cube.position.y + (cube.mesh as BoxMesh).size.y * 0.5 * cube.scale.y
	return 0.0


func _collision_top_offset_y() -> float:
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null or col.shape == null:
		return 1.6
	if col.shape is CapsuleShape3D:
		var capsule := col.shape as CapsuleShape3D
		return col.position.y + capsule.height * 0.5
	if col.shape is BoxShape3D:
		var box := col.shape as BoxShape3D
		return col.position.y + box.size.y * 0.5
	return col.position.y + 1.2


static var _lock_dot_tex: Texture2D


static func _lock_dot_texture() -> Texture2D:
	if _lock_dot_tex != null:
		return _lock_dot_tex
	var img := Image.create(LOCK_DOT_TEX_PX, LOCK_DOT_TEX_PX, false, Image.FORMAT_RGBA8)
	var center := Vector2((LOCK_DOT_TEX_PX - 1) * 0.5, (LOCK_DOT_TEX_PX - 1) * 0.5)
	var radius := float(LOCK_DOT_TEX_PX) * 0.42
	var feather := float(LOCK_DOT_TEX_PX) * 0.08
	for y in LOCK_DOT_TEX_PX:
		for x in LOCK_DOT_TEX_PX:
			var dist := Vector2(x, y).distance_to(center)
			var alpha := clampf(1.0 - (dist - radius) / maxf(feather, 0.001), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.12, 0.08, alpha))
	_lock_dot_tex = ImageTexture.create_from_image(img)
	return _lock_dot_tex


func _target_facing_xz() -> Vector3:
	if _target != null and is_instance_valid(_target) and _target is GliderPlayer:
		var fwd := MathUtil.yaw_forward((_target as GliderPlayer).get_yaw())
		if fwd.length_squared() >= 0.0001:
			return fwd.normalized()
	return Vector3(-1.0, 0.0, 0.0)


func _flat_velocity_dir() -> Vector3:
	return Vector3(velocity.x, 0.0, velocity.z)


func _compute_collision_bottom_y() -> float:
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null or col.shape == null:
		return 0.0
	if col.shape is CapsuleShape3D:
		var capsule := col.shape as CapsuleShape3D
		return col.position.y - capsule.height * 0.5
	if col.shape is BoxShape3D:
		var box := col.shape as BoxShape3D
		return col.position.y - box.size.y * 0.5
	return col.position.y


func _snap_to_terrain() -> void:
	if _terrain == null:
		return
	# Dunes are static for the run. Reuse height only at identical XZ,
	# including when a stationary unit has been moved vertically.
	var pos := global_position
	var at := Vector2(pos.x, pos.z)
	if at != _height_at:
		_ground_height = _terrain.sample_height(pos.x, pos.z)
		_height_at = at
	pos.y = _ground_height - _collision_bottom_y + GROUND_CLEARANCE_M
	if pos != global_position:
		global_position = pos


func _terrain_normal() -> Vector3:
	var pos := global_position
	var at := Vector2(pos.x, pos.z)
	if at == _slope_at:
		return _ground_normal
	var travel_sq := at.distance_squared_to(_slope_at)
	if travel_sq < _slope_step * _slope_step and is_instance_valid(_target):
		var rider := _target.global_position
		if at.distance_squared_to(Vector2(rider.x, rider.z)) > DETAILED_SLOPE_RANGE_M * DETAILED_SLOPE_RANGE_M:
			return _ground_normal
	# Stagger the first refresh after spawning or teleporting a pack.
	# Position keeps this deterministic without consuming a gameplay roll.
	_slope_step = SLOPE_REFRESH_M
	if travel_sq > TERRAIN_NORMAL_EPSILON * TERRAIN_NORMAL_EPSILON:
		_slope_step *= (1 + posmod(hash(at), 4)) * 0.25
	_ground_normal = _terrain.sample_normal(pos.x, pos.z, TERRAIN_NORMAL_EPSILON)
	_slope_at = at
	return _ground_normal


func _align_to_terrain(flat_forward: Vector3) -> void:
	if _terrain == null:
		return
	var forward := flat_forward
	if forward.length_squared() < 0.0001:
		forward = -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() > 0.0001:
		forward = forward.normalized()
	var normal := _terrain_normal()
	forward = forward.slide(normal)
	if forward.length_squared() < 0.0001:
		return
	var target_basis := Basis.looking_at(forward, normal).orthonormalized()
	global_transform.basis = global_transform.basis.slerp(target_basis, TERRAIN_ALIGN_BLEND)


func _die(from_pos: Vector3, weapon_family: StringName = &"") -> void:
	set_physics_process(false)
	var collision := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collision != null:
		collision.disabled = true
	var burst_xf := _get_death_burst_transform()
	var burst_scale := (
		CrawlerScaleUtil.death_burst_scale(CRAWLER_LIVING_SCALE, CRAWLER_FRACTURED_BURST_MULT)
		* _get_crawler_visual_scale_mult()
	)
	var visual := get_node_or_null("Visual")
	if visual != null:
		visual.visible = false
	death_sparks_emitted = true
	CrawlerDeathBurstScript.spawn(
		get_tree(),
		burst_xf,
		from_pos,
		burst_scale,
		_terrain,
		weapon_family,
		DEATH_BURST_MAX_SHARDS,
		DebrisBudgetScript.Priority.DEATH_BURST
	)
	VestigeDropScript.try_from_corpse(get_tree(), global_position, from_pos, _terrain)
	died.emit()
	queue_free()


## Subclasses adjust chase behavior (e.g. aggro speed ramp).
func _update_chase(_delta: float) -> void:
	pass


## Garrisoned units and sphere-bound scarabs should not cull when the player faces away.
func _blocks_behind_despawn() -> bool:
	return garrisoned or is_instance_valid(_guarded_eon)


## Subclasses clamp or leash after the shared move/snap step.
func _after_move(_delta: float) -> void:
	pass


func _get_move_speed() -> float:
	return move_speed * chase_speed_mult


## XZ proximity with a height gate so airborne flyovers don't clip/damage.
func _update_contact(delta: float) -> void:
	var touching := _is_touching_target()
	if touching:
		if not _in_contact:
			_tick_contact()
			_damage_timer = DAMAGE_INTERVAL_SEC
		else:
			_damage_timer = maxf(_damage_timer - delta, 0.0)
			if _damage_timer <= 0.0:
				_tick_contact()
				_damage_timer = DAMAGE_INTERVAL_SEC
	else:
		_damage_timer = 0.0
	_in_contact = touching


func _is_touching_target() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	var delta := _target.global_position - global_position
	# Player jumping / gliding above the pill — no shove or damage.
	if delta.y > contact_max_above_m:
		return false
	var flat := Vector2(delta.x, delta.z)
	return flat.length() <= contact_radius_m


static func is_vertical_contact(player_y: float, pill_y: float, max_above_m: float = CONTACT_MAX_ABOVE_M) -> bool:
	return (player_y - pill_y) <= max_above_m


func _tick_contact() -> void:
	EnemyAudio.play(self, _contact_sound, global_position)
	_apply_knockback()
	_apply_contact_damage()


func _apply_knockback() -> void:
	if _target == null or not is_instance_valid(_target):
		return
	var away := knockback_velocity_for(global_position, _target.global_position)
	if _target.has_method("queue_knockback"):
		_target.queue_knockback(away)
	elif _target is RigidBody3D:
		var rigid := _target as RigidBody3D
		rigid.apply_central_impulse(away * maxf(rigid.mass, 0.01))


func _apply_contact_damage(scale_factor := 1.0) -> void:
	var health := get_tree().get_first_node_in_group("player_health")
	if health == null or not health.has_method("take_damage"):
		return
	health.take_damage(roundi(contact_damage * scale_factor))


## Horizontal shove (+ slight up) applied as velocity delta via GliderPlayer.queue_knockback.
static func knockback_velocity_for(
	pill_pos: Vector3,
	body_pos: Vector3,
	speed: float = KNOCKBACK_SPEED,
	up: float = KNOCKBACK_UP_SPEED
) -> Vector3:
	var away := body_pos - pill_pos
	away.y = 0.0
	if away.length_squared() < 0.0001:
		away = Vector3(1.0, 0.0, 0.0)
	else:
		away = away.normalized()
	return Vector3(away.x * speed, up, away.z * speed)


## Horizontal shove along the bullet's travel direction. Lethal hits should not call this.
static func hit_knockback_velocity_for(
	hit_dir: Vector3,
	speed: float = HIT_KNOCKBACK_SPEED
) -> Vector3:
	var along := Vector3(hit_dir.x, 0.0, hit_dir.z)
	if along.length_squared() < 0.0001:
		along = Vector3(-1.0, 0.0, 0.0)
	else:
		along = along.normalized()
	return Vector3(along.x * speed, 0.0, along.z * speed)


## Legacy impulse helper (mass-scaled); prefer knockback_velocity_for + queue_knockback.
static func knockback_impulse_for(
	pill_pos: Vector3,
	body_pos: Vector3,
	body_mass: float,
	impulse_strength: float = 7.5,
	up: float = 0.22
) -> Vector3:
	var vel := knockback_velocity_for(pill_pos, body_pos, impulse_strength, up * impulse_strength)
	return vel * maxf(body_mass, 0.01)


## Westbound spawn X (more negative = ahead) and lateral Z offset.
static func spawn_offset_xz(
	ahead_min_m: float,
	ahead_max_m: float,
	spread_m: float,
	rng: RandomNumberGenerator
) -> Vector2:
	var ahead := rng.randf_range(ahead_min_m, ahead_max_m)
	var z_off := rng.randf_range(-spread_m, spread_m)
	return Vector2(-ahead, z_off)


## Turning alone must never clear enemies ahead on the westbound route.
static func should_despawn_enemy(origin: Vector3, facing_xz: Vector3, pos: Vector3) -> bool:
	var offset := Vector2(pos.x - origin.x, pos.z - origin.z)
	if offset.length_squared() > MAX_DESPAWN_DISTANCE_M * MAX_DESPAWN_DISTANCE_M:
		return true
	return offset.x > BEHIND_MARGIN_M and is_behind_facing(origin, facing_xz, pos)


## True when `pos` is more than `margin_m` behind `origin` along facing.
static func is_behind_facing(
	origin: Vector3,
	facing_xz: Vector3,
	pos: Vector3,
	margin_m: float = BEHIND_MARGIN_M
) -> bool:
	var fwd := Vector3(facing_xz.x, 0.0, facing_xz.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(-1.0, 0.0, 0.0)
	else:
		fwd = fwd.normalized()
	var to := Vector3(pos.x - origin.x, 0.0, pos.z - origin.z)
	return to.dot(fwd) < -maxf(margin_m, 0.0)


static func active_cap_for_level(level: int, min_cap: int = 15, max_cap: int = 108) -> int:
	var t := clampf(float(level - 1) / 39.0, 0.0, 1.0)
	return int(roundf(lerpf(float(min_cap), float(max_cap), t)))


static func move_speed_for_level(_level: int) -> float:
	return DEFAULT_SPEED


static func ahead_range_for_level(level: int) -> Vector2:
	var t := clampf(float(level - 1) / 39.0, 0.0, 1.0)
	var min_ahead := lerpf(SPAWN_AHEAD_MIN_LEVEL_1_M, SPAWN_AHEAD_MIN_LEVEL_40_M, t)
	return Vector2(min_ahead, SPAWN_AHEAD_MAX_M)


static func z_spread_for_level(level: int) -> float:
	var t := clampf(float(level - 1) / 39.0, 0.0, 1.0)
	return lerpf(25.0, 55.0, t)
