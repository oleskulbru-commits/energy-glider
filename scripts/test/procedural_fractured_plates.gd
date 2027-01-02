extends "res://scripts/test/wasteland_plates.gd"

const Field := preload("res://scripts/test/procedural_fractured_height.gd")
const Outcrops := preload("res://scripts/test/procedural_fractured_outcrops.gd")
const LIGHTING: Outcrops.Light = preload(Outcrops.Light.PATH)
const Plan := preload("res://scripts/test/procedural_fractured_plan.gd")
# Relative spawn weights by count. Each interval also selects a continuous
# footprint within that size class, in square metres.
const SMALL_WEIGHT := 25.0
const MEDIUM_WEIGHT := 65.0
const LARGE_WEIGHT := 10.0
const LARGE_AREA := 8000.0
const LARGE_SPACING := 145.0
const PITCH := 60.0
const RADIUS := 180.0
const CELL_RANGE := RADIUS * 2.0 + 32.0
const RIM_OVERLAP := 3.25 # More than the maximum 2.9 m of edge wear.
var details := {}
var light_rims := PackedVector3Array()
var _scatter := RandomNumberGenerator.new()
var _basin: Field
var _slab: Plan.Site
var _folds := FastNoiseLite.new()
var _rift := FastNoiseLite.new()
var _strike := Vector2.RIGHT
var _throw := 0.0
var _uplift := 0.0
var _exposure := 0.0
var _beds := 0
var _ramp: Plan.Ramp
var _rim_start := 0
var _grain := Vector2.RIGHT
var _scar := 0.0
var _banks: Array[PackedInt32Array] = []
var _footprints: Array[PackedVector2Array] = []
var _shelf := PackedVector2Array()


func _configure(field: Field) -> void:
	_field = field
	_basin = field
	_wear.seed = field.world_seed + 197
	_wear.frequency = 0.105
	_wear.fractal_octaves = 3
	_folds.seed = field.world_seed + 431
	_folds.frequency = 0.012
	_folds.fractal_octaves = 2
	_folds.fractal_gain = 0.27
	_rift.seed = field.world_seed + 641
	_rift.frequency = 0.0125
	_rift.fractal_octaves = 4
	_rift.fractal_gain = 0.43
	_strike = Vector2.from_angle(float(hash(_rift.seed) & 255) * PI / 256.0)


func build(field: FloorField, key: Vector2i) -> Array:
	_configure(field as Field)
	var bounds := Rect2(Vector2(key) * ChunkBuilder.CHUNK_SIZE, Vector2.ONE * ChunkBuilder.CHUNK_SIZE)
	var sites := _neighbours(bounds)
	for site in sites:
		if not bounds.has_point(site.p):
			continue
		var blend := field.badlands_weight(site.p.x, site.p.y)
		if blend < 0.17:
			continue
		var pieces: Array[PackedVector2Array] = []
		var corners := _cell(site, sites, pieces)
		_build_piece(site, corners, blend)
		# Keep the entire cell in its original chunk, including fragments
		# whose new centre may fall on the far side of a chunk boundary.
		for piece in pieces:
			var center := Vector2.ZERO
			for point in piece:
				center += point
			center /= piece.size()
			for i in piece.size():
				piece[i] -= center
			var part := Plan.Site.new(site.p + center, Plan.Kind.BROKEN, 2.5)
			_build_piece(part, piece, field.badlands_weight(part.p.x, part.p.y))
	_join_banks()
	var result := _arrays()
	if not result.is_empty() and not _shelf.is_empty():
		_shelf.resize(_vertices.size())
		result[Mesh.ARRAY_TEX_UV2] = _shelf
	return result


func _build_piece(site: Plan.Site, corners: PackedVector2Array, blend: float) -> void:
	_rng.seed = hash(Vector3i(roundi(site.p.x), _field.world_seed + 13, roundi(site.p.y)))
	var fragment := site.kind == Plan.Kind.BROKEN
	_uplift = _rng.randf_range(-0.62, 0.65) if fragment else _rng.randf_range(-0.2, 0.22)
	_throw = 0.0
	if fragment:
		var clearance := _route_distance(site.p)
		_throw = _basin.plan.geology.buckle(site.p, clearance) * smoothstep(0.65, 0.96, blend)
		if blend > 0.94:
			_tilt_fragment(site, corners)
	_exposure = _throw + site.rise
	if site.slope != Vector2.ZERO:
		for corner in corners:
			_exposure = maxf(_exposure, _throw + site.rise + site.slope.dot(corner))
	_beds = 0
	if blend > 0.58 and (_exposure >= 7.0 or (blend > 0.72 and absf(site.p.y) < 510.0)):
		_beds = 1 + int(_exposure > 16.0) + int(_exposure > 26.0)
	_slab = site
	_grain = _basin.plan.geology.nearest(site.p).strike
	_scar = smoothstep(0.63, 0.94, blend) * (0.56 + 0.44 * smoothstep(0.0, 15.0, _exposure))
	_ramp = null
	if not fragment and site.slope != Vector2.ZERO:
		for ramp in _basin.plan.ramps:
			if ramp.slab == site:
				_ramp = ramp
				break
	var step := lerpf(1.1, 3.6, smoothstep(230.0, 550.0, absf(site.p.y)))
	_rim_start = _indices.size()
	_emit_plate(site.p, corners, 1.0, _uplift, _rng.randf(), blend, step)
	if fragment and _rng.randf() < 0.048:
		var vent := site.p + corners[0].normalized() * (corners[0].length() + site.inset)
		vent = _fault_point(vent)
		var lip := _basin.sheet(vent.x, vent.y)
		if _field.excavation(Vector3(vent.x, lip, vent.y), _field.badlands_weight(vent.x, vent.y)) > 180.0:
			vents.append(Vector3(vent.x, lip, vent.y))


func _route_distance(p: Vector2) -> float:
	if absf(p.y) > 355.0:
		return 110.0
	return minf(absf(p.y - _basin.plan.route_z(-p.x)), absf(p.y - _basin.plan.route_z(-p.x, true)))


func _tilt_fragment(site: Plan.Site, corners: PackedVector2Array) -> void:
	# These sites are worker-local. Use a separate hash so the chips,
	# vents and outline of an existing seed stay in the same places.
	var value := hash(Vector3i(roundi(site.p.x), _field.world_seed + 73, roundi(site.p.y)))
	if _throw < 4.0 and value % 3 != 0:
		return
	var axis := Vector2.from_angle(float(value & 255) * TAU / 256.0)
	if _throw >= 4.0:
		# Neighbouring pieces hinge towards the same fault.
		axis = -_basin.plan.geology.nearest(site.p).bank.rotated(sin(value) * 0.34)
	var grade := lerpf(0.14, 0.36, float(value >> 8 & 255) / 255.0)
	var low := 0.0
	var high := 0.0
	for corner in corners:
		low = minf(low, axis.dot(corner))
		high = maxf(high, axis.dot(corner))
	var crest := _throw + _basin.plan.geology.fold(site.p.x, site.p.y)
	grade = minf(grade, minf(22.0, 47.0 - crest) / (high - low))
	site.slope = axis * grade
	site.rise = -low * grade


