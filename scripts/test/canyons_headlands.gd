extends RefCounted

## Each mouth measures positive distance out onto the dunes. Left and right
## always refer to the westbound rider. Both terrain resolutions use this profile.
const EAST := 1152.0
const WEST := -1600.0
const LEFT_BLOCK := Vector2(306.0, 218.0)
const RIGHT_BLOCK := Vector2(172.0, -273.0)
const EXIT_LEFT_BLOCK := Vector2(422.0, 242.0)
const EXIT_RIGHT_BLOCK := Vector2(299.0, -313.0)
const EXIT_INNER := -1140.0
const EXIT_LIMIT := 944.0
const FAN_DRIFT := 0.30


static func _rim(across: float, left: bool) -> float:
	# Broad remnants of a tilted plateau, with successive fault scarps.
	var y := (559.0 if left else 563.0) - 0.019 * across
	if left:
		return y - 44.0 * smoothstep(450.0, 520.0, across) - 85.0 * smoothstep(710.0, 840.0, across)
	return y - 99.0 * smoothstep(600.0, 428.0, across) - 138.0 * smoothstep(890.0, 1075.0, across)


static func _front(across: float, left: bool) -> float:
	# The projecting cape has a narrow cleft and a larger missing section.
	# The opposite rim sits farther back behind a detached block.
	if left:
		var cape := 516.0 - 0.53 * maxf(0.0, absf(across - 265.0) - 99.0)
		cape -= 177.0 * smoothstep(87.0, 11.0, absf(across - 464.0))
		cape -= 82.0 * smoothstep(35.0, 0.0, absf(across - 294.0))
		return cape + 109.0 * smoothstep(127.0, 23.0, absf(across - 721.0))
	var wall := 272.0 - 0.49 * maxf(0.0, absf(across - 420.0) - 99.0)
	wall -= 202.0 * smoothstep(105.0, 14.0, absf(across - 556.0))
	wall -= 106.0 * smoothstep(72.0, 13.0, absf(across - 309.0))
	return wall + 118.0 * smoothstep(145.0, 26.0, absf(across - 795.0))


static func _exit_front(u: float, left: bool) -> float:
	# A long spur breaks off in two steps. Across the wash a retreating
	# cliff exposes a detached slab, with a second cape much farther out.
	if left:
		var spur := 644.0 - 0.68 * maxf(0.0, absf(u - 343.0) - 103.0)
		spur -= 141.0 * smoothstep(61.0, 12.0, absf(u - 374.0))
		spur -= 207.0 * smoothstep(128.0, 22.0, absf(u - 575.0))
		return spur + 118.0 * smoothstep(155.0, 47.0, absf(u - 873.0))
	var rim := 396.0 - 0.57 * maxf(0.0, absf(u - 470.0) - 235.0)
	rim -= 185.0 * smoothstep(136.0, 42.0, absf(u - 315.0))
	rim -= 97.0 * smoothstep(74.0, 9.0, absf(u - 574.0))
	return rim + 178.0 * smoothstep(164.0, 62.0, absf(u - 747.0))


static func _gully(u: float, depth: float, center: float, drift: float) -> float:
	# Two channels converge downhill, widening into a single runout.
	var axis := center + drift * (1.0 - depth)
	var fork := drift * smoothstep(0.24, 0.87, depth)
	var width := lerpf(40.0, 10.0, depth)
	var trunk := smoothstep(width, 0.0, absf(u - axis))
	var branch := smoothstep(width * 0.62, 0.0, absf(u - axis - fork))
	return maxf(trunk, 0.68 * branch)


static func _incision(u: float, depth: float, left: bool) -> float:
	if depth <= 0.0 or depth >= 1.0:
		return 0.0
	var g := _gully(u, depth, 204.0 if left else 163.0, -39.0)
	g = maxf(g, _gully(u, depth, 333.0 if left else 381.0, 61.0))
	g = maxf(g, _gully(u, depth, 604.0 if left else 487.0, -48.0))
	g = maxf(g, _gully(u, depth, 844.0 if left else 696.0, 73.0))
	return 0.155 * g * smoothstep(0.0, 0.27, depth) * smoothstep(1.0, 0.73, depth)


