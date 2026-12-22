extends "res://scripts/vfx/sand_wave.gd"

## Convert touchdown speed into a smaller version of the rocket impact wave.
func play_landing(point: Vector3, terrain: TerrainManager, approach: float, yaw: float) -> void:
	var impact := smoothstep(3.0, 14.0, approach)
	var radius := lerpf(2.4, 4.0, impact)
	var strength := lerpf(0.65, 1.0, impact)
	if GameSettings.preferences.get("reduced", false):
		strength *= 0.5
	point.y = terrain.sample_height(point.x, point.z)
	scale = Vector3.ONE * (radius / IMPACT_RADIUS)
	super.play(point, terrain, radius, yaw, strength)
