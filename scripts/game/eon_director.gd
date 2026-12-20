class_name EonDirector
extends Node

signal eon_spawned(position: Vector3)
signal eon_collected
signal integrity_changed(integrity: int)
signal run_started
signal player_died(position: Vector3)
signal objective_changed(text: String)
signal attempt_started

enum Phase { AWAITING_EON, RUNNING, RESCUE }

const RescueHorde := preload("res://scripts/game/rescue_horde.gd")
const WAIT_DAMAGE := 35
const DAY_DAMAGE_PER_SEC := 4.0 / 60.0
const NIGHT_DAMAGE_PER_SEC := 7.0 / 60.0
const INTEGRITY_START := 100
const INTEGRITY_LOSS_PER_DEATH := 34
const DIFFICULTY_FIRST_BONUS := 0.10
const DIFFICULTY_STEP := 0.05
const EON_FIRST_SPAWN_MIN_M := 80.0
const EON_FIRST_SPAWN_MAX_M := 150.0
const EON_RIDGE_SAMPLE_RADIUS_M := 80.0
const EON_RIDGE_SAMPLE_STEPS := 8
const OBJECTIVE_RETRIEVE := "Retrieve the E.O.N"
const HEAD_WEST_DELAY_SEC := 4.0
## Heal applied when re-collecting the E.O.N after a death / Try Again.
const RETRY_PICKUP_HEAL := 50
const HeadWestVoice := preload("res://assets/audio/ui/head_west.mp3")

const EonPickupScene := preload("res://scenes/game/eon_pickup.tscn")
const EonPickupScript := preload("res://scripts/game/eon_pickup.gd")
const LevelLayoutScript = preload("res://scripts/game/level_layout.gd")
const RunDamageStatsScript = preload("res://scripts/game/run_damage_stats.gd")

@export var player_rig_path: NodePath
@export var terrain_manager_path: NodePath
@export var run_score_path: NodePath
@export var expedition_state_path: NodePath
@export var day_night_path: NodePath
@export var death_overlay_delay_sec := 6.0
@export var death_fade_lead_sec := 1.0

## Next westbound upgrade tower (1 = first tower). Updated from LevelProgress.
var next_upgrade_tower_label := "1"

var phase: Phase = Phase.AWAITING_EON
var integrity: int = INTEGRITY_START
var _pending_damage := 0.0
var _horde := RescueHorde.new()
var _observe_in := 0.0
var previous_integrity := INTEGRITY_START
var startup_complete := false
var personal_best := false
var furthest_west := 0.0
var death_position := Vector3.ZERO
var awaiting_death_choice := false
var death_fade_active := false
## Soft retries committed this world (New Game reloads and clears).
var retry_count := 0
## Last defeated boss in this world. Null uses the original spawn.
var checkpoint_tower: UpgradeTower

var _rig: PlayerRig
var _terrain: TerrainManager
var _run_score: RunScore
var _expedition: ExpeditionState
var _day_night: DayNightCycle
var _eon: EonPickupScript
var _spawn_position := Vector3.ZERO
var _spawn_yaw := 0.0
var _run_bootstrapped := false
var _respawn_eon_at_death := false
var _death_overlay_timer: SceneTreeTimer = null
var _death_fade_timer: SceneTreeTimer = null
var _rng := RandomNumberGenerator.new()
var _head_west_voice: AudioStreamPlayer
var _head_west_token := 0


