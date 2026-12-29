extends RefCounted

## A visit's geography is fixed before any chunks stream. Keep the boundaries
## fractional until the campaign grid has made room for the joins and arenas.
const Biome := preload("res://scripts/game/biome_stretch.gd").Biome
const OMIT_CHANCE := 0.25
const LANDMARK_CHANCE := 0.20
const DEFAULT_TARGETS := Vector4i(1, 2, 3, 4)

var order: Array[int] = [0]
var targets := DEFAULT_TARGETS
var cuts := Vector4.ONE * 2.0 # Unused transitions stay past the end of the visit.
var variant: int
var landmark_leg := -1
var side: float


func _init(value: int, biome: int, leg_count: int, previous = null) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([value, "geography"])
	variant = rng.randi_range(0, 2)
	if previous and variant == previous.variant:
		variant = (variant + rng.randi_range(1, 2)) % 3

	# Begin on approachable ground. Keep the Crown, Abyss and Dead Sea as
	# natural exits. Dunes and Fractures can finish in any interior region.
	var count := 4 if biome in [Biome.CANYONS, Biome.FRACTURED_WASTELAND] else 5
	var fixed_exit := biome in [Biome.BADLANDS, Biome.CANYONS, Biome.SALT_FLATS]
	var pool := range(1, count - int(fixed_exit))
	if rng.randf() < OMIT_CHANCE:
		pool.remove_at(rng.randi_range(0, pool.size() - 1))
	while not pool.is_empty():
		order.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	if fixed_exit:
		order.append(count - 1)
	if previous and order == previous.order:
		# A shortened canyon has only one middle region to choose from.
		if order.size() == 3 and fixed_exit:
			order[1] = 3 - order[1]
		else:
			var swap := order[1]
			order[1] = order[2]
			order[2] = swap

	var total := 0.0
	for i in order.size():
		total += rng.randf_range(0.80, 1.22)
		if i + 1 < order.size():
			cuts[i] = total
			targets[i] = order[i + 1]
	for i in order.size() - 1:
		cuts[i] /= total

	# Give a rare formation a single home per biome per world.
	if rng.randf() < LANDMARK_CHANCE and (not previous or previous.landmark_leg < 0):
		landmark_leg = rng.randi_range(0, leg_count - 1)
	side = -1.0 if rng.randf() < 0.5 else 1.0


func span(id: int, length_m: float) -> Vector2:
	var slot := order.find(id)
	if slot < 0:
		return Vector2.ZERO
	return Vector2(0.0 if slot == 0 else cuts[slot - 1],
		1.0 if slot == order.size() - 1 else cuts[slot]) * length_m


## Five-zone shaders always reserve their final channel for the exit.
## A missing interior slot gets zero width at the last boundary.
func edges_m(length_m: float) -> Vector4:
	var edges := cuts * length_m
	if order.size() == 4:
		edges.w = edges.z
	return edges


func landmark_west(legs: Array) -> float:
	if landmark_leg < 0:
		return -INF
	var leg = legs[landmark_leg]
	return lerpf(leg.start_m, leg.end_m - (360.0 if leg.boss else 0.0), 0.53)