func _neighbours(bounds: Rect2) -> Array[Plan.Site]:
	# Generate the same neighbourhood on either side of a chunk boundary.
	# Each slab, including any overhang, is owned by its centre chunk.
	var sites := _basin.plan.sites.duplicate()
	var halo := bounds.grow(CELL_RANGE)
	# Rotate the scatter grid, then thin it in patches. Retaining one
	# site per 3×3 block bounds the size of any non-route slab.
	var grid := Transform2D(float(_basin.world_seed % 90) * PI / 180.0, Vector2.ZERO)
	var local := grid.affine_inverse() * halo
	for x in range(floori(local.position.x / PITCH), ceili(local.end.x / PITCH)):
		for z in range(floori(local.position.y / PITCH), ceili(local.end.y / PITCH)):
			var value := hash(Vector3i(x, _basin.world_seed, z))
			var jitter := Vector2(value & 4095, value >> 12 & 4095) / 4095.0
			var p := grid * ((Vector2(x, z) + Vector2.ONE * 0.12 + jitter * 0.76) * PITCH)
			if not halo.has_point(p):
				continue
			var fault := _basin.plan.geology.nearest(p)
			var along := fault.strike.dot(p - fault.origin)
			var damage := sin(along * 0.013 + fault.phase) * 0.76 + _basin._shelf.get_noise_2dv(p * 0.66)
			var fracture := smoothstep(-0.68, 0.68, damage)
			if x % 3 != 0 or z % 3 != 0:
				if float(value >> 24 & 255) / 255.0 > lerpf(0.46, 0.71, fracture):
					continue
			if _basin.plan.allows_fragment(p):
				var margin := 1.1 + float(value >> 8 & 255) * 0.012
				var fragment := Plan.Site.new(p, Plan.Kind.BROKEN, margin)
				fragment.fracture = fracture
				for line in _basin.plan.geology.faults:
					fragment.block = fragment.block * 2 + int(line.offset(p) > 0.0)
				# Shorter secondary fissures cross the main fault system.
				var bed := Vector2(_strike.dot(p) * 0.11, _strike.cross(p) * 0.35)
				fragment.fault_side = _rift.get_noise_2dv(bed) > 0.0
				sites.append(fragment)
	# Only generated fragments belong to this worker. Route sites in the
	# shared plan are read-only, and their boundaries stay on the jump line.
	for site in sites:
		if site.kind == Plan.Kind.BROKEN:
			site.target_area = _target_area(site, sites)
	return sites


func _cell(site: Plan.Site, neighbours: Array[Plan.Site],
		pieces: Array[PackedVector2Array] = []) -> PackedVector2Array:
	var d := RADIUS
	var poly := PackedVector2Array([Vector2(-d, -d), Vector2(d, -d), Vector2(d, d), Vector2(-d, d)])
	for other in neighbours:
		var axis := other.p - site.p
		var distance := axis.length()
		if distance == 0.0 or distance > CELL_RANGE:
			continue
		# Inset parallel to the shared edge, so jump width is independent
		# of the size of the landing. Never erode past a small slab's centre.
		var gap := other.inset if site.kind == Plan.Kind.SHARED else site.inset
		if site.kind == Plan.Kind.SHARED and other.kind == Plan.Kind.SHELF:
			gap = 3.0
		if other.kind == Plan.Kind.LEAP and (site.kind == Plan.Kind.SHARED or site.kind == Plan.Kind.SHELF):
			# A long-jump channel meeting the fork at an angle can cut
			# underneath the shelf route. Give the centre of the fork to
			# the junction, leaving the leap plate's own setback intact.
			if site.kind == Plan.Kind.SHARED:
				gap = 0.0
			elif not is_equal_approx(site.p.x, other.p.x):
				gap = -2.0
		if site.joined.has(other.p):
			gap = -RIM_OVERLAP
		var scale := 0.5
		if site.kind == Plan.Kind.BROKEN and other.kind == Plan.Kind.BROKEN:
			var damage := 0.5 * (site.fracture + other.fracture)
			if site.block != other.block:
				gap = 5.6 + gap * 0.78
			elif site.fault_side != other.fault_side:
				gap = lerpf(0.55, 7.0, damage)
			else:
				# Sample at the midpoint so both banks agree on the width.
				var joint := _rift.get_noise_2dv(site.p.lerp(other.p, 0.5) * 0.54)
				gap *= lerpf(0.16, 1.54, damage) * lerpf(0.24, 1.4, smoothstep(-0.22, 0.34, joint))
			# Move both sides of the same seam equally toward the smaller
			# site. Only weight a neighbour if we have its full spacing halo.
			if distance <= CELL_RANGE - LARGE_SPACING:
				var bias := (site.target_area - other.target_area) * 0.295
				scale += clampf(bias / (distance * distance), -0.18, 0.18)
		var extent := scale * distance
		poly = _clip(poly, axis, distance * (extent - minf(gap, 0.6 * extent)))
	if not site.joined.is_empty():
		for other in neighbours:
			if site.joined.has(other.p):
				poly = _taper_join(poly, site, other)
	var target := site.target_area if site.kind == Plan.Kind.BROKEN else _target_area(site, neighbours)
	return _split_cell(site, poly, pieces, target)


func _size_roll(p: Vector2) -> float:
	var value := hash(Vector3i(roundi(p.x), _basin.world_seed + 823, roundi(p.y)))
	return float(value & 0xffff) / 65536.0 * (SMALL_WEIGHT + MEDIUM_WEIGHT + LARGE_WEIGHT)


func _target_area(site: Plan.Site, neighbours: Array[Plan.Site]) -> float:
	var roll := _size_roll(site.p)
	if roll < SMALL_WEIGHT:
		return lerpf(1100.0, 2400.0, roll / SMALL_WEIGHT)
	if roll < SMALL_WEIGHT + MEDIUM_WEIGHT:
		return lerpf(2800.0, 7900.0, (roll - SMALL_WEIGHT) / MEDIUM_WEIGHT)
	# Use the higher roll as a stable tie-breaker between large candidates.
	# Looking at the original rolls makes this independent of chunk order.
	var fraction := (roll - SMALL_WEIGHT - MEDIUM_WEIGHT) / LARGE_WEIGHT
	for other in neighbours:
		if other == site or site.p.distance_squared_to(other.p) > LARGE_SPACING * LARGE_SPACING:
			continue
		var priority := _size_roll(other.p)
		if _broad_landing(other) or priority > roll or (priority == roll and other.p < site.p):
			return lerpf(2800.0, 7900.0, fraction)
	return lerpf(9000.0, 17500.0, fraction)


func _broad_landing(site: Plan.Site) -> bool:
	return site.kind == Plan.Kind.SHARED or not site.joined.is_empty()


func _split_threshold(site: Plan.Site, target: float) -> float:
	# The two halves of a joined landing share a single size budget.
	if not site.joined.is_empty():
		return minf(target * 0.5, 5600.0) + 200.0
	if site.kind != Plan.Kind.BROKEN:
		return target + 200.0
	# Leave enough excess for a medium-sized piece before splitting.
	# Near a wide junction, trim even an oversized medium cell early.
	var threshold := target + lerpf(4340.0, 2520.0, site.fracture)
	for other in _basin.plan.sites:
		if _broad_landing(other) and site.p.distance_squared_to(other.p) < LARGE_SPACING * LARGE_SPACING:
			return minf(threshold, LARGE_AREA)
	return threshold