static func _beds(depth: float) -> float:
	# Narrow intervals form hard ledges. The broad intervals below them
	# are the gentler slopes of eroded material. The profile sums to one.
	var t := clampf(depth, 0.0, 1.0)
	var h := 0.24 * t + 0.15 * smoothstep(0.0, 0.61, t)
	h += 0.075 * smoothstep(0.29, 0.345, t) + 0.165 * smoothstep(0.50, 0.56, t)
	h += 0.102 * smoothstep(0.62, 0.694, t) + 0.06 * smoothstep(0.78, 0.807, t)
	return h + 0.208 * smoothstep(0.897, 0.98, t)


static func _slump(x: float, across: float, block: Vector2, chips: float) -> float:
	var left := block.y > 0.0
	var dx := x - block.x
	var dz := across - absf(block.y)
	# A low, sheared shelf on the left and a taller block on the right.
	# Cut the corners of the slabs along a second fracture direction.
	var along := absf(dx) * (0.52 if left else 0.68)
	var cross := absf(dz + 0.27 * dx) * (0.70 if left else 1.0)
	var distance := maxf(maxf(along, cross), 0.71 * (along + cross)) + chips
	var h := 78.0 * smoothstep(148.0, 68.0, distance)
	h += 110.0 * smoothstep(78.0, 51.0, distance) + 56.0 * smoothstep(53.0, 37.0, distance)
	# Wide, thinning fan of debris in front of each slipped block.
	var spread := 58.0 + 0.23 * maxf(0.0, dx)
	var fan := smoothstep(356.0, 36.0, dx) * smoothstep(-55.0, 60.0, dx)
	fan *= 62.0 * smoothstep(spread, 0.0, absf(dz + FAN_DRIFT * dx) + chips)
	return maxf(h * (0.46 if left else 1.0), fan)


static func elevation(x: float, across: float, left: bool, bank: float, ground: float,
		bed: float, grain: float, leaving := false) -> float:
	# Noise only chips the edges of existing formations. The ridgeline,
	# channels and landslide sites keep their identities across seeds.
	var u := across + (0.08 if leaving else -0.13) * x + 8.0 * bed
	var front := _exit_front(u, left) if leaving else _front(u, left)
	var apron := (front + 14.0 * bed - x) / 475.0
	var inner := (bank - 4.0 - 9.0 * bed) / (145.0 if left else 212.0)
	var slope := minf(apron, inner)
	slope -= 0.065 * smoothstep(0.30, 0.0, absf(apron - inner))
	var channel := _incision(u, slope, left)
	var base := lerpf(14.0, 45.0, smoothstep(-240.0, 260.0, x))
	var top := _rim(across, left) + 10.0 * bed + 4.0 * grain
	var block := LEFT_BLOCK if left else RIGHT_BLOCK
	if leaving:
		block = EXIT_LEFT_BLOCK if left else EXIT_RIGHT_BLOCK
		top += 58.0 * smoothstep(655.0, 325.0, across) if left else -42.0
	var wall := lerpf(base, top, _beds(slope - channel + 0.014 * grain))
	var slump := _slump(x, across, block, 11.0 * grain + 4.0 * bed)
	# A slide can extend beyond the foot of the scarp. Taper its toe
	# into the local dune independently of the parent wall.
	var ridge := lerpf(ground, wall, smoothstep(-0.34, 0.21, apron))
	if slump > 0.0:
		ridge = maxf(ridge, lerpf(ground, base, smoothstep(0.0, 90.0, slump)) + slump)
	var blend := smoothstep(4.0, 68.0, bank)
	var along := smoothstep(EXIT_INNER, -320.0, x) if leaving else smoothstep(WEST, -1080.0, x)
	return lerpf(ground, ridge, blend * along)