func _ready() -> void:
	add_to_group("eon_director")
	_rng.randomize()
	if player_rig_path != NodePath():
		_rig = get_node_or_null(player_rig_path) as PlayerRig
	if terrain_manager_path != NodePath():
		_terrain = get_node_or_null(terrain_manager_path) as TerrainManager
	if run_score_path != NodePath():
		_run_score = get_node_or_null(run_score_path) as RunScore
	if expedition_state_path != NodePath():
		_expedition = get_node_or_null(expedition_state_path) as ExpeditionState
	if day_night_path != NodePath():
		_day_night = get_node_or_null(day_night_path) as DayNightCycle
	if _day_night == null:
		_day_night = get_tree().get_first_node_in_group("day_night_cycle") as DayNightCycle
	if _day_night != null:
		_day_night.phase_elapsed.connect(_on_phase_elapsed)
	_head_west_voice = AudioStreamPlayer.new()
	_head_west_voice.stream = HeadWestVoice
	_head_west_voice.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_head_west_voice)
	call_deferred("_boot")


func _track_weapons(state: RunUpgradeState) -> void:
	for id in state.owned_weapon_ids():
		var key := "seen_" + id
		if not GameSettings.preferences.get(key,false):
			GameSettings.remember(key,true)


func _boot() -> void:
	var upgrades := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if upgrades != null:
		upgrades.weapons_changed.connect(_track_weapons.bind(upgrades))
		_track_weapons(upgrades)
	await get_tree().process_frame
	await get_tree().process_frame
	const AerialExplosionVfxScript := preload("res://scripts/vfx/aerial_explosion_vfx.gd")
	await AerialExplosionVfxScript.warmup(get_tree())
	_capture_spawn_pose()
	_connect_player()
	_connect_level_progress()
	_sync_next_tower_label()
	_spawn_eon_near_start()
	phase = Phase.AWAITING_EON
	startup_complete = true
	objective_changed.emit(get_objective_text())


func _process(delta: float) -> void:
	if phase == Phase.RUNNING and _rig != null:
		_observe_in -= delta
		if _observe_in <= 0.0:
			_horde.observe(get_tree(), _rig.get_tracking_position())
			_observe_in = 0.1
	if _rig != null and _terrain != null and not awaiting_death_choice:
		furthest_west = maxf(furthest_west, _terrain.run_origin.x - _rig.get_tracking_position().x)
	if _eon == null or not is_awaiting_eon() or _rig == null:
		return
	var glider := _get_glider()
	var run_ended := glider != null and glider.is_run_ended()
	if not can_collect_eon_while(awaiting_death_choice, run_ended):
		return
	var body := _rig.get_active_body()
	if body != null and _eon.try_collect(body):
		_on_eon_collected()
	elif is_rescuing_eon() and not _horde.deployed and body != null:
		if get_eon_distance(body.global_position) <= RescueHorde.SPAWN_RANGE:
			_horde.deploy(self, _terrain, body, _eon)


func _connect_player() -> void:
	var glider := _get_glider()
	if glider == null:
		return
	if not glider.run_ended.is_connected(_on_player_run_ended):
		glider.run_ended.connect(_on_player_run_ended)


func _connect_level_progress() -> void:
	var progress := get_tree().get_first_node_in_group("level_progress")
	if progress == null:
		return
	if progress.has_signal("level_changed") and not progress.level_changed.is_connected(_on_level_changed):
		progress.level_changed.connect(_on_level_changed)


func _on_level_changed(level: int) -> void:
	var previous := next_upgrade_tower_label
	_sync_next_tower_label(level)
	if phase == Phase.RUNNING and next_upgrade_tower_label != previous:
		objective_changed.emit(get_objective_text())


func _sync_next_tower_label(level: int = -1) -> void:
	var tower_n := level
	if tower_n < 1:
		var progress := get_tree().get_first_node_in_group("level_progress")
		if progress != null and progress.has_method("get_current_level"):
			tower_n = int(progress.get_current_level())
		else:
			tower_n = 1
	var max_tower := maxi(LevelLayoutScript.segment_count(), 1)
	next_upgrade_tower_label = str(clampi(tower_n, 1, max_tower))


func _capture_spawn_pose() -> void:
	if _rig == null:
		return
	_spawn_position = _rig.get_spawn_position()
	_spawn_yaw = _rig.get_spawn_yaw()


