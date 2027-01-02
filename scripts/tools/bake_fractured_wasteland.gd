extends "res://scripts/tools/terrain_scan_baker.gd"

## godot --headless --script res://scripts/tools/bake_fractured_wasteland.gd -- <resized Quixel 256 directory>
func _initialize() -> void:
	# A 25% shorter wall repeat at the same texel density as the plate tops.
	bake("res://assets/materials/fractured_wasteland", {
		"Icelandic_Smooth_Cracked_Rock_sm2jefdp": 256,
		"Icelandic_Rock_Cliff_ucdmcawdy": 192,
	})
