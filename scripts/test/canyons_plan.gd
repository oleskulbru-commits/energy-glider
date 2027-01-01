extends RefCounted

## Each reach has a sweep and a fork around a rock fin. Longer legs
## can fit several reaches between two towers.
## Distances increase westward. Workers, checkpoints and the map all follow
## these curves, but the player has to steer them.
const TEST_SEEDS := [7241, 2873, 5419, 8632, 9617]
const CENTER := 1250.0
const SPAN := 1536.0
const TOWER := Vector2(-CENTER, 46.0)
const Grade := preload("res://scripts/test/canyons_grade.gd")
enum Region { PREVIEW, DESCENT, NARROWS, FRACTURE, SPIRES, ABYSS }
enum Roof { BRIDGE, SHELF, SLAB, VAULT }


## One streamed rock span, in world metres. The floor remains the height field.
class Span:
	var kind: Roof
	var west: float
	var z: float
	var length: float
	var radius: float
	var soffit: float
	var crossing: Grade.Bridge

	func _init(style: Roof, at: float, center: float, depth: float, half_span: float, height: float) -> void:
		kind = style
		west = at
		z = center
		length = depth
		radius = half_span
		soffit = height

	func placement() -> Transform3D:
		var scale := Basis.from_scale(Vector3(length * 0.01, 1.0, radius * 0.01))
		return Transform3D(Basis.IDENTITY if crossing else scale, Vector3(-west, soffit, z))


