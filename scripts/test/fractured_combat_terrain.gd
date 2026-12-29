extends "res://scripts/test/procedural_fractured_terrain.gd"

const Course := preload("res://scripts/test/fractured_combat_plan.gd")
const CourseRocks := preload("res://scripts/test/fractured_combat_outcrops.gd")
var course: Course
var _ranges: Array[Horizon] = []


class CourseField extends Field:
	var layout: Course

	func _init(value: int, run: Course) -> void:
		super(value)
		layout = run
		plan = run

	func badlands_weight(x: float, z: float) -> float:
		var west := -x
		var end := -layout.towers[-1].x
		var edge := minf(smoothstep(65.0, 385.0, west), 1.0 - smoothstep(end - 520.0, end + 70.0, west))
		if edge <= 0.0:
			return 0.0
		for arena in layout.arenas:
			edge *= smoothstep(290.0, 410.0, arena.distance_to(Vector2(x, z)))
		var band := layout.crossing(west)
		var d := absf(west - band.center)
		var arm := band.forks[0 if west < band.center else 1]
		var shore := arm.extent
		if d <= shore - 93.0:
			return edge
		var wind := _shelf.get_noise_2d(x, z * 1.4)
		# Between crossings a continuous spine widens into a combat area.
		# Broken ground still runs along both sides, even between towers.
		var bend := 88.0 * _shelf.get_noise_2d(x * 0.56, 813.0)
		var width := maxf(86.0, 115.0 + 82.0 * wind + 36.0 * sin(x * 0.009))
		var flank := absf(z - bend)
		var side := smoothstep(width - 42.0, width + 58.0, flank)
		var crossing := 0.0
		if d < 740.0:
			# Let two separate tongues of sand meet the last landings.
			# Vary the coast away from them, keeping the jump edges intact.
			var fade := 1.0 - smoothstep(634.0, 740.0, d)
			var near := minf(absf(z - layout.route_z(west)), absf(z - layout.route_z(west, true)))
			var margin := smoothstep(34.0, 110.0, near)
			side *= lerpf(1.0, margin, fade)
			shore += margin * (40.0 + wind * 90.0)
			crossing = (1.0 - smoothstep(shore - 30.0, shore + 115.0, d)) * fade
		return edge * (0.48 + 0.52 * maxf(side, crossing))

	func excavation(point: Vector3, weight: float) -> float:
		# A column is intact or fully excavated. No traversable crack floors.
		if weight < 0.966:
			return 0.0
		if Vector2(point.x, point.z).distance_squared_to(layout.towers[0]) < 33.0 * 33.0:
			return 0.0
		return CHASM_DEPTH