func _get_glider() -> GliderPlayer:
	if _rig == null:
		return null
	return _rig.get_glider()


func is_awaiting_eon() -> bool:
	return phase == Phase.AWAITING_EON or is_rescuing_eon()


func is_rescuing_eon() -> bool:
	return phase == Phase.RESCUE


func is_run_active() -> bool:
	return phase == Phase.RUNNING


func can_try_again() -> bool:
	return integrity > 0


## Bonus already in effect after `retry_count` soft retries (0 before the first).
func difficulty_bonus() -> float:
	return difficulty_bonus_for_retry_count(retry_count)


## Bonus that will apply if the player presses Try Again now.
func next_try_again_bonus() -> float:
	return difficulty_bonus_for_retry_count(retry_count + 1)


## Retry combat/day-night scaling is off; kept so Try Again can restore it later.
static func difficulty_bonus_for_retry_count(_count: int) -> float:
	return 0.0


## Floor-scaled combat stat. Keeps at least 1 when the base is positive.
static func scaled_stat(base: float, bonus: float) -> int:
	var scaled := floorf(base * (1.0 + maxf(bonus, 0.0)))
	if base > 0.0:
		return maxi(int(scaled), 1)
	return 0


func has_collected_eon() -> bool:
	return _run_bootstrapped


func get_objective_text() -> String:
	if is_rescuing_eon():
		return "Race back to recover the E.O.N"
	if phase == Phase.AWAITING_EON:
		return OBJECTIVE_RETRIEVE
	return "Travel west and get to upgrade tower %s" % next_upgrade_tower_label


func get_eon_position() -> Vector3:
	if _eon == null or not is_instance_valid(_eon):
		return Vector3.ZERO
	return _eon.get_world_position()


func get_eon_distance(from: Vector3) -> float:
	var eon_pos := get_eon_position()
	if eon_pos == Vector3.ZERO:
		return INF
	return MathUtil.horizontal_distance(from, eon_pos)


func should_show_eon_tracker(_from: Vector3) -> bool:
	return should_show_eon_tracker_for(
		is_awaiting_eon(),
		get_eon_position() != Vector3.ZERO
	)


func get_eon_bearing(from: Vector3) -> float:
	var eon_pos := get_eon_position()
	if eon_pos == Vector3.ZERO:
		return NAN
	return MathUtil.bearing_to(from, eon_pos)


func request_try_again() -> void:
	if not awaiting_death_choice or not can_try_again():
		return
	_cancel_death_overlay_timer()
	awaiting_death_choice = false
	_soft_retry()


const RUN_SESSION_PATH := "user://run_session.cfg"
const MAIN_MENU_SCENE := "res://scenes/ui/main_menu.tscn"


func request_main_menu() -> void:
	_save_distance()
	_deposit_vestige_run()
	var tree := get_tree()
	if tree == null:
		return
	tree.paused = false
	tree.change_scene_to_file(MAIN_MENU_SCENE)


func request_restart() -> void:
	_save_distance()
	_deposit_vestige_run()
	var cfg := ConfigFile.new()
	cfg.set_value("terrain", "world_seed", randi())
	cfg.save(RUN_SESSION_PATH)
	get_tree().reload_current_scene()


func _save_distance() -> void:
	personal_best = furthest_west > float(GameSettings.preferences.get("best_west",0.0))
	if personal_best:
		GameSettings.remember("best_west",furthest_west)


func _deposit_vestige_run() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var wallet := tree.get_first_node_in_group("vestige_wallet")
	if wallet != null and wallet.has_method("deposit_run"):
		wallet.deposit_run()


func _clear_vestige_spheres() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var wallet := tree.get_first_node_in_group("vestige_wallet")
	if wallet != null and wallet.has_method("clear_uncollected"):
		wallet.clear_uncollected()


func kill_player_for_debug() -> void:
	var glider := _get_glider()
	if glider != null and not glider.is_run_ended():
		glider.end_run("death")


