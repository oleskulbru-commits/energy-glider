extends "res://scripts/test/badlands_combat_scatter.gd"

## Use the shared contour fitter. Only the channel layout decides where
## rocks can go. All coordinates here are in world space.
const CanyonHeight := preload("res://scripts/test/canyons_height.gd")
const Plan := CanyonHeight.Plan
const Detail := preload("res://scripts/test/canyons_rocks.gd")
const Headlands := preload("res://scripts/test/canyons_headlands.gd")
var _boxes: Dictionary[int, AABB]
var _low_faces := PackedVector2Array()


func _init(footprints: Array[AABB], boxes: Dictionary[int, AABB]) -> void:
	super(footprints)
	_boxes = boxes


func scatter(field: Heights, key: Vector2i, seed_value: int) -> Dictionary:
	# Finish every collidable rock first. The decorative pass has its own
	# random sequence and never participates in the collision batches.
	super.scatter(field, key, seed_value)
	var bounds := Rect2(Vector2(key) * ChunkBuilder.CHUNK_SIZE, Vector2.ONE * ChunkBuilder.CHUNK_SIZE)
	var plan := (field as CanyonHeight).plan_at(bounds.get_center().y)
	if absf(bounds.get_center().y - plan.offset) < 420.0:
		# Keep this pass independent of both the large outcrops and rockfalls.
		_rng.seed = hash(Vector3i(key.x, key.y, seed_value + 1789))
		for point in _low_faces:
			_place_ledge(point)
		_landforms(bounds, plan)
		_rng.seed = hash(Vector3i(key.x, roundi(plan.offset), seed_value + 1817))
		_rockfalls(bounds, plan)
		_rng.seed = hash(Vector3i(key.x, roundi(plan.offset), seed_value + 1873))
		_upper_faces(bounds, plan)
		if plan.region_edges.x > 0.0 and key.x >= 0 and key.x <= 2:
			_rng.seed = hash(Vector3i(key.x, key.y, seed_value + 1927))
			_slide_debris(bounds, Headlands.LEFT_BLOCK)
			_slide_debris(bounds, Headlands.RIGHT_BLOCK)
		elif plan.region_edges.x > 0.0 and bounds.position.x < plan.towers[-1].x:
			_rng.seed = hash(Vector3i(key.x, key.y, seed_value + 1931))
			_slide_debris(bounds, Headlands.EXIT_LEFT_BLOCK, plan.towers[-1].x, -1.0)
			_slide_debris(bounds, Headlands.EXIT_RIGHT_BLOCK, plan.towers[-1].x, -1.0)
	return _batches


func _scatter_slopes(bounds: Rect2) -> void:
	# Both ends already have their own outcrops and landslide deposits.
	# The generic pass would also populate the tops of the plateaus.
	var plan := (_field as CanyonHeight).plan_at(bounds.get_center().y)
	if plan.region_edges.x > 0.0:
		var exit_x := plan.towers[-1].x
		if bounds.position.x >= 0.0 or bounds.end.x <= exit_x:
			return
		if (bounds.end.x > Headlands.WEST or bounds.position.x < exit_x - Headlands.EXIT_INNER) and absf(bounds.get_center().y) > 420.0:
			return
	super._scatter_slopes(bounds)


func _slide_debris(bounds: Rect2, block: Vector2, origin_x := 0.0, direction := 1.0) -> void:
	# Seat angular fragments along the two fans. Each chunk owns the
	# fragments centred in it, including where a fan crosses a seam.
	for i in 22:
		var dx := _rng.randf_range(92.0, 338.0)
		var spread := 24.0 + 0.12 * dx
		var dz := _rng.randf_range(-spread, spread) - Headlands.FAN_DRIFT * dx
		var p := Vector2(origin_x + direction * (block.x + dx), block.y + signf(block.y) * dz)
		if not bounds.has_point(p):
			continue
		var id := _rng.randi_range(Rocks.SLAB, Rocks.PILLAR - 1)
		var size := lerpf(1.65, 0.51, smoothstep(92.0, 338.0, dx))
		_cluster(p, id, size, _rng.randf_range(-0.85, 0.85))


