extends "res://scripts/test/biome_combat_run.gd"

## A fixed-seed Dunes reference with the same shortcuts as the other F6 runs.
func _tower_sites() -> Array[Vector2]:
	var sites: Array[Vector2] = []
	for x in (_terrain as Ground).preview_offsets():
		sites.append(Vector2(x, 0.0))
	return sites


func _route_z(_west: float) -> float:
	return 0.0
