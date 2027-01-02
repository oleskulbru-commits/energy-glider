extends "res://scripts/test/badlands_combat_scatter.gd"

## Extend the finished cliff layout, leaving the old scatter sequence intact.
const Mesa := preload("res://scripts/test/badlands_mesa_rocks.gd")
const Beds := preload("res://scripts/test/badlands_cliff_beds.gd")
var _forms: Mesa
var _styles := PackedInt32Array()
var _banks := PackedVector2Array()
var _crests := PackedVector2Array()
var _shelves := PackedVector2Array()


func _init(forms: Mesa) -> void:
	super(forms.footprints.duplicate())
	_forms = forms


func scatter(field: Heights, key: Vector2i, seed_value: int) -> Dictionary:
	# Each tile draws from all fifteen silhouettes without spawning more
	# objects or splitting batches. Don't consume the placement RNG.
	_styles.clear()
	for family: Array in [Mesa.RIMS, Mesa.FACES]:
		var start := posmod(hash(Vector3i(key.x, key.y, seed_value + int(family[0]))), family.size())
		for i in 3:
			var id: int = family[(start + i) % family.size()]
			_footprints[_styles.size()] = _forms.boxes[id]
			_styles.append(id)
	return super.scatter(field, key, seed_value)


func _fit(variant: int, origin: Vector3, facing: Vector2, size: Vector3, factor: float) -> bool:
	# Each wall has its own Blender skirt. Check its actual buried vertices.
	_base_ring = _forms.roots[_styles[variant]]
	return super._fit(variant, origin, facing, size, factor)


func _seat(p: Vector2, id: int, scale: float, yaw: float) -> bool:
	var radius := _forms.loose_radius[id]
	if radius > (18.0 if Rocks.is_large(id) else 7.0) and not _clear(p, radius * scale):
		return false
	return super._seat(p, id, scale, yaw)


func _place_face(p: Vector2, mass: float) -> void:
	super._place_face(p, mass)
	# The contour fitter climbs to the summit. Keep the original low
	# crossings in seed order for smaller ledges close to the glider.
	if _height(p) < 26.0:
		_banks.append(p)


# Rebatch only after the seeded scatter and its footing passes. Each shoulder
# can turn back into the slope independently. Sampling the actual triangles
# keeps the result stable even when the neighbouring chunk isn't resident.
func fit_walls(beds: Beds) -> Dictionary:
	var profiles := {}
	var field := _field as Field
	for id in range(Cliffs.FIRST, Cliffs.FIRST + Cliffs.VARIANTS):
		if not _batches.has(id):
			continue
		var model := _styles[id - Cliffs.FIRST]
		var walls: Array = _batches[id]
		var flags := PackedByteArray()
		for wall: Transform3D in walls:
			var profile := 0
			for side in [-1, 1]:
				var support := 0.0
				for t in [0.52, 0.76, 0.94]:
					var point := wall * Vector3(t * side, 0.0, 0.13)
					support += field.rock_support(Vector2(point.x, point.z))
				var height := (support / 3.0 - wall.origin.y) / wall.basis.y.y
				if height < 0.63:
					profile |= 1 if side < 0 else 2
			flags.append(profile)
			beds.index_wall(wall, profile, _forms.wall_depths[model])
		profiles[id] = { "model": model, "placements": walls, "flags": flags }
	return profiles