class Reach:
	var grade: Grade
	var region: Region
	var has_fork := true
	var span: Span
	var second_apex := 0.0
	var arena := 0.0
	var bank_length := 140.0
	var bank_height := 6.5
	var start: float
	var finish: float
	var fork: float
	var sweep: float
	var nose: float
	var preview: float
	var slot: float
	var _slot_half_width: float
	var _wide_half_width: float
	var _sweep_z: float
	var _fork_z: float
	var _elbow: float
	var _elbow_z: float
	var _slot_z: float
	var _entry_width: float
	var _exit_width: float

	func _init(rng: RandomNumberGenerator, origin: float, side: float, scale: float, fork_first: bool,
			length_m: float, entry_width: float, exit_width: float, shoulder := 0.0,
			zone := Region.PREVIEW, double_bend := false, final_tower := 0.0, difficulty := -1.0) -> void:
		region = zone
		arena = final_tower
		_entry_width = entry_width
		_exit_width = exit_width
		var stretch := length_m / 1000.0
		start = origin + 90.0
		var first := origin + rng.randf_range(320.0, 352.0) * stretch
		var second := origin + rng.randf_range(648.0, 680.0) * stretch
		finish = origin + length_m - 90.0
		fork = first if fork_first else second
		sweep = second if fork_first else first
		_wide_half_width = rng.randf_range(32.0, 38.0) + shoulder
		var outside := side * scale if fork_first else -side * scale
		_sweep_z = -outside * rng.randf_range(90.0, 105.0)
		_fork_z = outside * rng.randf_range(110.0, 119.0)

		# The inside line doubles back across the wash. The second leg
		# gives less room to change direction and a smaller gap at the apex.
		var harder := origin >= CENTER if difficulty < 0.0 else difficulty >= 0.36
		_elbow = lerpf(sweep, fork, 0.645)
		_elbow_z = -outside * rng.randf_range(17.0, 23.0)
		var run := rng.randf_range(106.0, 113.0) if harder else rng.randf_range(117.0, 124.0)
		slot = _elbow + signf(fork - sweep) * run * stretch
		_slot_z = _elbow_z - outside * (rng.randf_range(58.0, 62.0) + (6.0 if harder else 0.0))
		_slot_half_width = 10.5 if harder else 12.0
		# Change the lines themselves before finding the first visible split.
		# Keep both turning radii generous on a long, banked outside run.
		match region:
			Region.NARROWS:
				_wide_half_width *= 0.78
				_slot_half_width = 10.25
				_slot_z += outside * 10.0
				bank_length = 214.0
				bank_height = 7.4
			Region.FRACTURE:
				_slot_half_width = 13.5 if double_bend else 10.5
				_wide_half_width += 5.0 if double_bend else -3.0
				bank_height = 8.6
				bank_length = 168.0
			Region.ABYSS:
				_wide_half_width *= 0.84
				_slot_half_width = 11.5
				_slot_z += outside * 6.0
				bank_length = 182.0
		if double_bend:
			second_apex = outside * 31.0

		if not has_fork:
			return
		# Find the actual tip of the divider, including the flared mouth
		# and tower bowl. Aim the preview and reserve sightlines from here.
		var low := start if fork_first else sweep
		var high := fork
		for i in 10:
			var west := (low + high) * 0.5
			var pair := lines(west)
			if absf(pair.x - pair.y) > half_width(west) + cut_half_width(west):
				high = west
			else:
				low = west
		nose = high
		preview = maxf(start, nose - 90.0)

	# X is the broad outside channel, Y the shorter, narrower inside cut.
	func lines(west: float) -> Vector2:
		# Evaluate from the shared sweep towards the fork. Reversing the
		# smoothstep endpoints mirrors the same curves for an early fork.
		var early := fork < sweep
		if arena > 0.0 and west > sweep:
			# A common dogleg keeps the arena hidden until the mouth of the vault.
			var turn := arena - 545.0
			var bend := lerpf(_sweep_z, -0.46 * _sweep_z, smoothstep(sweep, turn, west))
			return Vector2.ONE * bend * (1.0 - smoothstep(turn, arena - 360.0, west))
		# Both lines carry the same extra turn. It cannot pinch the entrance.
		var kink := 0.0
		if second_apex != 0.0:
			kink = second_apex * (1.0 - smoothstep(0.0, 100.0, absf(west - sweep)))
		if (early and west >= sweep) or (not early and west <= sweep):
			var common_end := finish if early else start
			return Vector2.ONE * (_sweep_z * smoothstep(common_end, sweep, west) + kink)
		var split_end := start if early else finish
		var wide := lerpf(_sweep_z, _fork_z, smoothstep(sweep, fork, west))
		var cut := lerpf(_sweep_z, _elbow_z, smoothstep(sweep, _elbow, west))
		cut = lerpf(cut, _slot_z, smoothstep(_elbow, slot, west))
		return Vector2(wide * smoothstep(split_end, fork, west), cut * smoothstep(split_end, slot, west)) + Vector2.ONE * kink

	func half_width(west: float) -> float:
		# Give the rider space to line up before the fork and recover
		# after the merge, while keeping both big turns wide enough to boost.
		var opening := 1.0 - smoothstep(0.0, 98.0, absf(absf(west - fork) - 218.0))
		var width := _wide_half_width + 25.0 * opening
		if arena > 0.0 and west > sweep:
			var remaining := arena - west
			var throat := lerpf(15.0, width, smoothstep(585.0, 700.0, remaining))
			# The west wall curls back behind the tower, outside the 240 m
			# encounter radius. Leave an exit through the far side.
			var bowl := 330.0 - 112.0 * smoothstep(45.0, 325.0, absf(remaining - 100.0))
			bowl -= 148.0 * smoothstep(135.0, 300.0, -remaining)
			bowl += 13.0 * sin(0.043 * remaining) + 9.0 * sin(0.068 * remaining)
			return lerpf(throat, bowl, smoothstep(450.0, 305.0, remaining))
		# Adjacent reaches share a flat, straight opening at their join.
		if _entry_width > 0.0 and west < start + 140.0:
			return lerpf(_entry_width, width, smoothstep(start - 45.0, start + 140.0, west))
		if _exit_width > 0.0 and west > finish - 140.0:
			return lerpf(width, _exit_width, smoothstep(finish - 140.0, finish + 45.0, west))
		return width

	# Clearances from the main line towards -Z and +Z. A fork's separate
	# shortcut is outside this strip, even where the two lines overlap.
	func wash_widths(west: float) -> Vector2:
		return Vector2.ONE * half_width(west)

	func cut_half_width(west: float) -> float:
		if arena > 0.0 and west > sweep:
			return 13.0
		return lerpf(_slot_half_width, 17.0, smoothstep(0.0, 50.0, absf(west - slot)))

	func outer_edge(west: float, side: float) -> float:
		var pair := lines(west)
		return side * maxf(side * pair.x + half_width(west), side * pair.y + cut_half_width(west))

	func bank_distance(west: float, lateral: float, pair: Vector2) -> float:
		var cut := cut_half_width(west)
		if sweep < fork and (lateral - pair.y) * _fork_z < 0.0:
			# Set back the near wall on the blind side of the approach.
			# Leave the divider and the slot at full strength.
			cut += 11.0 * (1.0 - smoothstep(0.0, 70.0, absf(west - nose)))
		return minf(absf(lateral - pair.x) - half_width(west), absf(lateral - pair.y) - cut)

	func bank_rise(west: float, from_wide: float) -> float:
		# Only the outside shoulder rises. Ease back down along the exit
		# and blend into the foot of the wall beyond the rideable strip.
		var apex := fork if from_wide * _fork_z > 0.0 else sweep
		var weight := 1.0 - smoothstep(0.0, bank_length, absf(west - apex))
		if second_apex != 0.0 and apex == sweep:
			weight *= 0.42 + 0.58 * smoothstep(0.0, 70.0, absf(west - sweep))
		var across := absf(from_wide)
		var shoulder := smoothstep(1.0, _wide_half_width + 3.0, across) * (1.0 - smoothstep(40.0, 70.0, across))
		return bank_height * weight * shoulder


