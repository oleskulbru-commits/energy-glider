class_name PlayerRig
extends Node3D

signal tower_departed

## Open practice courses use the old start. Home 00 faces west with its door at -8.4 m.
const SPAWN_EAST_OFFSET_M := 40.0
const HANGAR_START_X := -2.0
## Clear the 20 m visit trigger while still inside the 30 m hub.
const SPAWN_WEST_OFFSET_M := 25.0
const SPAWN_YAW_WEST := -PI / 2.0

@export var terrain_manager_path: NodePath

const Pad := preload("res://scripts/input/controller_input.gd")
var weapon_targeting := WeaponTargeting.new()
var stick_aim_scale := 1.0

var _glider: GliderPlayer
const GliderInputScript = preload("res://scripts/input/glider_input.gd")
const GliderPhysicsScript = preload("res://scripts/player/glider_physics.gd")

var _input: GliderInputScript
var _camera: GliderCamera
var _terrain_manager: TerrainManager
var _look_input_enabled := false
var _spawn_position := Vector3.ZERO
var _spawn_yaw := 0.0
var _spawn_pose_ready := false


func _ready() -> void:
	add_to_group("player_rig")
	_glider = get_node_or_null("Glider") as GliderPlayer
	_input = get_node_or_null("GliderInput") as GliderInputScript

	if _glider != null:
		_camera = _glider.get_node_or_null("GliderCamera") as GliderCamera
		if _camera == null:
			_camera = _glider.get_node_or_null("Camera3D") as GliderCamera
		_glider.set_piloted(true)
		_glider.boost_engaged.connect(_boost_feedback)
		_glider.landed.connect(_landing_feedback)
	var health := get_node_or_null("PlayerHealth") as PlayerHealth
	if health:
		health.damaged.connect(_damage_feedback)

	if terrain_manager_path != NodePath():
		_terrain_manager = get_node_or_null(terrain_manager_path) as TerrainManager

	add_to_group("preferences_listener")
	apply_preferences()
	_update_terrain_track_node()
	call_deferred("_setup_west_start_pose")


func _setup_west_start_pose() -> void:
	if _glider == null:
		return

	var origin_x := 0.0
	var origin_z := 0.0
	if _terrain_manager != null:
		origin_x = _terrain_manager.run_origin.x
		origin_z = _terrain_manager.run_origin.y

	var spawn_x := origin_x + SPAWN_EAST_OFFSET_M
	if _terrain_manager != null and _terrain_manager.home_hangar:
		spawn_x = origin_x + HANGAR_START_X
	var spawn_z := origin_z
	var spawn_y := _glider.global_position.y
	if _terrain_manager != null:
		spawn_y = (
			_terrain_manager.sample_height(spawn_x, spawn_z)
			+ GliderPhysicsScript.BASE_HEIGHT
			+ 0.05
		)
		_terrain_manager.ensure_loaded_at(Vector3(spawn_x, spawn_y, spawn_z))

	_glider.teleport_to(Vector3(spawn_x, spawn_y, spawn_z), SPAWN_YAW_WEST)
	_glider.velocity = Vector3.ZERO
	if _camera != null:
		_camera.reset_follow_state()
		_camera.snap_follow_yaw(SPAWN_YAW_WEST)
		snap_camera_now()
	_capture_spawn_pose()
	capture_look_mouse()


func _capture_spawn_pose() -> void:
	if _glider == null:
		return
	_spawn_position = _glider.global_position
	_spawn_yaw = _glider.get_yaw()
	_spawn_pose_ready = true


func get_spawn_position() -> Vector3:
	if not _spawn_pose_ready:
		_capture_spawn_pose()
	return _spawn_position


func get_spawn_yaw() -> float:
	if not _spawn_pose_ready:
		_capture_spawn_pose()
	return _spawn_yaw