class CourseSlabs extends Slabs:
	var _debris := RandomNumberGenerator.new()

	func _formations() -> Outcrops.Formations:
		if not details.has(Outcrops.FORMATIONS):
			details[Outcrops.FORMATIONS] = CourseRocks.Weathered.new(0)
		return details[Outcrops.FORMATIONS]


	func _place_outcrops(hub: int, rim: PackedInt32Array, radius: float, wall: PackedInt32Array, top_start: int) -> void:
		super._place_outcrops(hub, rim, radius, wall, top_start)
		if _colors[hub].r < 0.82 or absf(_slab.p.y) > 380.0:
			return
		# A separate stream keeps the sequence for landmarks, ramps and
		# sandfalls intact. Only feed the existing non-colliding batches.
		_debris.seed = hash(Vector3i(roundi(_slab.p.x), _basin.world_seed + 811, roundi(_slab.p.y)))
		var region := (_basin as CourseField).layout.crossing(-_slab.p.x).region
		var patches := clampi(roundi(radius * 0.88), 6, 36)
		var triangles := (_indices.size() - top_start) / 3
		for i in patches:
			var at := top_start + 3 * _debris.randi_range(0, triangles - 1)
			var a := _indices[at]
			var b := _indices[at + 1]
			var c := _indices[at + 2]
			# Omit the outer strip and every triangle touched by a jump guide.
			if maxf(_uv[a].y, maxf(_uv[b].y, _uv[c].y)) > -2.5:
				continue
			if minf(_colors[a].a, minf(_colors[b].a, _colors[c].a)) < 0.99:
				continue
			_scatter_patch(_vertices[a], _vertices[b], _vertices[c], region)


	func _scatter_patch(a: Vector3, b: Vector3, c: Vector3, region: Course.Region) -> void:
		var normal := (b - a).cross(c - a)
		if absf(normal.y) < 2.0:
			return
		normal = normal.normalized() * signf(normal.y)
		if normal.y < 0.9:
			return
		var plane := Basis(Quaternion(Vector3.UP, normal))
		var yaw := -_grain.angle() + _debris.randf_range(-0.28, 0.28)
		var span := _debris.randf_range(0.68, 1.42)
		if region == Course.Region.CONTINENTAL:
			span *= 1.36
		elif region == Course.Region.SHATTERED:
			span *= 0.76
		# Broken sheets follow the strike. Smaller stones fan out on the
		# same triangle, even when the surrounding plate is tilted.
		var center := a.lerp(b, _debris.randf_range(0.23, 0.77)).lerp(c, _debris.randf_range(0.18, 0.61))
		for j in _debris.randi_range(3, 6):
			var width := span if j == 0 else span * _debris.randf_range(0.10, 0.42)
			var height := minf(0.19, width * (0.18 if j == 0 else _debris.randf_range(0.33, 0.71)))
			var size := Vector3(width, height, width * _debris.randf_range(0.4, 0.83))
			var basis := plane * Basis(Vector3.UP, yaw)
			var p := center - normal * height * 0.18
			if j == 0:
				_place(Outcrops.SHINGLE, p, basis, size)
			else:
				var edge := a.lerp(b, _debris.randf()).lerp(c, _debris.randf())
				p += (edge - center) * _debris.randf_range(0.31, 0.98)
				basis *= Basis(Vector3.UP, _debris.randf_range(-1.35, 1.35))
				rubble.append(Transform3D(basis * Basis.from_scale(size), p))


	func _bed_height(point: Vector2, uplift: float) -> float:
		var height := super._bed_height(point, uplift)
		# The last plate overlaps the solid sand. Bury the adjacent
		# chipped rims along the two run-outs so the board's nose can't
		# catch a vertical step. Leave the jump side of the slab intact.
		var band := (_basin as CourseField).layout.crossing(-point.x)
		var delta := -point.x - band.center
		var beyond := absf(delta) - band.forks[0 if delta < 0.0 else 1].extent
		if beyond <= -5.0 or absf(point.y) > 310.0:
			return height
		var shoulder := smoothstep(-5.0, 14.0, beyond) * (1.0 - smoothstep(23.0, 55.0, _route_distance(point)))
		var buried := _basin.sheet(point.x, point.y) - 3.0
		return lerpf(height, minf(height, buried), shoulder)


	func _build_piece(site: Plan.Site, corners: PackedVector2Array, blend: float) -> void:
		if site.kind == Plan.Kind.BROKEN and blend > 0.96:
			var run := (_basin as CourseField).layout
			var band := run.crossing(-site.p.x)
			var p := site.p
			# Leave real voids in the side plates. The final split opens
			# between the two arms of a fork and rejoins beyond its crest.
			var phase := float(_basin.world_seed % 53)
			var rift := 332.0 + sin(p.x * 0.011 + phase) * 53.0
			if band.region == Course.Region.CONTINENTAL:
				var fork := 84.0 * smoothstep(-0.25, 0.85, sin(p.x * 0.007))
				if absf(absf(absf(p.y) - rift) - fork) < 20.0 and _route_distance(p) > 76.0:
					return
			elif band.region == Course.Region.SHATTERED:
				var a := run.route_z(-p.x)
				var b := run.route_z(-p.x, true)
				if absf(a - b) > 176.0 and absf(p.y - (a + b) * 0.5) < absf(a - b) * 0.23:
					return
				if absf(absf(p.y) - rift) < 53.0 and _route_distance(p) > 85.0:
					return
		super._build_piece(site, corners, blend)


