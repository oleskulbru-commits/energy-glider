extends "res://scripts/tools/terrain_scan_baker.gd"

## godot --headless --script res://scripts/tools/bake_canyons.gd -- <resized Quixel 256 directory>
## The base rock and bedding tiles are shared with bake_badlands_sandstone.gd.
func _initialize() -> void:
	bake("res://assets/materials/canyons", {
		"Eroded_Sandstone_Cliff_veikdej": 256,
		"Rocky_Sand_vdzffgs": 256,
	})