func _place_landmarks(bounds: Rect2) -> void:
	# The normal scatter rejects steep slopes. Embed occasional layered
	# outcrops in the foot of the wall, aligned to the local watercourse.
	var plan := (_field as CanyonHeight).plan_at(bounds.get_center().y)
	if absf(bounds.get_center().y - plan.offset) > 420.0:
		return
	if bounds.position.x >= 0.0 and plan.region_edges.x > 0.0:
		_mouth_outcrops(bounds, plan)
		return
	if plan.region_edges.x > 0.0 and bounds.position.x < plan.towers[-1].x:
		_mouth_outcrops(bounds, plan, true)
		if bounds.end.x <= plan.towers[-1].x:
			return
	for i in 12:
		var west := -bounds.position.x - (i + _rng.randf()) * bounds.size.x / 12.0
		if west < plan.first_rocks or west > plan.last_rocks - 10.0:
			continue
		var reach := plan.reach_at(west)
		var yaw := atan2(plan.route_z(west + 8.0) - plan.route_z(west - 8.0), 16.0)
		for side: float in [-1.0, 1.0]:
			var edge := reach.half_width(west) + _rng.randf_range(-3.0, 11.0)
			var p := Vector2(-west, plan.route_z(west) + side * edge)
			if not bounds.has_point(p) or _rng.randf() > 0.52:
				continue
			var size := _rng.randf_range(0.55, 1.20)
			if not plan.clear_for_rock(p, size * 16.0):
				continue
			var id := _rng.randi_range(Rocks.OUTCROP, Rocks.BOULDER - 1)
			var low := minf(_height(p), _height(p - Vector2(0, side * 10.0)))
			var basis := Basis(Vector3.UP, yaw + _rng.randf_range(-0.24, 0.24))
			basis = basis.scaled(Vector3(size, size * _rng.randf_range(1.0, 1.85), size))
			_add(id, Transform3D(basis, Vector3(p.x, low - 0.8, p.y)))
			_centers.append(p)
			_debris(p, 10.0 * size, 8)


func _mouth_outcrops(bounds: Rect2, plan: Plan, leaving := false) -> void:
	# Broken sandstone benches lead into the two headlands. The exposed
	# ends grow taller toward the mouth, well clear of the glider line.
	var near := 260.0 if leaving else 0.0
	var far := 915.0 if leaving else 1090.0
	for i in (11 if leaving else 7):
		var x := bounds.position.x + _rng.randf_range(6.0, 250.0)
		var distance := plan.towers[-1].x - x if leaving else x
		if distance < near or distance > far:
			continue
		var side := signf(bounds.get_center().y)
		var p := Vector2(x, side * _rng.randf_range(54.0, 155.0))
		if not bounds.has_point(p):
			continue
		var size := _rng.randf_range(0.76, 1.48) * lerpf(0.62, 2.35, smoothstep(1080.0, 38.0, distance))
		if not plan.clear_for_rock(p, 17.0 * size):
			continue
		var id := _rng.randi_range(Rocks.OUTCROP, Rocks.BOULDER - 1)
		if _rng.randf() < 0.22:
			id = _rng.randi_range(Rocks.FIN, Rocks.ARCH - 1)
		_cluster(p, id, size, _rng.randf_range(-0.83, 0.83))
	# Place smaller fragments at the toes of the dunes. These use the
	# same slope fit and collision as loose rocks farther into the canyon.
	if absf(bounds.get_center().y) < bounds.size.y:
		for i in 6:
			var x := bounds.position.x + _rng.randf_range(4.0, 252.0)
			var distance := plan.towers[-1].x - x if leaving else x
			if distance >= near and distance < minf(far, 1020.0):
				var p := Vector2(x, signf(bounds.get_center().y) * _rng.randf_range(45.0, 82.0))
				_cluster(p, _rng.randi_range(Rocks.BOULDER, Rocks.PILLAR - 1),
						_rng.randf_range(0.53, 1.32), _rng.randf_range(-PI, PI))


