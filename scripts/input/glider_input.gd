class_name GliderInput
extends Node

## Keyboard and controller share the same gated actions.
const Pad := preload("res://scripts/input/controller_input.gd")

var _locomotion_enabled := true
var _boost_input_enabled := true
var _sail_deployed := false


func is_forward_held() -> bool:
	if not _locomotion_enabled:
		return false
	return Input.get_action_strength(&"move_forward") > 0.0


func throttle() -> float:
	return Input.get_action_strength(&"move_forward") if _locomotion_enabled else 0.0


func is_boost_held() -> bool:
	if not _locomotion_enabled or not _boost_input_enabled:
		return false
	return Input.is_action_pressed("boost")


func is_brake_held() -> bool:
	if not _locomotion_enabled:
		return false
	return Input.get_action_strength(&"brake") > 0.0


func brake_pressure() -> float:
	return Input.get_action_strength(&"brake") if _locomotion_enabled else 0.0


func is_sail_deployed() -> bool:
	return _sail_deployed


func set_sail_deployed(active: bool) -> void:
	_sail_deployed = active


func set_locomotion_enabled(enabled: bool) -> void:
	_locomotion_enabled = enabled
	if not enabled:
		set_sail_deployed(false)


func is_locomotion_enabled() -> bool:
	return _locomotion_enabled


func set_boost_input_enabled(enabled: bool) -> void:
	_boost_input_enabled = enabled


func get_steer() -> float:
	if not _locomotion_enabled:
		return 0.0
	return Pad.curve_steer(Input.get_axis(&"steer_left", &"steer_right"))


func is_steering() -> bool:
	return absf(get_steer()) > 0.01


func get_strafe() -> float:
	if not _locomotion_enabled:
		return 0.0
	return Input.get_action_strength("strafe_left") - Input.get_action_strength("strafe_right")


func is_strafing() -> bool:
	return absf(get_strafe()) > 0.01


func is_jump_just_pressed() -> bool:
	if not _locomotion_enabled:
		return false
	return Input.is_action_just_pressed("jump")


func is_jump_held() -> bool:
	if not _locomotion_enabled:
		return false
	return Input.is_action_pressed("jump")


func is_jump_just_released() -> bool:
	if not _locomotion_enabled:
		return false
	return Input.is_action_just_released("jump")


func _process(_delta: float) -> void:
	_update_sail_state()


func _update_sail_state() -> void:
	if not _locomotion_enabled:
		set_sail_deployed(false)
		return
	set_sail_deployed(is_forward_held() and not is_boost_held())
