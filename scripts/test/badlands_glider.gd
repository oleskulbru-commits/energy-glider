extends "res://scripts/test/fractured_wasteland_glider.gd"

@export var flat_center_width := 32.0

func _uses_cliffs() -> bool:
	return true


## The dune controller starts following the downhill normal before
## its one-meter nose probe crosses a steep cliff. Look in the direction of
## travel so a sideways exit works too. Use the existing glide, with no kick.
func _forward_support_lost() -> bool:
	if not _uses_cliffs():
		return super._forward_support_lost()
	var travel := _horizontal_velocity()
	var speed := travel.length()
	if speed >= CREST_LIP_MIN_SPEED and absf(global_position.z) >= flat_center_width:
		var p := global_position
		var reach := clampf(speed * 0.26, 1.5, 6.5)
		var ahead := p + travel * (reach / speed)
		var here := _terrain_manager.sample_height(p.x, p.z)
		if here - _terrain_manager.sample_height(ahead.x, ahead.z) > reach * 0.46:
			# Let the tail clear the lip before the near-ground landing check.
			_jump_landing_grace_timer = minf(GliderPhysics.JUMP_LANDING_GRACE, (reach + 1.0) / speed)
			return true
	return super._forward_support_lost()


func _detach_from_crest_lip() -> void:
	super._detach_from_crest_lip()
	# Remain jumpable until the board actually reaches the predicted edge.
	if _uses_cliffs():
		_crest_jump_timer = maxf(_crest_jump_timer, _jump_landing_grace_timer)


func _preserve_air_horizontal_speed(state: PhysicsDirectBodyState3D, speed_before: float) -> void:
	# A missed jump can hit the opposite wall. Keep the collision response
	# instead of restoring full cruise speed along the face.
	if _uses_cliffs() and state.get_contact_count() > 0:
		_air_hold_horizontal_speed = 0.0
		return
	super._preserve_air_horizontal_speed(state, speed_before)