func _area(poly: PackedVector2Array) -> float:
	var area := 0.0
	for i in poly.size():
		area += poly[i - 1].cross(poly[i])
	return area * 0.5


# Jump clearances exclude other sites. Fracture the unused edges of those
# cells here so small slabs can also form between the two routes.
func _split_cell(site: Plan.Site, poly: PackedVector2Array,
		pieces: Array[PackedVector2Array], target_area: float) -> PackedVector2Array:
	var value := hash(Vector3i(roundi(site.p.x), _basin.world_seed + 535, roundi(site.p.y)))
	var fragment := site.kind == Plan.Kind.BROKEN
	var threshold := _split_threshold(site, target_area)
	var angle := TAU * float(value >> 8 & 255) / 256.0
	for cut in 4:
		var area := _area(poly)
		if area < threshold:
			break
		var gap := 1.85 + float(value >> (cut + 17) & 15) * 0.38
		# Only accept a small offcut if it breaks up a broad landing.
		var best_score := 1550.0
		if not fragment and area > LARGE_AREA:
			best_score = 730.0
		var normal := Vector2.ZERO
		var limit := 0.0
		for j in 18:
			var axis := Vector2.from_angle(angle + TAU * j / 18.0)
			var keep := 14.0 if fragment else 19.0
			# Keep the jump line and 15 m dodges to either side of it.
			# The extra margin covers edge wear and the glider itself.
			for point in site.protected_points:
				keep = maxf(keep, point.dot(axis) + 6.5 + 15.0 * absf(axis.y))
			var reach := 0.0
			for corner in poly:
				reach = maxf(reach, corner.dot(axis))
			if reach - keep < 17.0:
				continue
			var edge := lerpf(keep, reach, 0.20 if fragment else 0.02)
			# Prefer sizeable pieces, with enough jitter to vary cut angles.
			var score := _area(_clip(poly, -axis, -edge - gap))
			score *= 0.75 + float(hash(Vector3i(value, cut, j)) & 255) / 512.0
			if score > best_score:
				best_score = score
				normal = axis
				limit = edge
		if normal == Vector2.ZERO:
			break
		var part := _clip(poly, -normal, -limit - gap)
		if _area(part) > 7700.0:
			_split_shoulder(part, normal, value + cut, pieces)
		else:
			pieces.append(part)
		poly = _clip(poly, normal, limit)
		angle += 1.75
	return poly


# Break long strips beside the route into unequal pieces, unless either
# half would erode into a sliver.
func _split_shoulder(part: PackedVector2Array, normal: Vector2, value: int,
		pieces: Array[PackedVector2Array]) -> void:
	var across := normal.orthogonal().rotated(0.65 * sin(value))
	var lo := INF
	var hi := -INF
	for p in part:
		lo = minf(lo, across.dot(p))
		hi = maxf(hi, across.dot(p))
	var split := lerpf(lo, hi, 0.4 + 0.2 * absf(cos(value)))
	var a := _clip(part, across, split - 2.0)
	var b := _clip(part, -across, -split - 2.0)
	if minf(_area(a), _area(b)) > 1800.0:
		pieces.append(a)
		pieces.append(b)
	else:
		pieces.append(part)


func _taper_join(poly: PackedVector2Array, site: Plan.Site, other: Plan.Site) -> PackedVector2Array:
	# On intermediate shelves the fault reaches in from each shoulder.
	# Leave the actual line of travel solid, including room to dodge on bends.
	var breadth := minf(site.breadth, other.breadth)
	if breadth >= 1.0:
		return poly
	var mid := site.p.lerp(other.p, 0.5)
	var normal := site.p.direction_to(other.p)
	var rim := site.p.distance_to(mid) + RIM_OVERLAP
	var keep := 26.0 + absf(mid.y - _basin.plan.route_z(-mid.x))
	for side: float in [-1.0, 1.0]:
		var along := normal.orthogonal() * side
		var extent := 0.0
		for p in poly:
			extent = maxf(extent, p.dot(along))
		if extent <= keep:
			continue
		var start := lerpf(keep, extent, breadth)
		var taper := minf(0.65, (RIM_OVERLAP + site.inset) / (extent - start))
		poly = _clip(poly, normal + along * taper, rim + start * taper)
	return poly


# The glider, combat raycasts, shadows and both render LODs share the
# interior geometry. Ease the relief away from takeoff and landing edges.
func _emit_top(hub: int, rim: PackedInt32Array) -> void:
	var center := _vertices[hub]
	var origin := Vector2(center.x, center.z)
	_record_shelf(hub, origin, _basin.sheet(center.x, center.z), _basin.badlands_weight(center.x, center.z))
	center.y += _scarp(Vector2(center.x, center.z))
	_vertices[hub] = center
	var radius := 0.0
	var inner_radius := INF
	var footprint := PackedVector2Array()
	for index in rim:
		var lip := _vertices[index + 2]
		# Keep only exposed lips. The outer plates are buried under dunes.
		if _colors[hub].r > 0.72:
			light_rims.append(lip)
		footprint.append(Vector2(lip.x, lip.z))
		inner_radius = minf(inner_radius, center.distance_to(_vertices[index]))
		radius = maxf(radius, center.distance_to(_vertices[index]))
	_footprints.append(footprint)
	var spacing := lerpf(5.5, 10.0, smoothstep(265.0, 520.0, absf(center.z)))
	var steps := ceili(radius / spacing)
	if steps < 3 or rim.size() < 7 or _colors[hub].r < 0.53:
		_lower_wall(hub, rim, rim)
		super._emit_top(hub, rim)
		return
	var strength := minf(1.0, inner_radius / 27.0)
	if _slab.slope != Vector2.ZERO:
		strength *= 0.38
	elif _slab.kind == Plan.Kind.SHARED:
		# Give both approaches a gentler run-up through a junction.
		strength *= 0.72
	var spokes := _top_spokes(center, rim[0], rim[-1], steps)
	var wall := _lower_wall(hub, rim, spokes)
	var first := _vertices.size()
	var start := _indices.size()
	var count := spokes.size() - 1
	# On steep broken plates let each ring follow the notches all the
	# way out. Shortening a long ray stretches a chip across the entire
	# last strip. The planned routes keep their smoother interior rings.
	var scales := PackedFloat32Array()
	if _slab.kind != Plan.Kind.BROKEN:
		scales = _spoke_scales(center, spokes)
	_vertices[hub].y += _relief(center, strength)
	_normals[hub] = Vector3.ZERO
	for ring in range(1, steps):
		var t := float(ring) / steps
		var row := _vertices.size()
		for i in count:
			var edge := _vertices[spokes[i]]
			var point := center.lerp(edge, t if scales.is_empty() else t * scales[i])
			var to_lip := point.distance_to(edge)
			# A submerged corner can be 28 m under the dunes. Sample each
			# ring in place so it can't pull exposed rock below hover range.
			var p := Vector2(point.x, point.z)
			point.y = _bed_height(p, _uplift, _vertices.size()) + _scarp(p)
			point.y += _relief(point, strength) * smoothstep(0.0, 0.36, 1.0 - t)
			_vertex(point, Vector3.ZERO, _colors[hub], Vector2(0.0, -to_lip))
		for i in count:
			var a := row + i
			var b := row + (i + 1) % count
			if ring == 1:
				_triangle(hub, a, b)
			else:
				_triangle(a - count, a, b)
				_triangle(a - count, b, b - count)
	distant_indices.append_array(_indices.slice(start))
	# The last strip meets every chip up close and just the shoulders at distance.
	var outer := _vertices.size() - count
	for i in count:
		var a := outer + i
		var b := outer + (i + 1) % count
		var p := spokes[i]
		var q := spokes[i + 1]
		for j in range(p, q, PROFILE):
			_triangle(a, j, j + PROFILE)
		_triangle(a, q, b)
		_far_strip(a, p, q)
		distant_indices.append_array(PackedInt32Array([a, q + 1, b]))
	_smooth_top(hub, start, first, rim)
	_place_outcrops(hub, rim, inner_radius, wall, start, first)
	if _colors[hub].r > 0.72 and absf(center.z) < 420.0:
		_scatter_scree(outer, spokes)