func _clear(p: Vector2, radius: float) -> bool:
	return (_field as CanyonHeight).plan_at(p.y).clear_for_rock(p, radius)


func _place_face(p: Vector2, mass: float) -> void:
	var plan := (_field as CanyonHeight).plan_at(p.y)
	var bank := plan.bank_distance(-p.x, p.y)
	if bank < 12.0 or bank > 76.0:
		return
	var reach := plan.reach_at(-p.x)
	# Protect the approaching sightline on the divider. The two outer
	# walls can still carry detail all the way around the bend.
	var lines := reach.lines(-p.x) + Vector2.ONE * plan.offset
	if -p.x < reach.nose + 44.0 and (p.y - lines.x) * (p.y - lines.y) < 0.0:
		return
	var height := _height(p)
	if height < 39.0 and bank < 46.0:
		_low_faces.append(p)
	if bank >= 20.0 and height >= 30.0:
		super._place_face(p, mass)


func _upper_faces(bounds: Rect2, plan: Plan) -> void:
	# The shared contour pass stops at 116 m. Sample the three upper
	# steps from the outer bank, never from the divider between routes.
	var sites := PackedVector2Array()
	for side: float in [-1.0, 1.0]:
		for setback: float in [58.0, 88.0, 128.0]:
			for i in 14:
				var west := -bounds.end.x + bounds.size.x * (i + _rng.randf()) / 14.0
				var p := Vector2(-west, _edge(plan, west, side) + side * setback)
				if bounds.has_point(p) and _height(p) > 128.0:
					sites.append(p)
	# Finish generating sites before consuming random numbers for the fit.
	# Adjacent chunk rows must agree on which one owns each site.
	for p in sites:
		_place_ledge(p, true)


func _place_ledge(p: Vector2, upper := false) -> void:
	# Fit to the local face instead of walking uphill to the rim. Larger
	# buttresses follow the broad slope and stay buried at the base.
	var reach := 8.0 if upper else 3.0
	var dx := Vector2.RIGHT * reach
	var dz := Vector2.DOWN * reach
	var slope := Vector2(_height(p - dx) - _height(p + dx), _height(p - dz) - _height(p + dz))
	if slope.length() < 5.4:
		return
	var down := slope.normalized()
	var anchor := Vector3(p.x, _height(p), p.y)
	var width := _rng.randf_range(23.0, 43.0) if upper else _rng.randf_range(7.0, 14.0)
	for other in _anchors:
		if anchor.distance_squared_to(other) < width * width * 1.45:
			return
	var depth := _rng.randf_range(9.0, 15.0) if upper else _rng.randf_range(3.2, 6.3)
	var foot := _height(p + down * depth)
	var lift := _rng.randf_range(15.0, 44.0) if upper else _rng.randf_range(3.0, 9.0)
	var top := minf(anchor.y + lift, _height(p - down * 4.0) + 1.5)
	if top - foot < (32.0 if upper else 5.0):
		return
	var style := 3 + (_wall_style + _rng.randi_range(0, 1)) % 3
	if _seat_face(style, Vector3(p.x, foot, p.y), down, Vector3(width, top - foot, depth), 1.0):
		_anchors.append(anchor)


func _fit(variant: int, origin: Vector3, facing: Vector2, size: Vector3, factor: float) -> bool:
	# Lengthen shelves along the contour and narrow the fluted rim pieces.
	var width := 1.14
	if variant == 3 or variant == 5:
		width = 1.65
	elif variant == 0:
		width = 0.91
	var span := size * Vector3(width, 1.0, 0.97)
	if super._fit(variant, origin, facing, span, factor):
		return true
	# Tight bends still have room for a narrower buttress.
	return factor == BASE_SCALE and super._fit(variant, origin, facing, span, 1.0)


