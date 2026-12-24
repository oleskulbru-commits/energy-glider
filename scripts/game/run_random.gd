extends RefCounted

## Shared by callers that used Godot's global random sequence. Particle
## construction can advance that sequence differently on each renderer.
## Create each stream once and let it advance across retries and dawns.
static var combat := RandomNumberGenerator.new()
static var loot := RandomNumberGenerator.new()
static var effects := RandomNumberGenerator.new()


## For repeatable tests and benchmarks. Normal runs use the random initial
## seeds, independently of the terrain seed and the engine's particle seeds.
static func reseed(base_seed: int) -> void:
	combat.seed = base_seed
	loot.seed = base_seed + 1
	effects.seed = base_seed + 2