func reset_to_spawn() -> void:
	if _glider == null:
		return
	if not _spawn_pose_ready:
		_capture_spawn_pose()

	if _terrain_manager != null:
		_terrain_manager.ensure_loaded_at(_spawn_position)
	_glider.teleport_to(_spawn_position, _spawn_yaw)
	_glider.velocity = Vector3.ZERO
	var health := get_node_or_null("PlayerHealth")
	if health != null and health.has_method("reset_full"):
		health.reset_full()
	if _camera != null:
		_camera.reset_follow_state()
		_camera.snap_follow_yaw(_spawn_yaw)
		snap_camera_now()
	capture_look_mouse()


func snap_camera_now() -> void:
	if _camera == null:
		return
	_camera.request_hard_snap()
	_update_glider_camera(1.0)


func _physics_process(delta: float) -> void:
	if _camera == null or _glider == null:
		return
	if Pad.device >= 0 and _look_input_enabled and not _glider.is_run_ended():
		var stick := Pad.look()
		if not stick.is_zero_approx() and _should_enable_look_input():
			if GameSettings.preferences.get("inverted", false):
				stick.y = -stick.y
			if Pad.assist and Input.is_action_pressed(&"aim"):
				stick *= stick_aim_scale
			_camera.apply_stick_input(stick, delta)
	_update_glider_camera(delta)


func _boost_feedback() -> void:
	if _look_input_enabled:
		Pad.pulse(0.24, 0.32, 0.11)


func _landing_feedback(speed: float) -> void:
	if _look_input_enabled and speed > 2.0:
		var weight := smoothstep(2.0, 14.0, speed)
		Pad.pulse(0.1 * weight, 0.15 + 0.58 * weight, 0.08 + weight * 0.09)


func _damage_feedback(amount: int) -> void:
	if _look_input_enabled:
		Pad.pulse(0.42, 0.26 + 0.46 * clampf(amount / 20.0, 0.0, 1.0), 0.14)


func _process(_delta: float) -> void:
	if not _look_input_enabled or not _should_enable_look_input():
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if not _should_enable_look_input():
		return

	if event.is_action_pressed("cycle_camera") and _camera != null:
		_camera.cycle_distance_preset()
		return

	if event is InputEventMouseButton and _look_input_enabled and _camera != null:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and (
			mouse.button_index == MOUSE_BUTTON_WHEEL_UP
			or mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN
		):
			var direction := 1.0 if mouse.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			_camera.apply_zoom(direction)
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseMotion and _look_input_enabled and _camera != null:
		var motion := event as InputEventMouseMotion
		var sensitivity := float(GameSettings.preferences.get("sensitivity",100)) / 100.0
		var vertical := -1.0 if GameSettings.preferences.get("inverted",false) else 1.0
		_camera.apply_look_input(motion.relative.x * sensitivity, motion.relative.y * sensitivity * vertical)


func get_glider() -> GliderPlayer:
	if _glider == null:
		_glider = get_node_or_null("Glider") as GliderPlayer
	return _glider


func get_terrain_manager() -> TerrainManager:
	if _terrain_manager == null and terrain_manager_path != NodePath():
		_terrain_manager = get_node_or_null(terrain_manager_path) as TerrainManager
	return _terrain_manager


func get_active_body() -> PhysicsBody3D:
	return _glider


func get_tracking_position() -> Vector3:
	if _glider != null:
		return _glider.global_position
	return global_position


func get_follow_camera() -> GliderCamera:
	return _camera


func is_weapon_aiming() -> bool:
	return _can_aim() and (GameSettings.preferences.get("camera_aim", false) or Input.is_action_pressed("aim"))


func should_show_player_reticle() -> bool:
	return _can_aim() and (GameSettings.always_show_reticle() or Input.is_action_pressed("aim"))


func _can_aim() -> bool:
	if not _look_input_enabled or not _should_enable_look_input():
		return false
	return Pad.device >= 0 or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func weapon_facing_xz() -> Vector3:
	var glider := get_glider()
	var body_forward := Vector3.ZERO
	if glider != null:
		body_forward = MathUtil.yaw_forward(glider.get_yaw())
	var look_forward := body_forward
	if _camera != null:
		look_forward = _camera.get_forward_flat()
	return resolve_weapon_facing_xz(body_forward, look_forward, is_weapon_aiming())