func _on_phase_elapsed(seconds: float, night: bool) -> void:
	if is_rescuing_eon():
		_damage_eon(seconds * _horde.strength() * (NIGHT_DAMAGE_PER_SEC if night else DAY_DAMAGE_PER_SEC))


func remaining_integrity() -> float:
	return maxf(0.0, integrity - _pending_damage)


func integrity_at_dawn() -> float:
	return maxf(0.0, remaining_integrity() - WAIT_DAMAGE)


func integrity_text(at_dawn := false) -> String:
	var amount := integrity_at_dawn() if at_dawn else remaining_integrity()
	return "%.1f%%" % (ceilf(maxf(0.0, amount * 10.0 - 0.00001)) / 10.0)


func wait_under_attack() -> void:
	if is_rescuing_eon():
		_damage_eon(WAIT_DAMAGE)


func _damage_eon(amount: float) -> void:
	_pending_damage += amount
	var loss := floori(_pending_damage + 0.000001)
	if loss <= 0 or integrity <= 0:
		return
	_pending_damage = maxf(0.0, _pending_damage - loss)
	integrity = maxi(0, integrity - loss)
	integrity_changed.emit(integrity)
	if integrity == 0:
		_pending_damage = 0.0
		var glider := _get_glider()
		if glider != null:
			glider.end_run("death")


func _clear_rescue() -> void:
	_horde.clear()
	for projectile in get_tree().get_nodes_in_group("rescue_projectile"):
		projectile.process_mode = Node.PROCESS_MODE_DISABLED
		projectile.queue_free()


func _on_eon_collected() -> void:
	if is_rescuing_eon():
		var burst := preload("res://scripts/vfx/aerial_explosion_vfx.gd")
		burst.spawn(get_tree(), get_eon_position() + Vector3.UP, null, 3.0, _terrain)
		# A single blast replaces dozens of simultaneous death effects.
		for enemy in get_tree().get_nodes_in_group("swarm_pill"):
			if RescueHorde.kind_of(enemy) >= 0:
				enemy.queue_free()
		_clear_rescue()
	_despawn_eon()
	phase = Phase.RUNNING
	eon_collected.emit()
	var retry_pickup := _run_bootstrapped
	_bootstrap_run()
	if should_heal_on_eon_pickup(retry_pickup):
		_heal_player(RETRY_PICKUP_HEAL)
	_sync_next_tower_label()
	run_started.emit()
	objective_changed.emit(get_objective_text())
	_schedule_head_west_voice()


func _heal_player(amount: int) -> void:
	if amount <= 0 or _rig == null:
		return
	var health := _rig.get_node_or_null("PlayerHealth") as PlayerHealth
	if health == null:
		health = get_tree().get_first_node_in_group("player_health") as PlayerHealth
	if health != null:
		health.heal(amount)


func _schedule_head_west_voice() -> void:
	_head_west_token += 1
	var token := _head_west_token
	_play_head_west_later(token)


func _cancel_head_west_voice() -> void:
	_head_west_token += 1
	if _head_west_voice != null and _head_west_voice.playing:
		_head_west_voice.stop()


func _play_head_west_later(token: int) -> void:
	await get_tree().create_timer(HEAD_WEST_DELAY_SEC, true).timeout
	if token != _head_west_token or phase != Phase.RUNNING:
		return
	if _head_west_voice == null:
		return
	# Muted for filming — restore _head_west_voice.play() when done.


func _bootstrap_run() -> void:
	if _run_bootstrapped:
		if _run_score != null:
			_run_score.set_scoring_enabled(true)
			_run_score.reset_after_death()
		return
	_run_bootstrapped = true
	if _run_score != null:
		_run_score.set_scoring_enabled(true)
	if _expedition != null:
		_expedition.bootstrap_day()


