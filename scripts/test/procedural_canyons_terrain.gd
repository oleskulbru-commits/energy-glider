extends "res://scripts/test/canyons_combat_terrain.gd"

const Route := preload("res://scripts/game/biome_route.gd")
const Spec := preload("res://scripts/game/biome_stretch.gd")
const GeneratedPlan := preload("res://scripts/test/procedural_canyons_plan.gd")

@export_group("Procedural route")
## Turn off for the original eight-tower playtest. Campaign visits always use their assigned route.
@export var generate_route := true
## First campaign tower in the test or in the custom itinerary.
@export_range(1, 40) var first_tower := 1
## Standalone Canyons length. Ignored when an itinerary is supplied.
@export_range(1, 40) var tower_count := 8
@export_range(-0.5, 0.5, 0.05) var difficulty_bias := 0.0
## Optional ordered biome stretches. Only the selected Canyons visit is rendered.
@export var itinerary: Array[Spec] = []
@export_range(1, 40) var canyon_visit := 1

var course: GeneratedPlan


func biome_location(point: Vector3) -> PackedStringArray:
	if not plan:
		return PackedStringArray()
	return PackedStringArray(["Canyons", GeneratedPlan.REGION_NAMES[plan.reach_at(-point.x).region]])


func _layout() -> Route.Stretch:
	if world_stretch:
		return world_stretch
	first_tower = clampi(first_tower, 1, Route.Schedule.SEGMENT_COUNT)
	if not itinerary.is_empty():
		var visit := 0
		for stretch in Route.build(world_seed, itinerary, first_tower):
			if stretch.biome == Spec.Biome.CANYONS:
				visit += 1
				if visit == canyon_visit:
					return stretch
		push_warning("Invalid itinerary or missing Canyons visit. Loading standalone Canyons.")
		itinerary = []
	var remaining := Route.Schedule.SEGMENT_COUNT - first_tower + 1
	if tower_count > remaining:
		push_warning("Truncating Canyons at the last campaign tower.")
	tower_count = clampi(tower_count, 1, remaining)
	var spec := Spec.new(Spec.Biome.CANYONS, tower_count)
	spec.difficulty_bias = difficulty_bias
	return Route.build(world_seed, [spec], first_tower)[0]


func prepare_rocks() -> void:
	if not _rocks is CliffRocks:
		_rocks = CliffRocks.new(BANKS.transfer)


func _prewarm_height_cache() -> void:
	if not generate_route and not world_stretch:
		course = null
		super._prewarm_height_cache()
		return
	prepare_rocks()
	course = GeneratedPlan.new(_layout(), width_scale)
	plan = course
	_height_sampler = _new_field()
	_resident = Rect2i()
