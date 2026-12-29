extends "res://scripts/tools/terrain_scan_baker.gd"

## godot --headless --script res://scripts/tools/bake_badlands_sandstone.gd -- <resized Quixel 256 directory>
func _initialize() -> void:
	bake("res://assets/materials/badlands", {
		"Canyon_Sandstone_Rock_vimldgeg": 256,
		"Layered_Rock_Cliff_ulliefuew": 256,
	})