func _on_player_run_ended() -> void:
	var glider := _get_glider()
	if glider == null or glider.get_end_reason() != "death":
		return
	if awaiting_death_choice:
		return
	_clear_rescue()
	_clear_vestige_spheres()
	death_position = _rig.get_tracking_position() if _rig != null else Vector3.ZERO
	# Only re-drop at death if the E.O.N was collected this attempt (despawned).
	# If it is already on the ground awaiting pickup, leave it where it is.
	# Integrity still deteriorates after the first-ever pickup for this run.
	if phase == Phase.RUNNING:
		_horde.observe(get_tree(), death_position)
		var origin_x := _terrain.run_origin.x if _terrain != null else 0.0
		_horde.level = LevelLayoutScript.level_at_world_x(death_position.x, origin_x)
	_respawn_eon_at_death = should_respawn_eon_at_death(phase == Phase.RUNNING)
	phase = Phase.AWAITING_EON
	previous_integrity = integrity
	_save_distance()
	if should_apply_integrity_loss_on_death(_run_bootstrapped):
		integrity = apply_death_integrity_loss(integrity)
		integrity_changed.emit(integrity)
		if integrity <= 0:
			_deposit_vestige_run()
	if death_overlay_delay_sec <= 0.0:
		death_fade_active = true
		_show_death_overlay()
		return
	_cancel_death_timers()
	death_fade_active = false
	var fade_delay := maxf(death_overlay_delay_sec - death_fade_lead_sec, 0.0)
	if fade_delay <= 0.0:
		death_fade_active = true
	else:
		_death_fade_timer = get_tree().create_timer(fade_delay)
		_death_fade_timer.timeout.connect(_on_death_fade_timer_timeout)
	_death_overlay_timer = get_tree().create_timer(death_overlay_delay_sec)
	_death_overlay_timer.timeout.connect(_on_death_overlay_timer_timeout)


func _on_death_fade_timer_timeout() -> void:
	_death_fade_timer = null
	if awaiting_death_choice:
		return
	var glider := _get_glider()
	if glider == null or not glider.is_run_ended() or glider.get_end_reason() != "death":
		return
	death_fade_active = true


func _on_death_overlay_timer_timeout() -> void:
	_death_overlay_timer = null
	if awaiting_death_choice:
		return
	var glider := _get_glider()
	if glider == null or not glider.is_run_ended() or glider.get_end_reason() != "death":
		return
	_show_death_overlay()


func _show_death_overlay() -> void:
	if awaiting_death_choice:
		return
	awaiting_death_choice = true
	if _rig != null:
		_rig.release_look_mouse()
	player_died.emit(death_position)
	objective_changed.emit(get_objective_text())
	_cancel_head_west_voice()


func _cancel_death_timers() -> void:
	if _death_fade_timer != null:
		if _death_fade_timer.timeout.is_connected(_on_death_fade_timer_timeout):
			_death_fade_timer.timeout.disconnect(_on_death_fade_timer_timeout)
		_death_fade_timer = null
	if _death_overlay_timer != null:
		if _death_overlay_timer.timeout.is_connected(_on_death_overlay_timer_timeout):
			_death_overlay_timer.timeout.disconnect(_on_death_overlay_timer_timeout)
		_death_overlay_timer = null
	death_fade_active = false


func _cancel_death_overlay_timer() -> void:
	_cancel_death_timers()


func _soft_retry() -> void:
	_cancel_death_overlay_timer()
	retry_count += 1
	var damage_stats := RunDamageStatsScript.find_in_tree(get_tree())
	if damage_stats != null:
		damage_stats.reset()
	# Teleport first while the run is still ended so proximity pickup cannot fire
	# against a death-spot E.O.N before the player is back at the checkpoint.
	if _rig != null:
		_rig.reset_to_spawn(checkpoint_tower)
	if _run_score != null:
		_run_score.reset_after_death()
	if _respawn_eon_at_death:
		_spawn_eon_at_ground(death_position)
	elif _eon == null or not is_instance_valid(_eon):
		_spawn_eon_near_start()
	_respawn_eon_at_death = false
	var glider := _get_glider()
	if glider != null:
		glider.reset_for_respawn()
	if _rig != null:
		# Snap again after respawn height correction so the camera does not lerp.
		_rig.snap_camera_now()
	if _day_night != null:
		_day_night.apply_difficulty_bonus(difficulty_bonus())
		_day_night.skip_to_dawn()
	phase = Phase.RESCUE
	objective_changed.emit(get_objective_text())
	attempt_started.emit()