# Use the last cap strip, not the reference height field. A fan's loose
# flakes lie on that triangle even on a tilted block next to a deep drop.
func _scatter_scree(outer: int, spokes: PackedInt32Array) -> void:
	_scatter.seed = hash(Vector3i(roundi(_slab.p.x), _basin.world_seed + 2417, roundi(_slab.p.y)))
	var count := spokes.size() - 1
	for i in clampi(count / 8, 2, 6):
		var slot := _scatter.randi_range(0, count - 1)
		var a := _vertices[outer + slot]
		var b := _vertices[outer + (slot + 1) % count]
		var corner := spokes[slot + 1]
		if _colors[corner].a < 0.92:
			continue # Keep the wind-polished ramp clear.
		var tip := _vertices[corner]
		var normal := (b - a).cross(tip - a).normalized()
		if absf(normal.y) < 0.86 or tip.distance_squared_to(a) < 3.0:
			continue
		var plane := Basis(Quaternion(Vector3.UP, normal * signf(normal.y)))
		var angle := atan2(a.z - b.z, b.x - a.x)
		var span := _scatter.randf_range(0.46, 1.32)
		var middle := _scatter.randf_range(0.23, 0.72)
		for j in _scatter.randi_range(4, 7):
			var t := clampf(_scatter.randfn(middle, 0.21), 0.0, 1.0)
			var reach := 0.49 if j == 0 else _scatter.randf_range(0.04, 0.87)
			var p := a.lerp(b, t).lerp(tip, reach)
			var w := span if j == 0 else span * _scatter.randf_range(0.07, 0.41)
			var h := minf(0.21, w * _scatter.randf_range(0.18, 0.47))
			var basis := plane * Basis(Vector3.UP, angle + _scatter.randf_range(-0.6, 0.6))
			var size := Vector3(w, h, w * _scatter.randf_range(0.47, 0.88))
			p -= basis.y * h * 0.19
			if j == 0:
				_place(Outcrops.SHINGLE, p, basis, size)
			else:
				rubble.append(Transform3D(basis * Basis.from_scale(size), p))


# The rim follows every chip. Lower down, the rock splits into larger
# blocks. The coarser rim is enough for these deeper breaks. The same
# vertices support collisions and both render distances.
func _lower_wall(hub: int, rim: PackedInt32Array, spokes: PackedInt32Array) -> PackedInt32Array:
	var anchors := PackedInt32Array()
	if _beds == 0:
		return anchors
	var far := 0
	var center := _vertices[hub]
	var stride := _beds * 2 + 1
	for i in rim.size():
		anchors.append(_vertices.size())
		var at := rim[i]
		var lip := _vertices[at + 2]
		var ray := Vector3(center.x - lip.x, 0, center.z - lip.z)
		var radius := ray.length()
		var inward := ray / radius
		var point := Vector2(lip.x, lip.z)
		var along := _uv[at].x
		var normal := _normals[at + 5]
		var color := _colors[at + 5]
		var depth := _uv[at + 5].y
		var cut := _vertices[at + 5].distance_to(lip - Vector3.UP * depth)
		var ribs := _wear.get_noise_2dv(point * 0.37)
		var joint := _joint(point)
		var thickness := 0.88 + 0.34 * color.b + 0.24 * ribs
		var scale := minf(radius * 0.14, 2.35 + 0.032 * _exposure)
		for bed in _beds:
			# A hard bed can project as a bench, disappear into the face or
			# break off entirely. Let vertical clefts persist through the beds.
			var noise := _wear.get_noise_2d(point.x * 0.29 + 15.0 * bed, point.y * 0.29 + 32.0)
			var run := smoothstep(0.04, 0.48, noise) - 0.67 * smoothstep(0.09, 0.52, -noise)
			var offset := clampf(cut - scale * (run + 0.27), 0.12, radius * 0.32)
			depth += (0.86 + 1.66 * (1.0 - absf(noise))) * thickness
			super._vertex(lip + inward * offset - Vector3.UP * depth, normal,
					color, Vector2(along, depth))
			var flute := _wear.get_noise_2d(point.x * 0.44 + 66.0, point.y * 0.44 + 14.7 * bed)
			var loss := 0.56 + 0.92 * joint + 0.75 * ribs + 1.1 * flute
			cut = clampf(0.39 * offset + scale * loss, 0.08, minf(radius * 0.24, 6.5))
			depth += (8.3 + 2.25 * bed + 5.7 * flute) * thickness
			super._vertex(lip + inward * cut - Vector3.UP * depth, normal,
					Color(color.r, 0.35 + 0.08 * joint, color.b), Vector2(along, depth))
		super._vertex(lip + inward * cut - Vector3.UP * WALL_DEPTH, normal,
				color, Vector2(along, WALL_DEPTH))
		if i == 0:
			continue
		var a := anchors[i - 1]
		var b := anchors[i]
		var prev := rim[i - 1]
		# Stitch the fine-grained top to the coarser lower courses.
		for j in range(prev, at, PROFILE):
			_triangle(j + 5, a, j + PROFILE + 5)
		_triangle(at + 5, a, b)
		# The far cap keeps different corners than the lower wall. Advance
		# in perimeter order so every edge on both rings is used exactly once.
		while far + 1 < spokes.size() and spokes[far + 1] <= at:
			distant_indices.append_array(PackedInt32Array([spokes[far] + 5, a, spokes[far + 1] + 5]))
			far += 1
		distant_indices.append_array(PackedInt32Array([spokes[far] + 5, a, b]))
		for j in stride - 1:
			_triangle(a + j, a + j + 1, b + j + 1)
			_triangle(a + j, b + j + 1, b + j)
		# Keep the large columns but drop the intermediate shelves at distance.
		for j in range(0, stride - 1, 2):
			distant_indices.append_array(PackedInt32Array([
				a + j, a + j + 2, b + j + 2, a + j, b + j + 2, b + j]))
	if _colors[hub].r > 0.8:
		if not details.has(Outcrops.ABYSS):
			details[Outcrops.ABYSS] = Outcrops.Abyss.new()
		var abyss: Outcrops.Abyss = details[Outcrops.ABYSS]
		abyss.add_wall(center, _vertices, _uv, anchors, _beds, _basin.world_seed)
	return anchors


# The apron sits on the same uneven triangles that the glider rides. This
# runs on the chunk worker, before the terrain exists in the physics world.
func _plate_height(p: Vector3, start: int) -> float:
	var above := p + Vector3.UP * 24.0
	var below := p - Vector3.UP * 24.0
	for i in range(start, _indices.size(), 3):
		var hit = Geometry3D.segment_intersects_triangle(above, below, _vertices[_indices[i]],
				_vertices[_indices[i + 1]], _vertices[_indices[i + 2]])
		if hit != null:
			return hit.y
	return -INF


