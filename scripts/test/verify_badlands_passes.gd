extends SceneTree

## godot --headless --script res://scripts/test/verify_badlands_passes.gd
## Independent flood on the final ground, using vertices shared by every LOD.
const Field := preload("res://scripts/test/badlands_combat_height.gd")
const ShortCourse := preload("res://scripts/test/procedural_badlands_terrain.gd")
const STEP := 8
const START := 400
const HALF := Field.Passes.HALF_WIDTH
const ROWS := 2 * HALF / STEP + 1

var failed := false


func _initialize() -> void:
	for seed_value in Field.Plan.TEST_SEEDS:
		LevelRun.ensure(seed_value)
		var field := Field.new(seed_value)
		var finish := roundi(-field.course.towers[-1].x) + 384
		_check_course(field, finish, field.course.routes, field.course.mesas)

		# These strips caught narrow dead ends between survey columns at
		# 4 m, 8/3 m and 2 m vertex spacing respectively.
		for west in [4752, 5600, 11456]:
			_check_strip(field, west)

		# Check the finer collision columns through both shoulders as well as
		# the crown. The eroded channels move with the seed, unlike the strips above.
		for scarp in field.course.scarps:
			var center := roundi(-scarp.center.x / STEP) * STEP
			for offset in [-144, -72, 0, 72, 144]:
				_check_strip(field, center + offset)

		var short := ShortCourse.new()
		short.world_seed = seed_value
		short.width_scale = 0.75
		short._prewarm_height_cache()
		_check_course(short._height_sampler, 2112, short.layout().routes, short.layout().mesas)
		short.free()
	quit(1 if failed else 0)


func _check_course(field: ShortCourse.Field, finish: int, routes: Field.Routes, mesas: Array) -> void:
	var columns := (finish - START) / STEP + 1
	var heights := PackedFloat32Array()
	var exits := PackedByteArray()
	heights.resize(columns * ROWS)
	exits.resize(heights.size())
	for i in heights.size():
		heights[i] = field.sample_height(-START - (i / ROWS) * STEP, (i % ROWS) * STEP - HALF)

	# A route only counts if it reaches the far wash. No reversing, corner
	# cutting, jumping, or treating an isolated patch of wash as an exit.
	var end_row := roundi((routes.offset(finish) + HALF) / STEP)
	exits[(columns - 1) * ROWS + end_row] = 1
	_flood(heights, exits, ROWS, STEP)
	var trapped := exits.count(0)
	if trapped:
		var i := exits.find(0)
		var first := Vector2(-START - (i / ROWS) * STEP, (i % ROWS) * STEP - HALF)
		push_error("Seed %d has %d trapped points, first at %s" % [field.world_seed, trapped, first])
		failed = true

	var gaps := 0
	for mesa: Field.Plan.Mesa in mesas:
		if mesa.gap <= 0.0:
			continue
		gaps += 1
		var p := mesa.lip + mesa.direction * mesa.gap * 0.5
		var i := roundi((-p.x - START) / STEP) * ROWS + roundi((p.y + HALF) / STEP)
		if not exits[i]:
			push_error("Seed %d missed jump has no exit at %s" % [field.world_seed, p])
			failed = true
		for point in [mesa.lip, mesa.lip + mesa.direction * (mesa.gap + 25.0)]:
			var raw := field.relief_at(point)
			if field.passes.height(point, raw) < raw - 0.1:
				push_error("Seed %d jump surface cut at %s" % [field.world_seed, point])
				failed = true
	print("Seed ", field.world_seed, "  trapped ", trapped, "/", heights.size(), "  jumps ", gaps)


func _check_strip(field: Field, west: int) -> void:
	var chunk := floori(-float(west) / ChunkBuilder.CHUNK_SIZE)
	var spacing := ChunkBuilder.CHUNK_SIZE / (ChunkBuilder.verts_per_side_for_chunk(chunk) - 1)
	var divisions := roundi(STEP / spacing)
	var rows := (ROWS - 1) * divisions + 1
	var heights := PackedFloat32Array()
	var exits := PackedByteArray()
	heights.resize(rows * (divisions + 1))
	exits.resize(heights.size())
	for i in heights.size():
		heights[i] = field.sample_height(-west - (i / rows) * spacing, (i % rows) * spacing - HALF)
	# Reach the next verified column without backing out of the strip.
	for row in range(0, rows, divisions):
		exits[divisions * rows + row] = 1
	_flood(heights, exits, rows, spacing)
	if exits.has(0):
		push_error("Seed %d has an impassable ledge at %d m west" % [field.world_seed, west])
		failed = true


func _flood(heights: PackedFloat32Array, exits: PackedByteArray, rows: int, spacing: float) -> void:
	var climb := GliderPhysics.UPHILL_GRADE_REF * spacing
	var columns := heights.size() / rows
	for col in range(columns - 1, -1, -1):
		var lo := col * rows
		var hi := lo + rows - 1
		if col < columns - 1:
			for i in range(lo, hi + 1):
				if exits[i + rows] and heights[i + rows] - heights[i] <= climb:
					exits[i] = 1
		for i in range(lo + 1, hi + 1):
			if exits[i - 1] and heights[i - 1] - heights[i] <= climb:
				exits[i] = 1
		for i in range(hi - 1, lo - 1, -1):
			if exits[i + 1] and heights[i + 1] - heights[i] <= climb:
				exits[i] = 1
