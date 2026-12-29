class_name BiomeStretch
extends Resource

## One entry in a designer's westbound itinerary. The same biome can recur.
enum Biome { DUNES, BADLANDS, CANYONS, SALT_FLATS, FRACTURED_WASTELAND }

@export var biome: Biome = Biome.DUNES
@export_range(1, 40) var tower_count := 1
## Nudges terrain difficulty without moving towers or changing enemy counts.
@export_range(-0.5, 0.5, 0.05) var difficulty_bias := 0.0


func _init(kind := Biome.DUNES, count := 1) -> void:
	biome = kind
	tower_count = count