func _clear_at(p: Vector2, radius: float, _bottom: float) -> bool:
	# Test the complete rotated footprint, including room for a sloping
	# bank edge. The loose boulders keep their original clearance rules.
	var plan := (_field as CanyonHeight).plan_at(p.y)
	return plan.bank_distance(-p.x, p.y) >= 1.4 * radius + 6.0 and plan.clear_for_rock(p, radius)


func _landforms(bounds: Rect2, plan: Plan) -> void:
	# A span belongs to exactly one chunk even when it crosses several seams.
	for span in plan.spans:
		if bounds.has_point(Vector2(-span.west, span.z)):
			var scale := Basis.from_scale(Vector3(span.length * 0.01, 1.0, span.radius * 0.01))
			_add(Detail.ROOF + span.kind, Transform3D(scale, Vector3(-span.west, span.soffit, span.z)))
	for i in plan.reaches.size():
		var reach := plan.reaches[i]
		if reach.finish < -bounds.end.x or reach.start > -bounds.position.x:
			continue
		if not reach.has_fork:
			# Anchor dressing to the outer walls. A single channel has no divider.
			for side: float in [-1.0, 1.0]:
				var style := Detail.COLLAPSE if reach.region == Plan.Region.FRACTURE else Detail.GATE
				_bank_piece(bounds, plan, style, reach.sweep + side * 85.0, side, Vector3(1.35, 1.9, 1.2))
		elif reach.region == Plan.Region.FRACTURE:
			var side := signf(reach.lines(reach.sweep).x)
			for j in 3:
				var at := reach.sweep + (j - 1) * 59.0
				_bank_piece(bounds, plan, Detail.COLLAPSE, at, side, Vector3(1.45, 1.8 + j * 0.6, 1.24), 0.19 * (j - 1))
			_bank_piece(bounds, plan, Detail.OVERHANG, reach.fork, -side, Vector3(2.2, 1.9, 1.45))
		elif reach.region == Plan.Region.ABYSS:
			_split_crown(bounds, plan, reach)
			for side: float in [-1.0, 1.0]:
				_bank_piece(bounds, plan, Detail.GATE, reach.sweep + 55.0 * side, side, Vector3(1.8, 2.7, 1.12))
		elif i % 2 == 0:
			_split_crown(bounds, plan, reach)
		else:
			var slot := reach.lines(reach.slot)
			_bank_piece(bounds, plan, Detail.OVERHANG, reach.slot, signf(slot.y - slot.x), Vector3.ONE)
	for tower in plan.towers:
		var west := -tower.x
		if plan.is_arena_tower(west):
			# Seat the two staggered banks of broken columns on the outer
			# rim. Stop before the last pair would stand above the retreating
			# scarp as two isolated needles at the canyon exit.
			var columns := 4 if tower == plan.towers[-1] else 5
			for side: float in [-1.0, 1.0]:
				for j in columns:
					var at := west - 290.0 + j * 134.0 + side * 14.0
					var style := Detail.GATE if j % 2 == 0 else Detail.COLLAPSE
					_bank_piece(bounds, plan, style, at, side, Vector3(2.1, 1.9 + j * 0.25, 1.45))
			continue
		if west + 92.0 < -bounds.end.x or west + 68.0 > -bounds.position.x:
			continue
		var incoming := plan.reach_at(west - 1.0)
		var fork := incoming.lines(incoming.fork)
		var side := signf(fork.x - fork.y) if incoming.has_fork else 1.0
		_bank_piece(bounds, plan, Detail.GATE, west + 68.0, side, Vector3(1.36, 1.34, 0.77))
		_bank_piece(bounds, plan, Detail.GATE, west + 92.0, -side, Vector3(1.47, 1.50, 0.74))


