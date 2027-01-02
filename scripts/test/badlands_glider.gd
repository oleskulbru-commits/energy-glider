extends "res://scripts/test/fractured_wasteland_glider.gd"

@export var flat_center_width := 32.0

const CanyonPlan := preload("res://scripts/test/canyons_plan.gd")
const Crossing := CanyonPlan.Grade.Bridge
const CanyonContact := preload("res://scripts/player/canyon_contact.gd")
var _wall := CanyonContact.new()
var _wash_y := NAN
var canyon_plan: CanyonPlan:
	set(value):
		if value and not canyon_plan:
			_wall.enter(self)
		elif canyon_plan and not value:
			_wall.leave(self)
		canyon_plan = value
		_wall.reset()
		_wash_y = NAN
var canyon_origin_x := 0.0
var _on_bridge := false


func _sample_terrain(delta: float) -> void:
	# Select support once at the centre. A probe sticking out over the
	# edge must not pitch the board down into the channel 30 m below.
	_on_bridge = false
	if canyon_plan and global_position.y >= Crossing.DECK - 0.15:
		var west := canyon_origin_x - global_position.x
		var grade := canyon_plan.reach_at(west).grade
		_on_bridge = grade != null and grade.bridge != null and grade.bridge.on_deck(west, global_position.z)
	if canyon_plan:
		_wash_y = super._get_ground_y(global_position.x, global_position.z)
		_wall.sample_top(self, _wash_y, _on_bridge)
	super._sample_terrain(delta)


func _get_ground_y(x: float, z: float) -> float:
	if _wall.top != Vector3.INF:
		return _wall.top_height(x, z)
	var floor_y := super._get_ground_y(x, z)
	if _on_bridge:
		return maxf(Crossing.DECK, floor_y)
	# A nose or corner over a steep wall used to fire the hover springs
	# before the hull could touch it. Keep the actual floor under the centre.
	if canyon_plan and floor_y > _wash_y + 0.25:
		var offset := Vector2(x - global_position.x, z - global_position.z)
		if floor_y - _wash_y > offset.length():
			return _wash_y
	return floor_y


func _sample_terrain_normal(x: float, z: float) -> Vector3:
	if _on_bridge:
		return Vector3.UP
	if _wall.top != Vector3.INF:
		return _wall.top_normal
	var normal := super._sample_terrain_normal(x, z)
	return Vector3.UP if canyon_plan and normal.y < CanyonContact.FLOOR_Y else normal


func _downhill_dir() -> Vector3:
	if _wall.top != Vector3.INF:
		return Vector3(_wall.top_normal.x, 0.0, _wall.top_normal.z).normalized()
	return Vector3.ZERO if _on_bridge else super._downhill_dir()


func teleport_to(world_pos: Vector3, yaw: float) -> void:
	_on_bridge = false
	_wall.reset()
	_wash_y = NAN
	super.teleport_to(world_pos, yaw)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	super._integrate_forces(state)
	if canyon_plan and is_piloted() and not is_run_ended():
		_wall.resolve(self, state)


func _uses_cliffs() -> bool:
	return true


## The dune controller starts following the downhill normal before
## its one-meter nose probe crosses a steep cliff. Look in the direction of
## travel so a sideways exit works too. Use the existing glide, with no kick.
func _forward_support_lost() -> bool:
	if _wall.left_top:
		return true
	if _on_bridge or _wall.top != Vector3.INF:
		return false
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