func scatter_footings(key: Vector2i, seed_value: int, payload: Dictionary) -> void:
	super.scatter_footings(key, seed_value, payload)
	var bounds := Rect2(Vector2(key) * ChunkBuilder.CHUNK_SIZE, Vector2.ONE * ChunkBuilder.CHUNK_SIZE)
	_rng.seed = hash(Vector3i(key.x, key.y, seed_value + 2843))
	for id in range(Cliffs.FIRST, Cliffs.FIRST + Cliffs.VARIANTS):
		if not _batches.has(id):
			continue
		for cliff: Transform3D in _batches[id]:
			_dress_wall(cliff, bounds, id < Cliffs.FIRST + 3)
	_rng.seed = hash(Vector3i(key.x, key.y, seed_value + 3051))
	var ground := _field.cliff_grids[key]
	var stride := ChunkBuilder.verts_per_side_for_chunk(key.x)
	var colors: PackedColorArray = payload.mesh_arrays[Mesh.ARRAY_COLOR]
	var banks := PackedVector2Array()
	for p in _banks:
		if banks.size() >= 6:
			break
		if not _apart(p, banks, 31.0) or _rng.randf() > 0.48:
			continue
		var dx := Vector2(4, 0)
		var dz := Vector2(0, 4)
		var slope := Vector2(_height(p - dx) - _height(p + dx), _height(p - dz) - _height(p + dz))
		if slope.length_squared() < 24.0:
			continue
		var down := slope.normalized()
		var toe := p
		for j in 8:
			if _height(toe) - _height(toe + down * 3.0) < 1.2:
				break
			toe += down * 3.0
		if not bounds.has_point(toe) or not _apart(toe, banks, 40.0):
			continue
		# The back of each bench disappears into the bank. Reject any site
		# that could put an isolated obstacle on a flat or a jump approach.
		var y := (_field as Field).rock_support(toe)
		if _height(toe - down * 9.0) < y + 5.0 or not _clear(toe, 3.0):
			continue
		var id := Mesa.ROCKSLIDE if _rng.randf() < 0.54 else Mesa.BENCH
		var scale := _rng.randf_range(0.73, 1.24)
		var anchor := toe - down * (4.2 if id == Mesa.BENCH else 3.2) * scale
		if not _plant(id, anchor, y, down, Vector3(1.0, 0.93, 0.87) * scale):
			continue
		banks.append(toe)
		var side := down.orthogonal()
		_drift(colors, stride, toe - bounds.position, side)
		# Widen the deposit as it runs downhill and decrease the fragment
		# size. These small chips go into the existing talus batch.
		for j in 21:
			var t := _rng.randf()
			var at := toe + down * (4.0 + 14.0 * t) + side * _rng.randf_range(-1, 1) * (6.0 + t * 5.0)
			if not bounds.has_point(at) or not _clear(at, 1.0):
				continue
			var chip := _ground_point(ground, stride, bounds.position, at)
			if chip.basis.y.y < 0.72:
				continue
			var r := _rng.randf_range(0.48, 1.34) * (1.0 - 0.74 * t)
			chip.basis *= Basis(Vector3.UP, _rng.randf() * TAU) * Basis.from_scale(
					Vector3(r, minf(0.38, 0.46 * r), 0.61 * r))
			payload.stones.append(chip)
	payload.mesh_arrays[Mesh.ARRAY_COLOR] = colors
	# A detached rock marks a retreating wall. Draw after all other placement
	# decisions so this pass cannot move a cliff, a landing or a route.
	_rng.seed = hash(Vector3i(key.x, key.y, seed_value + 3779))
	if _rng.randf() < 0.65:
		_place_remnant(banks, bounds)


# Frame the way up from outside the mesa. Seed each site by the world
# landmark, so only its owning tile can place it and tile order is irrelevant.
func dress_shoulders(cell: Field.Cell, key: Vector2i, seed_value: int) -> void:
	if not cell:
		return
	var bounds := Rect2(Vector2(key) * ChunkBuilder.CHUNK_SIZE, Vector2.ONE * ChunkBuilder.CHUNK_SIZE)
	var field := _field as Field
	for m in cell.mesas:
		for side in [-1, 1]:
			var out := m.direction.orthogonal() * float(side)
			for site in (3 if m.gap > 0.0 else 2):
				_rng.seed = hash([m.lip, seed_value, side, site])
				var along := -m.foot + _rng.randf_range(28.0, 78.0)
				if site == 1:
					along = -m.cap * _rng.randf_range(0.54, 1.03)
				elif site == 2:
					along = m.gap + _rng.randf_range(43.0, 81.0)
				var group := m.lip + m.direction * along
				# A broken cluster of low shelves with a single taller tooth.
				# Give each member its own stream, including when its neighbour
				# belongs to a different tile or fails the clearance check.
				for j in 3:
					_rng.seed = hash([m.lip, seed_value, side, site, j])
					var scale := _rng.randf_range(0.34, 0.54) * (1.0 if j == 1 else 0.65)
					var id := Mesa.PINNACLES if site == 1 and j == 1 else Mesa.ROCKSLIDE
					var size := Vector3(scale, scale * _rng.randf_range(0.81, 1.24), scale * 0.74)
					var at := group + m.direction * (j - 1) * _rng.randf_range(9.0, 17.0)
					var radius := (12.0 if id == Mesa.ROCKSLIDE else 20.0) * scale
					at += out * (m.half_width + radius + _rng.randf_range(2.0, 15.0))
					if not bounds.has_point(at) or not _apart(at, _centers, radius + 3.0):
						continue
					if _clear(at, radius) and _plant(id, at, field.rock_support(at), -out, size):
						_centers.append(at)


func _place_remnant(banks: PackedVector2Array, bounds: Rect2) -> void:
	for bank in banks:
		var dx := Vector2(8.0, 0.0)
		var dz := Vector2(0.0, 8.0)
		var down := Vector2(_height(bank - dx) - _height(bank + dx),
			_height(bank - dz) - _height(bank + dz)).normalized()
		var at := bank + down * _rng.randf_range(19.0, 31.0) + down.orthogonal() * _rng.randf_range(-14.0, 14.0)
		if not bounds.grow(-19.0).has_point(at) or not _apart(at, _centers, 32.0):
			continue
		var y := (_field as Field).rock_support(at)
		if _height(bank - down * 13.0) - y < 12.0 or absf(y - _height(bank)) > 6.0:
			continue
		var scale := _rng.randf_range(0.43, 0.71)
		var size := Vector3(scale, _rng.randf_range(0.44, 0.90), scale * 0.87)
		if _clear(at, scale * 22.0) and _plant(Mesa.PINNACLES, at, y, down, size):
			return


