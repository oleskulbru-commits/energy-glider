extends RefCounted

## Fit capstone into the shared mesh before the outlet survey. Every chunk
## then gets the same ridge at its edges, including across changes in LOD.
const Passes := preload("res://scripts/test/badlands_passes.gd")
const STEP := Passes.SAMPLE
const ROWS := Passes.SAMPLES
const REACH := 3

var _first: int
var _columns: int
var _cover := PackedByteArray()


func build(ground: PackedFloat32Array, first: int, seed_value: int, clear: Callable,
		passes: Passes) -> PackedFloat32Array:
	_first = first
	_columns = ground.size() / ROWS
	_cover.resize(ground.size())
	var wear := FastNoiseLite.new()
	wear.seed = seed_value + 349
	wear.frequency = 0.036
	wear.fractal_octaves = 2
	var shaped := ground.duplicate()
	# Project the shoulders of convex high points across the slope. Read
	# from the unmodified surface so caps don't spread into one another.
	for x in range(REACH, _columns - REACH):
		for z in range(REACH, ROWS - REACH):
			var i := x * ROWS + z
			var h := ground[i]
			if h < 29.0:
				continue
			var a := ground[i - 2 * ROWS]
			var b := ground[i + 2 * ROWS]
			var c := ground[i - 2]
			var d := ground[i + 2]
			var bend := h - (a + b + c + d) * 0.25
			if bend < 1.8 or maxf(maxf(a, b), maxf(c, d)) > h + 7.0:
				continue
			var p := Vector2(-first - x * STEP, z * STEP - Passes.HALF_WIDTH)
			var grain := wear.get_noise_2d(p.x, p.y)
			var radius := 13.0 + 6.5 * smoothstep(3.0, 16.0, bend) + 3.2 * grain
			# Shave the thin tip before broadening it. A broad mesa keeps
			# its height while a single spire loses up to 4 m of excess.
			var tip := h - maxf(maxf(ground[i - 1], ground[i + 1]),
					maxf(ground[i - ROWS], ground[i + ROWS]))
			var crest := h + 2.8 + grain * 1.7 - clampf(tip * 0.50, 0.0, 6.0)
			if crest < h and shaped[i] == ground[i]:
				shaped[i] = crest
			var across := Vector2(b - a, d - c).normalized()
			var weight := smoothstep(1.8, 5.0, bend)
			for dx in range(-REACH, REACH + 1):
				for dz in range(-REACH, REACH + 1):
					var j := i + dx * ROWS + dz
					var base := ground[j]
					if base < 19.0 or base > crest:
						continue
					var delta := Vector2(dx, dz) * STEP
					var cross_slope := across.dot(delta)
					var t := (0.65 * delta.length_squared() + 0.35 * cross_slope * cross_slope) / (radius * radius)
					if t >= 1.0:
						continue
					# A hard upper shelf and a recessed softer layer. Merge
					# overlapping caps, tapering both sides into the bank.
					var shelf := crest - 1.2 * t - 2.0 * smoothstep(0.22, 0.38, t)
					var blend := weight * (1.0 - smoothstep(0.52, 1.0, t)) * smoothstep(19.0, 36.0, base)
					shaped[j] = maxf(shaped[j], lerpf(base, minf(base + 29.0, shelf), blend))

	# Preserve the washes, jumps and planned cuts even where an adjacent
	# summit is much higher. Only real cap geometry receives the cliff scan.
	for i in ground.size():
		if shaped[i] == ground[i]:
			continue
		var p := Vector2(-first - (i / ROWS) * STEP, (i % ROWS) * STEP - Passes.HALF_WIDTH)
		if not clear.call(p, STEP) or passes.on_cut_floor(i / ROWS, i % ROWS):
			shaped[i] = ground[i]
			continue
		var amount := smoothstep(0.0, 1.25, shaped[i] - ground[i])
		# Narrow vertical joints carry across the horizontal ledges.
		var fault := absf(wear.get_noise_2d(p.x * 1.25, p.y * 0.84))
		var chip := 1.0 - smoothstep(0.0, 0.17, fault)
		shaped[i] -= minf(maxf(shaped[i] - ground[i], 0.0), amount * (1.2 * chip + 0.5 * chip * chip))

	# A protected cut can leave a single tall tooth between its shoulders.
	# A raised cap needs one full 8 m square of support. Read the same
	# snapshot for every corner so trimming one tip cannot erode a ridge.
	var ledges := shaped.duplicate()
	for i in ground.size():
		if ledges[i] == ground[i]:
			continue
		if ledges[i] - ground[i] > 1.8 and i >= ROWS and i < ground.size() - ROWS \
				and i % ROWS != 0 and i % ROWS != ROWS - 1:
			var support := _supported_height(ledges, i)
			if ledges[i] - support > 6.0:
				var p := Vector2(-first - (i / ROWS) * STEP, (i % ROWS) * STEP - Passes.HALF_WIDTH)
				if clear.call(p, REACH * STEP):
					shaped[i] = maxf(ground[i], support + 1.8)
		_cover[i] = roundi(255.0 * smoothstep(0.0, 0.8, absf(shaped[i] - ground[i])))
	return shaped


# The highest complete square sharing this vertex sets the local shelf.
static func _supported_height(heights: PackedFloat32Array, i: int) -> float:
	var support := -INF
	for dx in [-ROWS, ROWS]:
		for dz in [-1, 1]:
			var side := minf(heights[i + dx], heights[i + dz])
			support = maxf(support, minf(side, heights[i + dx + dz]))
	return support


func coverage(p: Vector3) -> float:
	var x := (-p.x - _first) / STEP
	var z := (p.z + Passes.HALF_WIDTH) / STEP
	if x < 0.0 or z < 0.0 or x >= _columns - 1 or z >= ROWS - 1:
		return 0.0
	var i := int(x) * ROWS + int(z)
	var left := lerpf(_cover[i], _cover[i + 1], z - int(z))
	var right := lerpf(_cover[i + ROWS], _cover[i + ROWS + 1], z - int(z))
	return lerpf(left, right, x - int(x)) / 255.0