static func resolve_weapon_facing_xz(body_forward: Vector3, look_forward: Vector3, aiming: bool) -> Vector3:
	if aiming:
		var look := Vector3(look_forward.x, 0.0, look_forward.z)
		if look.length_squared() > 0.0001:
			return look.normalized()
	var body := Vector3(body_forward.x, 0.0, body_forward.z)
	if body.length_squared() > 0.0001:
		return body.normalized()
	return Vector3.ZERO


func _update_glider_camera(delta: float) -> void:
	if _glider == null or _camera == null:
		return
	_camera.set_orbit_hold(is_weapon_aiming())
	var steering := _input != null and _input.is_steering() and not _glider.is_run_ended()
	_camera.follow(
		_glider.get_camera_follow_target(),
		_glider.get_camera_follow_yaw(),
		_glider.get_camera_follow_velocity(),
		delta,
		_glider.get_camera_follow_grounded(),
		_terrain_manager,
		steering,
		_glider.get_speed_bonus()
	)


func capture_look_mouse() -> void:
	if not _should_enable_look_input():
		return
	_look_input_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func release_look_mouse() -> void:
	_look_input_enabled = false
	stick_aim_scale = 1.0
	Pad.stop_vibration()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func is_look_input_enabled() -> bool:
	return _look_input_enabled


func _should_enable_look_input() -> bool:
	if get_tree().paused:
		return false
	var director := get_tree().get_first_node_in_group("eon_director") as EonDirector
	if director != null and director.awaiting_death_choice:
		return false
	var weapon := get_tree().get_first_node_in_group("weapon_select_menu") as WeaponSelectMenu
	if weapon != null and weapon.is_open():
		return false
	var upgrade := get_tree().get_first_node_in_group("upgrade_tower_menu") as UpgradeTowerMenu
	if upgrade != null and upgrade.is_open():
		return false
	var pause_menu := PauseMenu.find_menu(get_tree())
	if pause_menu != null and pause_menu.is_open():
		return false
	return true


func teleport_in_front_of(tower_pos: Vector3) -> void:
	if _glider == null:
		return
	var direction := Vector2.LEFT
	if _terrain_manager:
		direction = _terrain_manager.tower_departure_direction(tower_pos)
	var spawn_xz := in_front_xz(tower_pos, direction)
	var yaw := atan2(direction.x, direction.y)
	var spawn_y := _glider.global_position.y
	if _terrain_manager != null:
		spawn_y = (
			_terrain_manager.sample_height(spawn_xz.x, spawn_xz.y)
			+ GliderPhysicsScript.BASE_HEIGHT
			+ 0.05
		)
		_terrain_manager.ensure_loaded_at(Vector3(spawn_xz.x, spawn_y, spawn_xz.y))
	# Carry the approach speed down the route, dropping any vertical motion.
	var speed := _glider.get_horizontal_speed()
	_glider.teleport_to(Vector3(spawn_xz.x, spawn_y, spawn_xz.y), yaw)
	_glider.velocity = Vector3(direction.x, 0.0, direction.y) * speed
	if _camera != null:
		_camera.reset_follow_state()
		_camera.snap_follow_yaw(yaw)
		snap_camera_now()
	tower_departed.emit()


static func in_front_xz(tower_pos: Vector3, direction := Vector2.LEFT) -> Vector2:
	return Vector2(tower_pos.x, tower_pos.z) + direction * SPAWN_WEST_OFFSET_M


func _update_terrain_track_node() -> void:
	var terrain := get_terrain_manager()
	if terrain == null or _glider == null:
		return
	terrain.set_track_node(_glider)


func apply_preferences() -> void:
	if _camera == null:
		return
	_camera.reduced_motion = GameSettings.preferences.get("reduced", false)
	if GameSettings.preferences.has("shake"):
		_camera.speed_shake_enabled = GameSettings.preferences.shake
		_camera.impact_shake_enabled = GameSettings.preferences.shake
	if GameSettings.preferences.has("fov"):
		_camera.camera_fov = GameSettings.preferences.fov
