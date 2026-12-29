class_name CampaignBiomes
extends Resource

const World := preload("res://scripts/game/world_generator.gd")
const Spec := World.Spec

## Ordered from home toward the west. Unassigned towers default to Dunes
## unless Return Visits is enabled.
@export var itinerary: Array[Spec] = []
## Keep the opening Dunes and total tower budget. Shuffle the other visits
## and vary each authored count by at most one tower per new world.
@export var randomize_layout := false
## Give each opening biome a second visit, sharing all remaining towers.
@export var return_visits := false


func build(world_seed: int) -> World.Plan:
	var remaining := World.Schedule.SEGMENT_COUNT
	for visit in itinerary:
		if not visit or visit.tower_count <= 0:
			return null
		remaining -= visit.tower_count
	if remaining < 0 or (not itinerary.is_empty() and itinerary[0].biome != Spec.Biome.DUNES):
		return null
	var recipe: Array[Spec] = _roll_layout(world_seed) if randomize_layout else itinerary.duplicate()
	if return_visits and remaining > 0:
		if recipe.size() < 2 or remaining < recipe.size():
			return null
		_append_returns(recipe, remaining, world_seed)
	elif remaining > 0:
		recipe.append(Spec.new(Spec.Biome.DUNES, remaining))
	var plan := World.generate(world_seed, recipe)
	if plan and randomize_layout:
		var previous := {}
		for visit in plan.stretches:
			visit.regions = World.Route.Regions.new(visit.seed_value, visit.biome,
				visit.legs.size(), previous.get(visit.biome))
			previous[visit.biome] = visit.regions
	return plan


func _append_returns(recipe: Array[Spec], remaining: int, world_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, "return_visits"])
	var pool := recipe.duplicate()
	var count := pool.size()
	var minimum := maxi(1, remaining / count - 1)
	var maximum := ceili(float(remaining) / count) + 1
	for i in count:
		var pick := 0
		if randomize_layout:
			# Avoid an immediate repeat across the turn, and a replay of
			# the opening sequence with the same starting biome.
			var options := []
			for j in pool.size():
				if pool[j].biome != recipe[-1].biome and (i > 0 or pool[j].biome != recipe[0].biome):
					options.append(j)
			if not options.is_empty():
				pick = options[rng.randi_range(0, options.size() - 1)]
		var source: Spec = pool.pop_at(pick)
		var left := count - i
		var towers := remaining / left
		if randomize_layout and left > 1:
			var low := maxi(minimum, remaining - maximum * (left - 1))
			var high := mini(maximum, remaining - minimum * (left - 1))
			var target := float(remaining) / left
			towers = clampi(roundi(target + rng.randf_range(-1.0, 1.0)), low, high)
		var visit := Spec.new(source.biome, towers)
		visit.difficulty_bias = source.difficulty_bias
		recipe.append(visit)
		remaining -= towers


func _roll_layout(world_seed: int) -> Array[Spec]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, "campaign_biomes"])
	var visits: Array[Spec] = []
	for original in itinerary:
		# The Inspector resource is shared across restarts and previews.
		var visit := Spec.new(original.biome, original.tower_count)
		visit.difficulty_bias = original.difficulty_bias
		visits.append(visit)
	if visits.size() < 2:
		return visits

	# Each visit can give or receive one tower. Never shorten a short visit.
	var pool := visits.duplicate()
	for pair in rng.randi_range(1, visits.size() / 2):
		var donor: Spec = pool.pop_at(rng.randi_range(0, pool.size() - 1))
		var receiver: Spec = pool.pop_at(rng.randi_range(0, pool.size() - 1))
		if donor.tower_count > 2:
			donor.tower_count -= 1
			receiver.tower_count += 1

	# Use the route RNG so combat, particles and menu timing cannot alter it.
	for i in range(visits.size() - 1, 1, -1):
		var j := rng.randi_range(1, i)
		var swap := visits[i]
		visits[i] = visits[j]
		visits[j] = swap
	return visits


func layout_changed(previous: int, candidate: int) -> bool:
	if itinerary.size() < 2 or itinerary.has(null):
		return true
	var before := _roll_layout(previous)
	var after := _roll_layout(candidate)
	var order_changed := itinerary.size() == 2 # Only one possible order.
	var boundaries_changed := false
	var delta := {}
	for i in before.size():
		order_changed = order_changed or before[i].biome != after[i].biome
		boundaries_changed = boundaries_changed or before[i].tower_count != after[i].tower_count
		# Moving a biome to a different slot can leave its tower budget intact.
		var a := before[i].biome
		var b := after[i].biome
		delta[a] = delta.get(a, 0) - before[i].tower_count
		delta[b] = delta.get(b, 0) + after[i].tower_count
	return order_changed and boundaries_changed and delta.values().any(func(n): return n != 0)
