extends "res://scripts/test/badlands_glider.gd"

## Only the two broken walkways are rideable. Keep the salt bed available
## underneath them, including when cutting across under the pier.
const Ruins := preload("res://scripts/test/salt_flats_ruins.gd")
const MIN_CREST_SPEED := 10.0
var _ramps := [Ruins.pier, Ruins.pump]
var _support: Ruins.Ramp
var _inclined := false
var _lip_y := 0.0
var _departing := false


func _sample_terrain(delta: float) -> void:
	var previous := _support
	var was_inclined := _inclined
	_support = null
	_inclined = false
	_departing = false
	var p := global_position
	for ramp: Ruins.Ramp in _ramps:
		var offset := p - ramp.crest()
		if not ramp.contains(offset):
			continue
		var along := offset.dot(ramp.uphill)
		var top := _terrain_manager.sample_height(ramp.site.x, ramp.site.y) + ramp.lip.y
		var height := top + ramp.height_offset(along)
		# Pick up the incline as the nose reaches it. Never pull a rider
		# underneath a raised span through the deck.
		if p.y < height or height + BOARD_HALF_LENGTH * ramp.grade < super._get_ground_y(p.x, p.z):
			continue
		_support = ramp
		_inclined = along < 0.0
		_lip_y = top
		break
	if previous != null and is_grounded():
		if _support == null:
			_departing = p.y - super._get_ground_y(p.x, p.z) > GliderPhysics.HOVER_ZONE
		elif was_inclined and not _inclined:
			# At speed, carry the actual uphill velocity across the level deck.
			# A slow approach can still roll onto the platform and stop there.
			_departing = velocity.dot(previous.uphill) >= MIN_CREST_SPEED and velocity.y > 0.5
	super._sample_terrain(delta)


func _get_ground_y(x: float, z: float) -> float:
	var bed := super._get_ground_y(x, z)
	if not _support:
		return bed
	# Keep the attitude probes on the supporting plane until the centre
	# crosses an edge. A probe over empty space must not pitch the nose down.
	var along := (Vector3(x, 0, z) - _support.crest()).dot(_support.uphill)
	return maxf(bed, _lip_y + _support.height_offset(along))


func _sample_terrain_normal(x: float, z: float) -> Vector3:
	if _support:
		return _support.frame.y if _inclined else Vector3.UP
	return super._sample_terrain_normal(x, z)


func _downhill_dir() -> Vector3:
	if _support:
		return -_support.uphill if _inclined else Vector3.ZERO
	return super._downhill_dir()


func _forward_support_lost() -> bool:
	return _departing or (_support == null and super._forward_support_lost())


func over_walkway() -> bool:
	return _support != null


func _play_touchdown_juice(approach: float, heavy: bool) -> void:
	if not over_walkway():
		super._play_touchdown_juice(approach, heavy)


func reset_for_respawn() -> void:
	_support = null
	_inclined = false
	_departing = false
	super.reset_for_respawn()