## A broad river fan with detached sandstone stacks. The outside bank is
## one continuous arc. The shorter channel threads the gates between stacks.
class SpireRun extends Reach:
	const LONG_AXIS := 0.76
	var pillars := PackedVector4Array() # west, lateral centre, foot radius, height
	var _side: float
	var _arc: float
	var _weave: float
	var _gates: bool

	func _init(rng: RandomNumberGenerator, origin: float, side: float, scale: float,
			length_m: float, entry: float, exit: float, gates: bool) -> void:
		# The shared fork solver expects a continuous rock fin.
		has_fork = false
		super(rng, origin, side, scale, true, length_m, entry, exit, 0.0, Region.SPIRES)
		has_fork = true
		_side = side
		_gates = gates
		# Preserve room for the staggered feet at the narrowest course width.
		_arc = rng.randf_range(212.0, 234.0) * lerpf(0.70, 1.0, scale)
		_weave = rng.randf_range(44.0, 48.0)
		_wide_half_width = 50.0 if gates else 42.0
		_slot_half_width = 18.0 if gates else 15.0
		fork = (start + finish) * 0.5
		sweep = fork
		slot = lerpf(start, finish, 0.25)
		nose = slot - 28.0
		preview = nose - 105.0
		# The pairs alternate across the wash. Leave a window between
		# successive pairs so a rider can switch lines part way through.
		for t: float in [0.25, 0.5, 0.75]:
			var west := lerpf(start, finish, t)
			var pair := lines(west)
			if not gates or t != 0.5:
				var stagger := rng.randf_range(22.0, 25.0) * (0.5 if gates else 1.0)
				var radius := rng.randf_range(33.0, 36.0) - (6.0 if gates else 0.0)
				pillars.append(Vector4(west + signf(fork - west) * 14.0, -signf(pair.y) * stagger,
						radius, rng.randf_range(74.0, 148.0)))
			var flank := pair.y + signf(pair.y) * 60.0
			if t == 0.5:
				flank = side * (90.0 if gates else 101.0)
			elif gates and t > 0.5:
				# The outside line is already turning back towards this gate.
				continue
			pillars.append(Vector4(west + rng.randf_range(-28.0, 28.0), flank,
					rng.randf_range(30.0, 37.0), rng.randf_range(126.0, 215.0)))

	func lines(west: float) -> Vector2:
		if west <= start or west >= finish:
			return Vector2.ZERO
		var t := inverse_lerp(start, finish, west)
		var arc := sin(PI * t)
		var cut := -sin(TAU * t) if _gates else cos(2.0 * TAU * t)
		cut *= smoothstep(0.0, 0.25, minf(t, 1.0 - t))
		return _side * Vector2(_arc * arc * arc, _weave * cut)

	func half_width(west: float) -> float:
		var edge := _entry_width if west < fork else _exit_width
		return lerpf(edge, _wide_half_width, smoothstep(-45.0, 152.0, minf(west - start, finish - west)))

	func cut_half_width(_west: float) -> float:
		return _slot_half_width

	func inner_bank(west: float) -> float:
		var opening := smoothstep(0.0, 192.0, minf(west - start, finish - west))
		var spur := 88.0 * (1.0 - smoothstep(0.0, 165.0, absf(west - fork)))
		return -_side * lerpf(half_width(west), 184.0 - spur, opening)

	func outer_edge(west: float, side: float) -> float:
		if side == _side:
			return lines(west).x + side * half_width(west)
		return inner_bank(west)

	# The light bake and the solid cores use the same water-worn footprint.
	static func depth_at(dx: float, dz: float, radius: float) -> float:
		return radius - maxf(dx, dz) - 0.26 * minf(dx, dz)

	# Return the distance inside rock and the height of the stack, or
	# zero height for the outer walls. Keep the centres of both lines clear.
	func profile(west: float, lateral: float, pair: Vector2) -> Vector2:
		var bank := maxf(_side * (lateral - pair.x) - half_width(west), _side * (inner_bank(west) - lateral))
		if bank >= -8.0:
			return Vector2(bank, 0.0)
		for p in pillars:
			var dx := absf(west - p.x) * LONG_AXIS
			var dz := absf(lateral - p.y)
			if maxf(dx, dz) >= p.z + 26.0:
				continue
			var depth := depth_at(dx, dz, p.z)
			if depth > bank:
				bank = depth
				if bank > -8.0:
					return Vector2(depth, p.w)
		return Vector2(bank, 0.0)

	func bank_distance(west: float, lateral: float, pair: Vector2) -> float:
		return profile(west, lateral, pair).x

	func bank_rise(west: float, from_wide: float) -> float:
		var weight := 1.0 - smoothstep(0.0, (finish - start) * 0.5, absf(west - fork))
		var shoulder := smoothstep(2.0, _wide_half_width, _side * from_wide)
		return 9.0 * weight * shoulder


