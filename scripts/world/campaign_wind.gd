extends WindStreaks

## Sample the same transition as the ground. Only the suspended material
## changes. Direction, elapsed travel, gust phase and the sail share one wind.
const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
const Biome := Campaign.Biome
const PROFILES := {
	Biome.DUNES: {"shape": Vector4.ONE, "tint": Vector3.ONE, "density": Vector3.ONE},
	# Length, width, lift, curl. Linear tint. Air, plumes, horizon.
	Biome.BADLANDS: {
		"shape": Vector4(0.81, 1.23, 1.17, 1.32),
		"tint": Vector3(1.03, 0.68, 0.55),
		"density": Vector3(1.06, 1.15, 0.86),
	},
	Biome.CANYONS: {
		"shape": Vector4(1.23, 0.72, 0.53, 0.54),
		"tint": Vector3(1.10, 0.83, 0.65),
		"density": Vector3(1.12, 0.72, 0.56),
	},
	Biome.SALT_FLATS: {
		"shape": Vector4(1.14, 1.27, 0.41, 0.70),
		"tint": Vector3(1.05, 1.46, 1.94),
		"density": Vector3(0.77, 0.38, 0.31),
	},
	Biome.FRACTURED_WASTELAND: {
		"shape": Vector4(0.60, 0.84, 1.52, 1.63),
		"tint": Vector3(0.59, 0.77, 0.99),
		"density": Vector3(0.87, 1.04, 0.57),
	},
}


func _dust_at(x: float, profile: DustProfile) -> void:
	var ground := _terrain as Campaign
	var edge := ground.crossing_at(x) if ground else null
	if edge:
		var a: Dictionary = PROFILES[edge.source]
		var b: Dictionary = PROFILES[edge.target]
		var t := edge.fraction(x)
		profile.shape = a.shape.lerp(b.shape, t)
		profile.tint = a.tint.lerp(b.tint, t)
		profile.density = a.density.lerp(b.density, t)
		return
	var region := ground.region_at_x(x) if ground else null
	var local: Dictionary = PROFILES[region.world_stretch.biome if region else Biome.DUNES]
	profile.shape = local.shape
	profile.tint = local.tint
	profile.density = local.density
