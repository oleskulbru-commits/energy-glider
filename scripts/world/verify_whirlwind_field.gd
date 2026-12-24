extends SceneTree

const Field := preload("res://scripts/world/whirlwind_field.gd")


func _init() -> void:
	LevelRun.ensure(42)
	var towers := LevelRun.tower_x_offsets_from_origin()
	var normal := 0
	var singles := 0
	var groups := 0
	var counts := {}
	for world_seed in 1000:
		var quiet := Field.plan(towers, 0, -towers.back(), false, world_seed)
		normal += quiet.size()
		for event in quiet:
			assert(event.count == 1)
		var recovery := Field.plan(towers, 0, -towers.back(), true, world_seed)
		var previous := 0.0
		for event in recovery:
			assert(event.first > previous and event.last >= event.first)
			previous = event.last
			if event.count == 1:
				singles += 1
			else:
				assert(event.count >= 3 and event.count <= 7)
				counts[event.count] = true
				groups += 1
		var checkpoint := -towers[7] + 40.0
		var stone := -towers[11] - 100.0
		for event in Field.plan(towers, checkpoint, stone, true, world_seed):
			assert(event.first >= checkpoint + Field.MIN_LEAD)
			assert(event.last <= stone - Field.EON_CLEARANCE)
		assert(Field.plan(towers, checkpoint, checkpoint + 200.0, true, world_seed).is_empty())
	var total := float(1000 * towers.size())
	assert(counts.size() == 5)
	assert(absf(normal / total - 0.10) < 0.01)
	assert(absf(singles / total - 0.05) < 0.01)
	assert(absf(groups / total - 1.0 / 3.0) < 0.01)
	print("Whirlwind placement passed. Normal %.2f%%, recovery groups %.2f%%, singles %.2f%%" %
			[100 * normal / total, 100 * groups / total, 100 * singles / total])
	quit()