var reaches: Array[Reach] = []
var spans: Array[Span] = []
var region_edges := Vector4.ZERO
# For each interior region (Narrows, Fracture, Spires), its slot between
# the four transitions. A skipped region has two identical endpoints.
var interior_slots := Vector3i(0, 1, 2)
var rim_scale := 1.0
var landmark_west := -INF
var landmark_side := 0.0
var offset: float
var towers: Array[Vector2] = [TOWER]
var first_rocks := 510.0
var last_rocks := 2000.0
var _joins := PackedFloat32Array()
var _tower_midpoints := PackedFloat32Array()


func _init(seed_value: int, scale: float = 1.0, section: int = 0, tower_offsets: Array[float] = []) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(seed_value, section))
	offset = section * SPAN
	if not tower_offsets.is_empty():
		_build_course(rng, scale, tower_offsets)
		return
	var first_early := rng.randf() < 0.5
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	reaches.append(Reach.new(rng, 250.0, side, scale, first_early, 1000.0, 0.0, 120.0))
	# Alternate the wide bank so the second choice tests the other turn.
	var second_early := rng.randf() < 0.5
	if first_early == second_early:
		side = -side
	_joins.append(CENTER)
	reaches.append(Reach.new(rng, CENTER, side, scale, second_early, 1000.0, 120.0, 0.0))


func _build_course(rng: RandomNumberGenerator, scale: float, tower_offsets: Array[float]) -> void:
	# Keep towers on the campaign axis. Longer legs get additional bends
	# instead of stretching a single fork over several kilometres.
	towers.clear()
	first_rocks = 230.0
	last_rocks = -tower_offsets.back() - 360.0
	var previous := 0.0
	var entry := 0.0
	var bank := 1.0 if rng.randf() < 0.5 else -1.0
	var last_bank := 0.0
	var patterns := RandomNumberGenerator.new()
	patterns.seed = hash(Vector2i(rng.seed, 3389))
	if tower_offsets.size() >= 8:
		# Preserve the four-region reference course, with no fifth stretch.
		region_edges = -Vector4(tower_offsets[1], tower_offsets[3], tower_offsets[5], tower_offsets[5])
	for i in tower_offsets.size():
		var west := -tower_offsets[i]
		if i > 0:
			_tower_midpoints.append((previous + west) * 0.5)
		towers.append(Vector2(-west, 0.0))
		# The final fork merges before the encounter trigger. Leave a wide
		# arena around the boss, including the far side of the last tower.
		var final := i == tower_offsets.size() - 1
		var distance := (last_rocks if final else west) - previous
		var count := maxi(1, floori(distance / 1000.0))
		var length_m := distance / count
		var zone: Region = [Region.DESCENT, Region.NARROWS, Region.FRACTURE, Region.ABYSS][mini(i / 2, 3)]
		for j in count:
			var origin := previous + j * length_m
			if not reaches.is_empty():
				_joins.append(origin)
			var exit_width := 360.0 if final else rng.randf_range(105.0, 135.0)
			if j < count - 1:
				exit_width = rng.randf_range(34.0, 64.0)
			var early := rng.randf() < 0.5
			var finale := final and j == count - 1
			if finale:
				early = true
			var side := bank if early else -bank
			var shoulder := rng.randf_range(-2.0, 9.0)
			var double_bend := (i == 3 or (i == 4 and j == 1) or (i == 6 and j == 0))
			var reach := Reach.new(rng, origin, side, scale, early, length_m, entry, exit_width,
					shoulder, zone, double_bend, west if finale else 0.0)
			reaches.append(reach)
			_place_spans(reach, i + 1, j)
			entry = exit_width
			# Teach the two sides, then break the alternation without ever
			# asking for the same line more than twice in succession.
			var repeat := i == 1 or (i > 1 and patterns.randf() < 0.46)
			var previous_bank := bank
			if not repeat or bank == last_bank:
				bank = -bank
			last_bank = previous_bank
		previous = west


