extends "res://scripts/vfx/sand_wave.gd"

const LIGHT_SEC := 0.60
const HARD_SEC := 1.20

var _elapsed := 0.0
var _impact := 0.0
var _lifetime := LIGHT_SEC
var _wash := 0.0


## Convert touchdown speed into a smaller version of the rocket impact wave.
func play_landing(point: Vector3, terrain: TerrainManager, approach: float, yaw: float,
		support_y := NAN, support_normal := Vector3.UP) -> void:
	_impact = smoothstep(3.0, 14.0, approach)
	var radius := lerpf(2.4, 4.0, _impact)
	var strength := lerpf(0.65, 1.12, _impact)
	var hard := approach >= GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT
	_lifetime = HARD_SEC if hard else LIGHT_SEC
	profile = SandParticleVfx.glider_landing if hard else SandParticleVfx.rocket_wave
	if GameSettings.preferences.get("reduced", false):
		strength *= 0.5
	_wash = strength if hard else 0.0
	point.y = terrain.sample_height(point.x, point.z)
	# A bridge or rock shelf has a separate riding surface above the wash.
	var plane := Vector3.ZERO
	if not is_nan(support_y) and absf(support_y - point.y) > 0.15:
		point.y = support_y
		plane = support_normal
	# The shader sizes puffs from X, but dune heights stay in world metres.
	# Keep the full vertical culling range even for the smallest landing.
	var puff_scale := radius / IMPACT_RADIUS
	scale = Vector3(puff_scale, 1.0, puff_scale)
	_elapsed = 0.0
	super.play(point, terrain, radius, yaw, strength, false, plane)


func advance(delta: float) -> void:
	_elapsed += delta
	var t := minf(1.0, _elapsed / _lifetime)
	# Keep the initial kick fast. Only the drifting dust gets the long tail.
	if _wash > 0.0:
		var front := minf(1.0, _elapsed / 0.14)
		t += 0.26 * _impact * front * (2.0 - front) * (1.0 - t)
	else:
		t += _impact * t * (1.0 - t)
	set_age(t * IMPACT_SEC)


func recovery_pressure() -> float:
	if not visible or _wash == 0.0:
		return 0.0
	# The moving hover pads compress over the first ~0.3 s. Let the last
	# spray particles die away while the original ring settles in place.
	return _wash * smoothstep(0.0, 0.24, _elapsed) * (1.0 - smoothstep(0.33, 0.98, _elapsed))


func overlaps_launch(point: Vector3) -> bool:
	return visible and _elapsed < LIGHT_SEC and global_position.distance_squared_to(point) < 1.0