func _place_outcrops(hub: int, rim: PackedInt32Array, radius: float, wall: PackedInt32Array,
		top_start: int, first_cap: int) -> void:
	if _colors[hub].r < 0.73:
		return
	_scatter.seed = hash(Vector3i(roundi(_slab.p.x), _basin.world_seed + 973, roundi(_slab.p.y)))
	var center := _vertices[hub]
	var fault := _basin.plan.geology.nearest(_slab.p)
	var clearance := _route_distance(_slab.p)
	var landmark := _basin.plan.outcrop_height(_slab.p)
	if (_slab.kind == Plan.Kind.BROKEN and radius > 5.0 and clearance > 44.0
			and (landmark > 4.0 or _scatter.randf() < (0.76 if _throw > 5.0 else 0.49))):
		# Measure horizontally, even on tilted plates. Test each lip segment
		# so the foot also stays clear of the space between rim samples.
		var room := radius
		for i in range(1, rim.size()):
			var a := _vertices[rim[i - 1]] - center
			var b := _vertices[rim[i]] - center
			var near := Geometry2D.get_closest_point_to_segment(Vector2.ZERO, Vector2(a.x, a.z), Vector2(b.x, b.z))
			room = minf(room, near.length())
		var tall := landmark > 4.0 or _throw > 5.0 or absf(fault.offset(_slab.p)) < 80.0
		# Keep the same scatter draws for placement, rim debris and sandfalls.
		var reverse := tall and _scatter.randf() < 0.5
		var width := minf(room * 0.61, _scatter.randf_range(7.8, 15.5) + 0.20 * landmark)
		var height := width * _scatter.randf_range(0.26, 0.55)
		if tall:
			height = maxf(width * _scatter.randf_range(0.72, 1.37), minf(width * 1.68, landmark))
		var yaw := -fault.strike.angle() + _scatter.randf_range(-0.48, 0.48)
		var size := Vector3(width, height, width * _scatter.randf_range(0.5, 0.79))
		var basis := Basis(Vector3.UP, yaw + (PI if reverse else 0.0)) * Basis.from_scale(size)
		# Shear the base along the plate's bedding plane, including on tilted fragments.
		basis.x.y = _slab.slope.dot(Vector2(basis.x.x, basis.x.z))
		basis.z.y = _slab.slope.dot(Vector2(basis.z.x, basis.z.z))
		if room > 5.0:
			var rocks := _formations()
			var placement := Transform3D(basis, center)
			var teeth := absf(fault.offset(_slab.p)) < 103.0 and room > 9.0 and _scatter.seed % 3 != 0
			if teeth:
				rocks.add_teeth(placement, _scatter.seed, _plate_height.bind(top_start))
			else:
				rocks.add_site(placement, _scatter.seed, tall, _plate_height.bind(top_start))
			LIGHTING.shade_cap(_vertices, _uv, hub, first_cap, placement, teeth)

	# Only look for surviving spans between broken plates. Route gaps,
	# including both dodging lanes and the central detour, must stay open.
	if _slab.kind == Plan.Kind.BROKEN and absf(center.z) < 475.0 and _colors[hub].r > 0.94:
		var bank := PackedInt32Array()
		for i in range(0, rim.size() - 1, 3):
			var edge := _vertices[rim[i]]
			var p := Vector2(edge.x, edge.z)
			if absf(p.y) > 60.0 and _route_distance(p) > 53.0 and _basin.badlands_weight(p.x, p.y) > 0.92:
				bank.append(rim[i])
		if not bank.is_empty():
			_banks.append(bank)

	# Anchor chips and wall shelves on actual rim triangles. Keep outcrops
	# under the lip so they cannot obstruct a jump or catch a glider.
	var count := clampi((rim.size() - 1) / 9, 2, 10)
	var start := _scatter.randi_range(0, rim.size() - 2)
	var cascade := false
	if _ramp:
		_place_span(rim, top_start)
		# Find a real break in one shoulder, clear of the flight line.
		var target := _ramp.lip + _ramp.start.direction_to(_ramp.lip).orthogonal() * 17.0
		var nearest := INF
		var shoulder := -1
		for index in rim:
			var edge := _vertices[index + 2]
			var d := target.distance_squared_to(Vector2(edge.x, edge.z))
			if d < nearest:
				nearest = d
				shoulder = index
		if nearest < 8.0 * 8.0:
			cascade = _sandfall(shoulder)
	for i in count:
		var slot := (start + i * (rim.size() - 1) / count) % (rim.size() - 1)
		var at := rim[slot]
		var ledge := _vertices[at + 2]
		var face := _normals[at + 3]
		var outward := Vector3(face.x, 0.0, face.z).normalized()
		if outward == Vector3.ZERO:
			continue
		var dir := Basis.looking_at(outward)
		var width := _scatter.randf_range(0.48, 1.94)
		var id := Outcrops.VEIN if _scatter.randf() < 0.19 else Outcrops.SHINGLE
		# Both halves of the shingle need a resting surface. A sharp point
		# may support the pivot while the outer fragment hangs in the air.
		var prev := rim[posmod(slot - 1, rim.size() - 1)]
		var next := rim[slot + 1]
		if minf(_normals[at].y, minf(_normals[prev].y, _normals[next].y)) > 0.86:
			var pos := _vertices[at].lerp(_vertices[at + 1], 0.16)
			var height := minf(width * 0.34, 0.39)
			var tilt := Basis(Quaternion(Vector3.UP, _normals[at]))
			_place(id, pos - tilt.y * (height * 0.32), tilt * dir, Vector3(width, height, width * 0.68))
		if not wall.is_empty() and _scatter.randf() < 0.57:
			var bed := wall[slot] + 2 * _scatter.randi_range(0, _beds - 1)
			var lodge := _scatter.randf() < 0.32
			var anchor := _vertices[bed]
			if lodge:
				anchor = anchor.lerp(_vertices[bed + 1], _scatter.randf_range(0.29, 0.92))
			# Slipped sections break away from the same courses as the wall.
			# Keep debris below the lip even where the strata are thin.
			var w := _scatter.randf_range(2.1, 6.8)
			var h := minf((ledge.y - anchor.y) * 0.29, w * (0.67 if lodge else 0.21))
			var reach := w * (1.07 if lodge else 0.65)
			var roll := _scatter.randf_range(-0.35, 0.35) if lodge else _scatter.randf_range(-0.19, 0.19)
			var dip := _scatter.randf_range(-0.58, -0.12)
			var attitude := dir * Basis(Vector3.RIGHT, dip) * Basis(Vector3.BACK, roll)
			var block := Outcrops.WEDGE if lodge else Outcrops.LEDGE
			_place(block, anchor, attitude, Vector3(w, h, reach))
			# Each detached block shares its own wall's light depth.
			if not details.has(Outcrops.RIMS):
				details[Outcrops.RIMS] = {Outcrops.LEDGE: PackedFloat32Array(), Outcrops.WEDGE: PackedFloat32Array()}
			details[Outcrops.RIMS][block].append(ledge.y)
		if cascade or _scatter.randf() > 0.15 or absf(ledge.z) > 420.0:
			continue
		cascade = _sandfall(at)