func _place_spans(reach: Reach, tower: int, part: int) -> void:
	if tower == 3 or (tower == 7 and part == 1):
		_add_span(reach, Roof.BRIDGE)
	elif tower == 4 or (tower == 6 and part == 1):
		_add_span(reach, Roof.SHELF)
	elif reach.region == Region.FRACTURE and part == 0:
		_add_span(reach, Roof.SLAB)
	elif reach.arena > 0.0:
		_add_span(reach, Roof.VAULT)


func _add_span(reach: Reach, style: Roof) -> void:
	# Sweeps have a single channel. Inside cuts sit between the divider
	# and the outer wall, leaving the broad alternative under open sky.
	if style == Roof.BRIDGE:
		reach.span = Span.new(Roof.BRIDGE, reach.sweep, reach.lines(reach.sweep).x,
				84.0, reach.half_width(reach.sweep) + 67.0, 37.0)
	elif style == Roof.SHELF:
		reach.span = Span.new(Roof.SHELF, reach.slot, reach.lines(reach.slot).y, 62.0, 62.0, 31.0)
	elif style == Roof.SLAB:
		reach.span = Span.new(Roof.SLAB, reach.sweep, reach.lines(reach.sweep).x,
				51.0, reach.half_width(reach.sweep) + 69.0, 46.0)
	elif style == Roof.VAULT:
		var at := reach.arena - 535.0 if reach.arena > 0.0 else reach.sweep
		reach.span = Span.new(Roof.VAULT, at, reach.lines(at).x, 162.0, 103.0, 32.0)
	if reach.span:
		spans.append(reach.span)


func reach_at(west: float) -> Reach:
	return reaches[_joins.bsearch(west, false)]


func nearest_tower(west: float) -> Vector2:
	return towers[_tower_midpoints.bsearch(west)]


func is_arena_tower(west: float) -> bool:
	# At a join, reach_at can already describe the next tower's approach.
	return west > 0.0 and reach_at(west).arena == west


func pad_distance(p: Vector2) -> float:
	var from_tower := p - nearest_tower(-p.x)
	if towers.size() > 1 or region_edges.x > 0.0:
		# The upgrade menu returns the glider west of the tower.
		from_tower.x -= clampf(from_tower.x, -55.0, 0.0)
	return from_tower.length()


func route_z(west: float, inside: bool = false) -> float:
	var pair := reach_at(west).lines(west)
	return offset + (pair.y if inside else pair.x)


func bank_distance(west: float, z: float) -> float:
	var reach := reach_at(west)
	return reach.bank_distance(west, z - offset, reach.lines(west))


func clear_for_rock(p: Vector2, radius: float) -> bool:
	if region_edges.x > 0.0 and (p.x >= 0.0 or p.x <= towers[-1].x - 260.0):
		return absf(p.y) > 38.0 + radius
	if pad_distance(p) < 50.0 + radius:
		return false
	var west := -p.x
	var reach := reach_at(west)
	var pair := reach.lines(west)
	var bank := reach.bank_distance(west, p.y - offset, pair)
	if bank < -8.0:
		return false
	# No boulders spilling onto the high line or obscuring either entrance.
	if bank < radius + 3.0 and west >= reach.preview - radius and west <= reach.nose + 45.0 + radius:
		return false
	if bank < radius and reach.bank_rise(west, p.y - offset - pair.x) > 0.5:
		return false
	# A footprint can project across the turn even if its centre is dry.
	var margin := 12.0 + radius
	for inside in [false, true]:
		var a := Vector2(p.x + margin, route_z(-p.x - margin, inside))
		var b := Vector2(p.x, route_z(-p.x, inside))
		var c := Vector2(p.x - margin, route_z(-p.x + margin, inside))
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) < margin:
			return false
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, b, c)) < margin:
			return false
	return true