func _spawn_eon_near_start() -> void:
	var bearing := _rng.randf_range(0.0, TAU)
	var distance := _rng.randf_range(EON_FIRST_SPAWN_MIN_M, EON_FIRST_SPAWN_MAX_M)
	var offset := MathUtil.yaw_forward(bearing) * distance
	var approx := _spawn_position + offset
	_spawn_eon_at(approx, true)


func _spawn_eon_at_ground(world_pos: Vector3) -> void:
	_spawn_eon_at(world_pos, false)


func _spawn_eon_at(world_pos: Vector3, snap_to_ridge: bool = true) -> void:
	_despawn_eon()
	if _terrain != null:
		_terrain.ensure_loaded_at(world_pos)
	var placed_xz := (
		_pick_ridge_xz(world_pos) if snap_to_ridge else Vector2(world_pos.x, world_pos.z)
	)
	var height := _sample_ground_y(placed_xz.x, placed_xz.y)
	var spawn_pos := Vector3(placed_xz.x, height + 0.08, placed_xz.y)

	_eon = EonPickupScene.instantiate() as EonPickupScript
	add_child(_eon)
	_eon.global_position = spawn_pos
	eon_spawned.emit(spawn_pos)


func _despawn_eon() -> void:
	if _eon != null and is_instance_valid(_eon):
		_eon.queue_free()
	_eon = null


func _pick_ridge_xz(approx: Vector3) -> Vector2:
	var best := Vector2(approx.x, approx.z)
	if _terrain == null:
		return best
	var best_h := _terrain.sample_height(best.x, best.y)
	var steps := maxi(EON_RIDGE_SAMPLE_STEPS, 1)
	for i in steps:
		var angle := float(i) / float(steps) * TAU
		var x := approx.x + cos(angle) * EON_RIDGE_SAMPLE_RADIUS_M
		var z := approx.z + sin(angle) * EON_RIDGE_SAMPLE_RADIUS_M
		var h := _terrain.sample_height(x, z)
		if h > best_h:
			best_h = h
			best = Vector2(x, z)
	var center_h := _terrain.sample_height(approx.x, approx.z)
	if center_h >= best_h:
		return Vector2(approx.x, approx.z)
	return best


func _sample_ground_y(world_x: float, world_z: float) -> float:
	if _terrain != null:
		return _terrain.sample_height(world_x, world_z)
	return 0.0


static func apply_death_integrity_loss(current: int, loss: int = INTEGRITY_LOSS_PER_DEATH) -> int:
	return maxi(current - loss, 0)


static func can_try_again_with_integrity(current: int) -> bool:
	return current > 0


static func should_apply_integrity_loss_on_death(has_collected_eon: bool) -> bool:
	return has_collected_eon


static func should_respawn_eon_at_death(was_carrying_eon: bool) -> bool:
	return was_carrying_eon


static func should_show_eon_tracker_for(phase_awaiting: bool, eon_exists: bool) -> bool:
	return phase_awaiting and eon_exists


static func can_collect_eon_while(awaiting_death: bool, run_ended: bool) -> bool:
	return not awaiting_death and not run_ended


## True for re-pickup after the run was already bootstrapped (post-death continue).
static func should_heal_on_eon_pickup(run_already_bootstrapped: bool) -> bool:
	return run_already_bootstrapped