# The takeoff is still rock. Hang the torn deck from two points on the
# worn rim, below its lower shoulder. Do not consume any scatter draws.
func _place_span(rim: PackedInt32Array, top_start: int) -> void:
	var axis := _ramp.start.direction_to(_ramp.lip)
	var across := Vector2(-axis.y, axis.x)
	var shoes := PackedVector3Array()
	for offset in [-4.15, 4.15]:
		var target := _ramp.lip + across * float(offset)
		var best := 2.5 * 2.5
		var shoe := Vector3.INF
		for i in range(1, rim.size()):
			var a := _vertices[rim[i - 1] + 2]
			var b := _vertices[rim[i] + 2]
			var p := Vector2(a.x, a.z)
			var edge := Vector2(b.x, b.z) - p
			var t := clampf((target - p).dot(edge) / maxf(0.0001, edge.length_squared()), 0.0, 1.0)
			var distance := target.distance_squared_to(p + t * edge)
			if distance < best:
				best = distance
				shoe = a.lerp(b, t)
		if shoe == Vector3.INF:
			return # A torn corner left no foundation for one of the piers.
		shoes.append(shoe)
	var forward := Vector3.UP.cross(shoes[1] - shoes[0]).normalized()
	var anchor := (shoes[0] + shoes[1]) * 0.5
	anchor.y = minf(shoes[0].y, shoes[1].y)
	var id := Outcrops.BROKEN_SPAN if _slab.kind == Plan.Kind.LEAP else Outcrops.FALLEN_SPAN
	_place(id, anchor, Basis.looking_at(forward), Vector3.ONE)
	# Worn tie plates point to the break from the approach. Fit them to
	# the actual riding triangles and bury any high end in uneven ground.
	for shoe in shoes:
		var front := shoe - forward * 2.0
		var back := shoe - forward * 8.0
		var center := front.lerp(back, 0.5)
		# The outer apron is built before the top. Only search those extra
		# faces if the leading end missed the top, never the previous slab.
		var height := _plate_height(front, top_start)
		front.y = height if is_finite(height) else _plate_height(front, _rim_start)
		back.y = _plate_height(back, top_start)
		center.y = _plate_height(center, top_start)
		if not is_finite(center.y) or absf(front.y - center.y) > 1.1 or absf(back.y - center.y) > 1.1:
			continue
		center.y = minf(center.y, (front.y + back.y) * 0.5)
		_place(Outcrops.ANCHOR, center, Basis.looking_at(front - back), Vector3.ONE)


func _sandfall(at: int) -> bool:
	var face := _normals[at + 3]
	var outward := Vector3(face.x, 0, face.z).normalized()
	var chute := _vertices[at + 2] + outward * 0.09
	if outward == Vector3.ZERO or _basin.excavation(chute, _basin.badlands_weight(chute.x, chute.z)) < 170.0:
		return false
	_place(Outcrops.CASCADE, chute + Vector3.UP * 0.16, Basis.looking_at(outward),
			Vector3(_scatter.randf_range(2.4, 5.2), _scatter.randf_range(18.0, 32.0), 1.0))
	return true


func _formations() -> Outcrops.Formations:
	if not details.has(Outcrops.FORMATIONS):
		details[Outcrops.FORMATIONS] = Outcrops.Formations.new(0)
	return details[Outcrops.FORMATIONS]


# Both ends must be present on this worker. Compare the chipped lips
# themselves and keep at most one well-matched pair per chunk.
func _join_banks() -> void:
	var start := Vector3.ZERO
	var end := Vector3.ZERO
	var best := 0.0
	for i in _banks.size():
		for j in i:
			for a in _banks[i]:
				var left := _vertices[a]
				for b in _banks[j]:
					var right := _vertices[b]
					var d2 := left.distance_squared_to(right)
					if d2 < 15.0 * 15.0 or d2 > 31.0 * 31.0:
						continue
					var axis := (right - left) / sqrt(d2)
					var facing := minf(axis.dot(_normals[a + 3]), -axis.dot(_normals[b + 3]))
					if facing < 0.8 or absf(axis.y) > 0.13:
						continue
					var score := facing - absf(axis.y) + 0.003 * sqrt(d2)
					if score <= best:
						continue
					var mid := left.lerp(right, 0.5)
					if _route_distance(Vector2(mid.x, mid.z)) < 52.0:
						continue
					if mid.y < _basin.sheet(mid.x, mid.z) + 0.6:
						continue
					best = score
					start = left
					end = right
	if best <= 0.0:
		return
	# A facing pair can still have a third slab between them. Check the
	# throat of the arch against the actual profiles, including the flanks.
	var across := (end - start).cross(Vector3.UP).normalized()
	for t: float in [0.32, 0.5, 0.68]:
		for x: float in [-3.5, 0.0, 3.5]:
			var p := start.lerp(end, t) + across * x
			for footprint in _footprints:
				if Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), footprint):
					return
	_formations().add_span(start, end)


func _place(id: int, point: Vector3, basis: Basis, size: Vector3) -> void:
	if not details.has(id):
		var batch: Array[Transform3D] = []
		details[id] = batch
	details[id].append(Transform3D(basis * Basis.from_scale(size), point))


# Limit the change in length between adjacent spokes in both directions.
# This keeps the relief rings inside narrow notches without pulling a
# steep ridge through the landing. The last strip still reaches the rim.
func _spoke_scales(center: Vector3, spokes: PackedInt32Array) -> PackedFloat32Array:
	var count := spokes.size() - 1
	var rays := PackedVector2Array()
	for i in count:
		var ray := _vertices[spokes[i]] - center
		rays.append(Vector2(ray.x, ray.z))
	return _limit_reach(rays, 0.8)


func _limit_reach(rays: PackedVector2Array, max_slope: float) -> PackedFloat32Array:
	var count := rays.size()
	var clearance := PackedFloat32Array()
	var directions := PackedVector2Array()
	var start := 0
	for i in count:
		clearance.append(rays[i].length())
		directions.append(rays[i].normalized())
		if clearance[i] < clearance[start]:
			start = i
	var lengths := clearance.duplicate()
	for stride: int in [1, -1]:
		var prev := start
		for j in range(1, count):
			var i := posmod(start + j * stride, count)
			var span := directions[i].distance_to(directions[prev])
			clearance[i] = minf(clearance[i], clearance[prev] * (1.0 + max_slope * span))
			prev = i
	for i in count:
		clearance[i] /= maxf(lengths[i], 0.001)
	return clearance


# Keep adjacent rings on identical rays. Stop thinning the rim at a notch
# if connecting across it would turn a collision triangle upside down.
func _top_spokes(center: Vector3, first: int, last: int, steps: int) -> PackedInt32Array:
	var spokes := PackedInt32Array([first])
	var t := 1.0 - 1.0 / steps
	var anchor := center.lerp(_vertices[first], t)
	for i in range(first + PROFILE, last, PROFILE):
		var edge := _vertices[i]
		var ahead := _vertices[i + PROFILE]
		var projected := (ahead - anchor).cross(edge - anchor).y
		if projected > 0.55 * edge.distance_to(ahead) and edge.distance_squared_to(_vertices[spokes[-1]]) < 25.0:
			continue
		spokes.append(i)
		anchor = center.lerp(edge, t)
	spokes.append(last)
	return spokes