func _dress_wall(cliff: Transform3D, bounds: Rect2, rim: bool) -> void:
	var crest := cliff.origin.y + cliff.basis.y.y
	if crest < 23.0:
		return
	var down := Vector2(cliff.basis.z.x, cliff.basis.z.z).normalized()
	var center := Vector2(cliff.origin.x, cliff.origin.z)
	# Keep the high, flat skyline. Lower shelves still take the usual dressing.
	if rim and crest > 65.0:
		var cell := (_field as Field).course.cell_at(center)
		if cell != null:
			for scarp in cell.scarps:
				if scarp.on_crown(center):
					rim = false
					break
	if rim and _rng.randf() < 0.46 and _apart(center, _crests, 124.0):
		# Move uphill to the crown, but never put a pinnacle on a broad
		# traversable plateau away from its rim.
		var p := center - down * 9.0
		var y := (_field as Field).rock_support(p)
		if bounds.has_point(p) and y >= crest - 10.0 and y - _height(center + down * 7.0) > 6.0:
			var id := Mesa.SPLIT_RIM if _rng.randf() < 0.57 else Mesa.PINNACLES
			var scale := _rng.randf_range(0.86, 1.36)
			var size := Vector3(scale * _rng.randf_range(0.85, 1.32), scale * _rng.randf_range(0.72, 1.1), scale * 0.85)
			if _plant(id, p, y, down, size):
				_crests.append(p)
				return
	if cliff.basis.y.y < 12.0 or _rng.randf() > 0.35 or not _apart(center, _shelves, 64.0):
		return
	var edge := center + down * cliff.basis.z.length() * 0.33
	if not bounds.has_point(edge):
		return
	var toe := (_field as Field).rock_support(edge)
	var height := minf(crest - toe, 23.0)
	if height < 10.0 or _height(edge - down * 9.0) < toe + 0.54 * height:
		return
	var span := clampf(cliff.basis.x.length() / 17.0, 0.8, 1.5)
	if _plant(Mesa.SHELF, edge, toe, down, Vector3(span, height / 16.0, 1.0)):
		_shelves.append(edge)


static func _apart(p: Vector2, sites: PackedVector2Array, distance: float) -> bool:
	for other in sites:
		if p.distance_squared_to(other) < distance * distance:
			return false
	return true


func _plant(id: int, p: Vector2, y: float, down: Vector2, size: Vector3) -> bool:
	var yaw := atan2(down.x, down.y) + _rng.randf_range(-0.24, 0.24)
	var placement := Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(size), Vector3(p.x, y, p.y))
	return _seat_formation(id, placement, size)


# Reuse sites only after all placement, ramp dressing and debris work has
# finished. Keep the original stone whenever the regional one cannot seat.
func regionalize(key: Vector2i, seed_value: int) -> void:
	var field := _field as Field
	var center := (Vector2(key) + Vector2(0.5, 0.5)) * ChunkBuilder.CHUNK_SIZE
	for slot in Mesa.REGIONAL_SLOTS.size():
		var source: int = Mesa.REGIONAL_SLOTS[slot]
		if not _batches.has(source):
			continue
		# Pick a family per tile to preserve instancing. Leave occasional
		# native outcrops so neighbouring regions share some silhouettes.
		var roll := posmod(hash(Vector3i(key.x, key.y, seed_value + 4617 + slot)), 1000)
		if roll >= 840:
			continue
		var region := field.course.region_at(center, roll / 840.0)
		var id := Mesa.FIRST_REGIONAL + region * Mesa.REGIONAL_SLOTS.size() + slot
		var retain: Array[Transform3D] = []
		for original: Transform3D in _batches[source]:
			var fit := original
			# The Blender variants share the source's plan bounds. A small
			# inset leaves room for quantisation and differing LOD extrema.
			fit.basis.x *= Mesa.REGIONAL_FIT
			fit.basis.z *= Mesa.REGIONAL_FIT
			if not _seat_formation(id, fit, fit.basis.get_scale()):
				retain.append(original)
		if retain.is_empty():
			_batches.erase(source)
		else:
			_batches[source] = retain


func _seat_formation(id: int, placement: Transform3D, size: Vector3) -> bool:
	var box := _forms.boxes[id]
	# Sink every exposed root, including across streaming boundaries. Skip
	# cliffs where seating one side would bury the opposite shoulder.
	var field := _field as Field
	var sink := 0.0
	for vertex in _forms.roots[id]:
		var foot := placement * vertex
		sink = maxf(sink, foot.y + 0.45 - field.rock_support(Vector2(foot.x, foot.z)))
		if sink > box.end.y * size.y * 0.48:
			return false
	placement.origin.y -= sink
	if not _footprint_clear(box, placement, size):
		return false
	_add(id, placement)
	return true
