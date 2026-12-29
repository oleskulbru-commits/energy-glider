extends "res://scripts/tools/terrain_scan_baker.gd"

## godot --headless --script res://scripts/tools/bake_salt_flats.gd -- <resized Quixel 256 directory>
func _initialize() -> void:
	bake("res://assets/materials/salt_flats", {
		"Salt_Covered_Mud_wb2jfbalw": 256,
		"Dry_Cracked_Mud_wkfjbcu": 256,
	})