func _split_crown(bounds: Rect2, plan: Plan, first: Plan.Reach) -> void:
	# Centre the split crown on the rock between the two channels, allowing
	# for the wider bank. Its notch faces the approaching player.
	var pair := first.lines(first.fork)
	var side := signf(pair.x - pair.y)
	var mid := 0.5 * (pair.x + pair.y - side * (first.half_width(first.fork) - first.cut_half_width(first.fork)))
	var p := Vector2(-first.fork, plan.offset + mid)
	if bounds.has_point(p) and plan.bank_distance(-p.x, p.y) > 37.0:
		var y := _height(p) - 3.0
		_add(Detail.SPLIT, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(p.x, y, p.y)))

	# A slipped wall on the broad sweep.
	_bank_piece(bounds, plan, Detail.COLLAPSE, first.sweep + 42.0, -side, Vector3(1.0, 1.0, 0.73))


func _rockfalls(bounds: Rect2, plan: Plan) -> void:
	# Neighbouring rows generate the same candidates. Only the chunk
	# containing the fitted centre owns a piece, even on a streaming seam.
	for side: float in [-1.0, 1.0]:
		for i in 6:
			var west := -bounds.end.x + bounds.size.x * (i + _rng.randf_range(0.21, 0.79)) / 6.0
			var reach := plan.reach_at(west)
			if west < plan.first_rocks or west > plan.last_rocks or absf(west + plan.nearest_tower(west).x) < 118.0:
				continue
			if west >= reach.preview - 20.0 and west <= reach.nose + 56.0:
				continue
			var scale := _rng.randf_range(0.62, 1.38)
			if _rng.randf() < 0.64:
				_bank_piece(bounds, plan, Detail.SLIDE, west, side, Vector3.ONE * scale)
			for j in _rng.randi_range(1, 3):
				var at := west + _rng.randf_range(-13.0, 13.0)
				var size := _rng.randf_range(0.45, 1.03) * scale
				_bank_piece(bounds, plan, Detail.SHINGLE, at, side, Vector3.ONE * size, _rng.randf_range(-0.6, 0.6))


# Outermost edge of either riding line on this side, including the shoulder.
func _edge(plan: Plan, west: float, side: float) -> float:
	var reach := plan.reach_at(west)
	var pair := reach.lines(west)
	return plan.offset + side * maxf(side * pair.x + reach.half_width(west),
			side * pair.y + reach.cut_half_width(west))


func _bank_piece(bounds: Rect2, plan: Plan, id: int, west: float, side: float, size: Vector3, turn := 0.0) -> void:
	if -west < bounds.position.x or -west >= bounds.end.x:
		return
	var slope := _edge(plan, west + 10.0, side) - _edge(plan, west - 10.0, side)
	var yaw := atan2(slope, 20.0) + turn + (PI if side > 0 else 0.0)
	var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(size)
	var box := _boxes[id]
	# Slide the entire rotated footprint out of the channel. Sample along
	# the long edges too, since a shelf can span the apex of a bend.
	var edge := _edge(plan, west, side)
	var setback := 0.0
	for x in 9:
		for z in [box.position.z, box.end.z]:
			var offset := basis * Vector3(box.position.x + box.size.x * x / 8.0, 0, z)
			var bank := _edge(plan, west - offset.x, side)
			setback = maxf(setback, side * (bank - edge - offset.z))
	var margin := 1.6 if id == Detail.SHINGLE else 3.5
	var p := Vector2(-west, edge + side * (setback + margin))
	if not bounds.has_point(p):
		return
	# Seat the low edge in the sand. Account for the cross-slope under
	# both ends of a fallen slab so the downslope end cannot hover.
	var toe := Vector2(basis.z.x, basis.z.z) * box.end.z
	var y := minf(_height(p), _height(p + toe * 0.76))
	if id >= Detail.SLIDE:
		var arm := Vector2(basis.x.x, basis.x.z) * box.size.x * 0.35
		for end: Vector2 in [p - arm, p + arm]:
			y = minf(y, minf(_height(end), _height(end + toe * 0.65)))
	_add(id, Transform3D(basis, Vector3(p.x, y - 0.25, p.y)))