func _smooth_top(hub: int, start: int, first: int, rim: PackedInt32Array) -> void:
	# Area-weighted smooth normals include both rock relief and ramp tilt.
	for k in range(start, _indices.size(), 3):
		var a := _indices[k]
		var b := _indices[k + 1]
		var c := _indices[k + 2]
		shadow_faces.append(_vertices[a])
		shadow_faces.append(_vertices[b])
		shadow_faces.append(_vertices[c])
		var normal := (_vertices[c] - _vertices[a]).cross(_vertices[b] - _vertices[a])
		_normals[a] += normal
		_normals[b] += normal
		_normals[c] += normal
	_normals[hub] = _normals[hub].normalized()
	for i in range(first, _vertices.size()):
		_normals[i] = _normals[i].normalized()
	for i in range(rim[0], rim[-1] + 1, PROFILE):
		_normals[i] = _normals[i].normalized()


func _relief(point: Vector3, strength: float) -> float:
	# Wind-scoured hollows and shorter transverse ribs in the exposed stone.
	var p := Vector2(point.x, point.z)
	var fold := _folds.get_noise_2d(p.x, p.y * 1.35)
	var ribs := _folds.get_noise_2d(p.x * 3.7 + p.y, p.y * 1.7)
	var height := 4.2 * smoothstep(-0.55, 0.63, fold) - 1.16 + ribs * 0.68
	var base := smoothstep(15.0, 35.0, p.distance_to(Field.TOWER_BASE))
	# A depression must stay within the glider's ground tolerance.
	return maxf(-1.0, height) * base * strength


func _outline(site: Vector2, corners: PackedVector2Array, size: float,
		uplift: float, step: float) -> PackedVector3Array:
	# Break the long tips off the raised corners before adding small chips.
	# Keep the original segments and random sequence on both planned paths.
	if _slab.kind == Plan.Kind.BROKEN and _scar > 0.0:
		var cut := PackedVector2Array()
		for i in corners.size():
			var p := corners[i]
			var prev := corners[i - 1]
			var next := corners[(i + 1) % corners.size()]
			var reach := minf(p.distance_to(prev), p.distance_to(next))
			var stress := _rift.get_noise_2dv((site + p) * 2.6)
			var amount := minf(reach * 0.36, p.length() * 0.32) * _scar
			amount *= smoothstep(0.0, 0.56, absf(stress) + 0.14)
			if amount < 2.0:
				cut.append(p)
			else:
				cut.append(p.move_toward(prev, amount * (0.84 + 0.52 * stress)))
				cut.append(p.move_toward(next, amount * (0.84 - 0.52 * stress)))
		corners = cut
	var ring := super._outline(site, corners, size, uplift, step)
	var hub := _crest(site, uplift)
	# Smooth out single-sample reversals before the fan visibility test.
	# Removing a whole run of samples can otherwise turn a notch into
	# one very long diagonal across the plate. Leave jump lips alone.
	if _scar > 0.0:
		var source := ring.duplicate()
		for k in ring.size():
			var p := source[k]
			var average := source[k - 1].lerp(source[(k + 1) % source.size()], 0.5)
			var stress := smoothstep(0.35, 2.1, p.distance_to(average))
			if stress > 0.0:
				var shift := 0.65 * stress * smoothstep(18.0, 40.0, _route_distance(Vector2(p.x, p.z)))
				p = p.lerp(average, shift)
				p.y = _bed_height(Vector2(p.x, p.z), uplift)
				ring[k] = p
	# The cap uses a triangle fan. Where a bend doubles back, keep the
	# nearer lip and recheck the adjacent edge, including the wraparound.
	var i := 0
	while i < ring.size() and ring.size() > 3:
		var a := ring[i - 1] - hub
		var b := ring[i] - hub
		var clearance := minf(4.0, minf(a.length(), b.length()) * 0.2)
		if b.cross(a).y > clearance * (a - b).length():
			i += 1
			continue
		var cut := i if b.length_squared() >= a.length_squared() else posmod(i - 1, ring.size())
		ring.remove_at(cut)
		i = 0 if cut == ring.size() else maxi(0, i - 1)
	# On broken slabs the interior rings follow the outline all the way
	# to the rim. Trim long spikes between nearly parallel rays here so
	# they cannot pull a thin crease through every ring of the cap.
	if _slab.kind == Plan.Kind.BROKEN:
		var rays := PackedVector2Array()
		for p in ring:
			rays.append(Vector2(p.x - hub.x, p.z - hub.z))
		var scales := _limit_reach(rays, 2.0)
		for k in ring.size():
			if scales[k] < 1.0:
				var p := hub.lerp(ring[k], scales[k])
				p.y = _bed_height(Vector2(p.x, p.z), uplift)
				ring[k] = p
	# Follow the bedding on every surviving segment. Keep inserted points
	# on the chord in XZ, so they cannot introduce a new fold or bridge.
	var result := PackedVector3Array()
	for k in ring.size():
		var a := ring[k]
		var b := ring[(k + 1) % ring.size()]
		result.append(a)
		var count := ceili(a.distance_to(b) / (step * 2.2))
		for j in range(1, count):
			var p := a.lerp(b, float(j) / count)
			p.y = _bed_height(Vector2(p.x, p.z), uplift)
			result.append(p)
	return result


# Both walls follow one world-space displacement, even across chunks.
# Stretch the noise along the rock joints, with shorter crosswise breaks.
func _fault_point(p: Vector2, rim := false) -> Vector2:
	var along := _strike.dot(p)
	var across := _strike.cross(p)
	var slip := _rift.get_noise_2d(along * 0.68, across * 1.35)
	var shear := _rift.get_noise_2d(along * 1.35, across * 0.85 + 3681.0)
	var strength := 1.0
	# Keep the lips of planned jumps close to their original takeoff lines.
	if absf(p.y) < 300.0:
		strength = lerpf(0.30, 1.0, smoothstep(14.0, 55.0, _route_distance(p)))
	# Anchor each planned landing. An indentation must not cut through
	# the centre even when the approach turns sharply across a fault.
	if _slab.kind != Plan.Kind.BROKEN:
		strength *= smoothstep(20.0, 38.0, p.distance_to(_slab.p))
	# A secondary fissure can bite into a rim, but tapers out before
	# reaching the centre of its plate or the player's dodge space.
	if rim and strength > 0.32:
		var line := absf(_folds.get_noise_2d(along * 0.32 + 1270.0, across * 1.15))
		var depth := _rift.get_noise_2d(along * 0.56, across * 0.35)
		var branch := maxf(0.0, 1.0 - line * 9.0) * smoothstep(-0.25, 0.26, depth)
		var loss := minf(15.0, p.distance_to(_slab.p) * 0.36) * branch
		# A second, oblique set of joints cuts scallops through long straight
		# faces. Sample in the same fault frame on either side of the gap.
		var fissure := absf(_rift.get_noise_2d(_grain.dot(p) * 2.24, _grain.cross(p) * 0.93))
		var notch := maxf(0.0, 1.0 - fissure * 3.7)
		loss += minf(8.5, p.distance_to(_slab.p) * 0.21) * notch * _scar
		p = p.move_toward(_slab.p, loss * smoothstep(0.32, 0.96, strength))
	return p + (_strike * (slip * 13.0) + _strike.orthogonal() * (shear * 10.5)) * strength


