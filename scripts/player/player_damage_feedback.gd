class_name PlayerDamageFeedback
extends Node

## Immediate hit reactions and persistent wear on the player's glider.

const CameraImpactShakeScript := preload("res://scripts/player/camera_impact_shake.gd")
const PlayerBlood := preload("res://scripts/vfx/player_blood.gd")
const DamageSparks := preload("res://scripts/vfx/glider_damage_sparks.gd")
const DamageSmoke := preload("res://scripts/vfx/glider_damage_smoke.gd")
const GliderSkinMaterials := preload("res://scripts/player/glider_sand.gd")
const Heartbeat := preload("res://scripts/audio/critical_heartbeat.gd")

const WARNING_ATTACK_SEC := 0.22
const WARNING_RELEASE_SEC := 0.48
const HEAVY_DAMAGE_THRESHOLD := PlayerHealth.HEAVY_DAMAGE_THRESHOLD
const SHAKE_STRENGTH_HEAVY := 0.85
const SHAKE_RADIUS_HEAVY := 38.0
const SHAKE_STRENGTH_LIGHT := 0.28
const SHAKE_RADIUS_LIGHT := 20.0
const FLASH_LIGHT_COLOR := Color(1.0, 0.12, 0.04)
const FLASH_LIGHT_RANGE := 5.5
const FLASH_LIGHT_PEAK := 12.0
const FLASH_LIGHT_FADE_SEC := 0.2

@export var health_path: NodePath = NodePath("../PlayerHealth")
@export var glider_path: NodePath = NodePath("../Glider")
@export var hud_path: NodePath = NodePath("../GliderHUD")

var _health: PlayerHealth
var _glider: GliderPlayer
var _hud: GliderHUD
var _blood: PlayerBlood
var _sparks: DamageSparks
var _skin: GliderSkinMaterials
var _smoke: DamageSmoke
@onready var _heartbeat := Heartbeat.new()
var _critical := false
var _urgency := 0.0
var _strength := 0.0
var _flash_light: OmniLight3D
var _flash_tween: Tween


func _ready() -> void:
	set_process(false)
	add_child(_heartbeat)
	_health = get_node_or_null(health_path) as PlayerHealth
	_glider = get_node_or_null(glider_path) as GliderPlayer
	_hud = get_node_or_null(hud_path) as GliderHUD
	if _glider != null:
		_glider.run_ended.connect(_clear_warning)
		_skin = _glider.get_node_or_null("SandAccumulation") as GliderSkinMaterials
		var board := _glider.get_node_or_null("Visual/GliderSkin/Model/GliderRoot/GliderBoard")
		if board != null:
			_sparks = DamageSparks.new(_glider)
			board.add_child(_sparks)
			_smoke = DamageSmoke.new()
			board.add_child(_smoke)
		_blood = PlayerBlood.new(_glider)
		add_child(_blood)
	if _health != null and not _health.damaged.is_connected(_on_damaged):
		_health.damaged.connect(_on_damaged)
		_health.health_changed.connect(_on_health_changed)
		_on_health_changed(_health.get_current(), _health.get_max())


func _on_health_changed(current: int, maximum: int) -> void:
	var remaining := clampf(float(current) / maxi(maximum, 1), 0.0, 1.0)
	if _skin != null:
		_skin.set_damage_fraction(1.0 - remaining)
	if _sparks != null:
		_sparks.set_health_fraction(remaining)
	_critical = PlayerHealth.is_critical(remaining)
	if _critical:
		_urgency = 1.0 - remaining / PlayerHealth.CRITICAL_RATIO
		set_process(true)
	elif current <= 0 or current >= maximum:
		_clear_warning()
	elif _smoke != null:
		_smoke.emitting = false


func _process(delta: float) -> void:
	if _glider == null or not _glider.is_piloted() or _glider.is_run_ended():
		_clear_warning()
		return
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	if _critical:
		if _smoke != null:
			_smoke.trail(_glider.get_horizontal_speed(), reduced)
		_strength = minf(1.0, _strength + delta / WARNING_ATTACK_SEC)
	else:
		_strength = maxf(0.0, _strength - delta / WARNING_RELEASE_SEC)
		if _strength == 0.0:
			_clear_warning()
			return
	_heartbeat.mix_warning(_strength, _urgency)
	if _hud != null:
		var red := 0.14 if reduced else 0.27 + 0.09 * _urgency + 0.18 * _heartbeat.pulse()
		_hud.set_critical_warning(_strength, _strength * red)


func _notification(what: int) -> void:
	# Tower healing can happen on the same frame that the menu pauses the tree.
	if what == NOTIFICATION_PAUSED and _strength > 0.0:
		_clear_warning()


func _clear_warning() -> void:
	_strength = 0.0
	_heartbeat.silence()
	if _smoke != null:
		_smoke.emitting = false
	if _hud != null:
		_hud.set_critical_warning(0.0, 0.0)
	set_process(_critical and _glider != null and not _glider.is_run_ended())


func _on_damaged(amount: int) -> void:
	if amount <= 0:
		return
	var tree := get_tree()
	if tree == null:
		return
	var world_pos := _player_world_pos()
	_request_shake(tree, amount, world_pos)
	if _hud != null:
		_hud.play_damage_flash(amount)
	var heavy := amount >= HEAVY_DAMAGE_THRESHOLD
	if _sparks != null:
		_sparks.hit(heavy)
	if _blood != null:
		_blood.splash(heavy)
	if heavy:
		_flash_character()


static func shake_strength_for(amount: int) -> float:
	if amount >= HEAVY_DAMAGE_THRESHOLD:
		return SHAKE_STRENGTH_HEAVY
	return SHAKE_STRENGTH_LIGHT


static func shake_radius_for(amount: int) -> float:
	if amount >= HEAVY_DAMAGE_THRESHOLD:
		return SHAKE_RADIUS_HEAVY
	return SHAKE_RADIUS_LIGHT


func _request_shake(tree: SceneTree, amount: int, world_pos: Vector3) -> void:
	CameraImpactShakeScript.request(
		tree,
		world_pos,
		shake_strength_for(amount),
		shake_radius_for(amount),
		false,
		_health.last_hit_direction if _health else Vector3.ZERO
	)


func _player_world_pos() -> Vector3:
	if _glider != null:
		return _glider.global_position
	return Vector3.ZERO


func _flash_character() -> void:
	if _glider == null:
		return
	var visual := _glider.get_node_or_null("Visual") as Node3D
	if visual == null:
		return
	var light := _ensure_flash_light(visual)
	light.global_position = _glider.global_position + Vector3(0.0, 1.1, 0.0)
	light.visible = true
	light.light_energy = FLASH_LIGHT_PEAK
	if _flash_tween != null:
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_property(light, "light_energy", 0.0, FLASH_LIGHT_FADE_SEC).set_trans(
		Tween.TRANS_SINE
	).set_ease(Tween.EASE_OUT)
	_flash_tween.finished.connect(func() -> void: light.visible = false, CONNECT_ONE_SHOT)


func _ensure_flash_light(parent: Node3D) -> OmniLight3D:
	if _flash_light != null and is_instance_valid(_flash_light):
		return _flash_light
	_flash_light = OmniLight3D.new()
	_flash_light.name = "DamageFlashLight"
	_flash_light.light_color = FLASH_LIGHT_COLOR
	_flash_light.omni_range = FLASH_LIGHT_RANGE
	_flash_light.light_energy = 0.0
	_flash_light.visible = false
	_flash_light.shadow_enabled = false
	parent.add_child(_flash_light)
	return _flash_light