func _prewarm_height_cache() -> void:
	course = Course.new(layout_seed(), preview_offsets(), world_stretch)
	plan = course
	_height_sampler = _new_field()
	_down.collision_mask = 1
	_cliff_contact.friction = 0.49
	_resident = Rect2i()


func _new_field() -> Heights:
	return CourseField.new(layout_seed(), course)


func _new_plates() -> PlateBuilder:
	return CourseSlabs.new()


func _plate_details(builder: PlateBuilder) -> Dictionary:
	var details := super._plate_details(builder)
	if details.has(Slabs.Outcrops.FORMATIONS):
		# A small batch of isolated teeth can have as many indices in a
		# distant silhouette as in the main surface. Godot rejects that LOD.
		var rocks: Slabs.Outcrops.Formations = details[Slabs.Outcrops.FORMATIONS]
		var count := rocks._indices.size()
		for error in rocks._levels.keys():
			var indices: PackedInt32Array = rocks._levels[error]
			if indices.size() >= count or indices.is_empty():
				rocks._levels.erase(error)
			else:
				count = indices.size()
	return details


func _has_cliffs(key: Vector2i) -> bool:
	return key.x < 0 and key.x >= floori((course.towers[-1].x - 70.0) / CHUNK_SIZE)


func _cliff_window() -> Rect2i:
	# Keep a warm row in front of the board. Late checkpoints should never
	# need to construct or retain all the kilometres behind the rider.
	var center := _world_to_chunk(_get_track_position())
	return Rect2i(center - Vector2i(4, 3), Vector2i(7, 7))


func _range_count() -> int:
	return ceili(world_stretch.length_m / 4100.0) + 1 if world_stretch else 4


func _range_seed(index: int) -> int:
	return world_seed if index == 0 else layout_seed() + index * 37


func prepare_ranges() -> void:
	for i in _range_count():
		var value := _range_seed(i)
		_prepared_ranges[value] = Horizon.prepare_skyline(value)


func _request_initial_chunks() -> void:
	_outcrops = CourseRocks.new()
	super._request_initial_chunks()
	_stone = (_outcrops as CourseRocks).gravel()
	_surface.set_shader_parameter("weathered_beds", true)
	_ranges.append(_horizon)
	for i in range(1, _range_count()):
		var ridge := _make_horizon(_range_seed(i))
		ridge.position.x = -4100.0 * i
		add_child(ridge)
		_ranges.append(ridge)
	for ridge in _ranges:
		ridge.stone.shader = preload("res://shaders/test/fractured_combat_horizon.gdshader")
		for channel: String in ["weathering", "cliff_color", "cliff_surface"]:
			ridge.stone.set_shader_parameter(channel, _surface.get_shader_parameter(channel))


func set_haze(color: Color, density: float) -> void:
	super.set_haze(color, density)
	for ridge in _ranges:
		ridge.stone.set_shader_parameter("atmosphere", _horizon.stone.get_shader_parameter("atmosphere"))


func _update_streaming() -> void:
	super._update_streaming()
	update_ranges(_get_track_position(), _distant_dunes)


func update_ranges(track: Vector3, dunes: DistantDunes) -> bool:
	# Anchor each range at a fixed longitude for the entire journey.
	var any_visible := false
	for i in _ranges.size():
		var ridge := _ranges[i]
		ridge.position = Vector3(-4100.0 * i, 0.0, track.z - clampf(track.z, -300.0, 300.0))
		ridge.visible = not surveying and ridge.in_view(track.x)
		if ridge.visible:
			any_visible = true
			if dunes:
				ridge.sync_sky(dunes)
	return any_visible