func _crest(point: Vector2, uplift: float) -> Vector3:
	point = _fault_point(point, point != _slab.p)
	return Vector3(point.x, _bed_height(point, uplift), point.y)


func _bed_height(point: Vector2, uplift: float, surface_index := -1) -> float:
	var weight := _basin.badlands_weight(point.x, point.y)
	var bed := _basin.sheet(point.x, point.y)
	if surface_index >= 0:
		_record_shelf(surface_index, point, bed, weight)
	var exposure := smoothstep(0.25, 0.65, weight)
	var height := _basin.crust_height(point.y, bed, weight) + uplift * exposure
	var tilt := _slab.rise + _slab.slope.dot(point - _slab.p)
	height += maxf(0.0, tilt) if _slab.kind == Plan.Kind.BROKEN else tilt
	return height + _throw - 28.0 * (1.0 - exposure)


# UV2 carries the local sand elevation and coverage at the top and shoulder.
# Keep the original geometry, ramp markings and per-plate colour untouched.
func _record_shelf(index: int, point: Vector2, bed: float, weight: float) -> void:
	if weight >= 1.0:
		return
	if _basin.excavation(Vector3(point.x, bed, point.y), weight) > 0.0:
		return
	if _basin.campaign_band:
		bed = _basin.campaign_band.grade(point.x, point.y, bed)
	if index + PROFILE > _shelf.size():
		_shelf.resize(maxi(index + PROFILE, _shelf.size() * 2))
	_shelf[index] = Vector2(bed, weight)


# Sample the same broken bed across the top and the edge. Interpolating
# the chip heights back to the hub would turn each plate into a fan.
func _scarp(p: Vector2) -> float:
	if _scar == 0.0:
		return 0.0
	var stress := _scar * smoothstep(19.0, 54.0, _route_distance(p))
	if stress <= 0.0:
		return 0.0
	var rise := maxf(0.0, _throw + _slab.rise + _slab.slope.dot(p - _slab.p))
	var seam := _wear.get_noise_2d(_grain.dot(p) * 0.23, _grain.cross(p) * 0.09)
	var ledge := smoothstep(-0.31, 0.31, seam) + 0.36 * smoothstep(0.22, 0.62, seam)
	var splinter := _wear.get_noise_2dv(p * 0.26)
	var bite := smoothstep(0.04, 0.63, -splinter) * minf(1.65, 0.1 * rise + 0.33)
	return stress * maxf(-rise, ledge * 1.85 + splinter * 0.68 - bite - minf(rise * 0.18, 2.25))


func _joint(p: Vector2) -> float:
	var vein := _wear.get_noise_2dv(p * 0.51)
	return 1.0 - smoothstep(0.025, 0.22, absf(vein))


func _profile(center: Vector3, crest: Vector3, normal: Vector3, blend: float,
		tone: float, along: float) -> void:
	super._profile(center, crest, normal, blend, tone, along)
	# Recess the wall along rays to the hub. Leave the playable top,
	# shoulder and lip intact so the original gaps stay open.
	var at := _vertices.size() - PROFILE
	var offset_y := _scarp(Vector2(crest.x, crest.z))
	crest.y += offset_y
	var edge := Vector2(_vertices[at].x, _vertices[at].z)
	_vertices[at].y = _bed_height(edge, _uplift, at) + _scarp(edge)
	if at < _shelf.size() and _shelf[at].y > 0.0:
		# Carry that same elevation down the profile. The shader can now
		# judge how far the visible side rises above the surrounding sand.
		for j in range(1, PROFILE):
			_shelf[at + j] = _shelf[at]
	for j in range(1, PROFILE):
		_vertices[at + j].y += offset_y
	var lip := _vertices[at + 2]
	var ray := Vector3(center.x - lip.x, 0, center.z - lip.z)
	var radius := ray.length()
	var inward := ray / radius
	var p := Vector2(lip.x, lip.z)
	var mass := _wear.get_noise_2dv(p * 0.37)
	var breakage := _wear.get_noise_2dv(p * 0.83)
	var thickness := 1.0 + mass * 0.42 + (tone - 0.5) * 0.52
	var scale := minf(radius * 0.12, 0.93 + 0.028 * _exposure)
	var joint := _joint(p)
	var chip := smoothstep(-0.07, 0.47, mass + 0.47 * breakage)
	var cut := scale * maxf(0.04, 0.15 + 0.62 * joint + 0.61 * chip + 0.18 * breakage)
	var notch := 2.1 * thickness + 0.51 * breakage
	var ledge := notch + (1.31 + breakage * 0.76) * thickness
	var setback := maxf(0.08, cut - scale * (0.12 + 0.84 * chip - 0.37 * joint))
	_vertices[at + 3] = lip + inward * cut - Vector3.UP * notch
	_vertices[at + 4] = lip + inward * setback - Vector3.UP * ledge
	_uv[at + 3].y = notch
	_uv[at + 4].y = ledge
	if _beds > 0:
		var foot := ledge + (5.08 - 3.54 * mass + breakage) * thickness
		var base := scale * (1.47 + 1.38 * joint + 1.16 * mass + 0.43 * breakage)
		_vertices[at + 5] = lip + inward * clampf(base, 0.09, minf(radius * 0.22, 5.0)) - Vector3.UP * foot
		_uv[at + 5].y = foot
	else:
		# On low walls a slight taper is enough below the first ledge.
		var taper := radius * (0.16 + 0.23 * joint + 0.14 * mass)
		_vertices[at + 5] = lip + inward * taper - Vector3.UP * WALL_DEPTH
		_uv[at + 5].y = WALL_DEPTH
	if _slab.kind == Plan.Kind.BROKEN or _slab.slope == Vector2.ZERO:
		return
	# Worn downhill bevels at the very end of a launch can bleed off the
	# lift built up on the ramp. Extend the uphill plane to its leading edge.
	var leading := smoothstep(0.2, 0.72, _slab.slope.normalized().dot(Vector2(normal.x, normal.z)))
	var shoulder := at + 1
	var offset := _vertices[shoulder] - crest
	var plane := crest.y + _slab.slope.dot(Vector2(offset.x, offset.z))
	_vertices[shoulder].y = lerpf(_vertices[shoulder].y, plane, leading)
	_vertices[shoulder + 1].y = lerpf(_vertices[shoulder + 1].y, crest.y, leading)


func _vertex(point: Vector3, normal: Vector3, color: Color, uv: Vector2) -> void:
	# Reserve alpha for the wind-polished approach on actual launch slabs.
	if _ramp != null and color.g >= 0.62:
		var offset := Vector2(point.x, point.z) - _ramp.lip
		var axis := _ramp.start.direction_to(_ramp.lip)
		var run := -axis.dot(offset)
		var mark := 1.0 - smoothstep(6.0, 23.0, absf(axis.cross(offset)))
		mark *= smoothstep(-9.0, 3.0, run) * (1.0 - smoothstep(18.0, 53.0, run))
		color.a = 1.0 - mark
	# Apply the inverse transpose of the height shear to the rock normals.
	var slope := _slab.slope
	if slope != Vector2.ZERO:
		normal = (normal - Vector3(slope.x, 0.0, slope.y) * normal.y).normalized()
	super._vertex(point, normal, color, uv)
