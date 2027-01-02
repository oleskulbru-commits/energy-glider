extends "res://scripts/test/procedural_fractured_terrain.gd"

const Course := preload("res://scripts/test/fractured_combat_plan.gd")
const CourseRocks := preload("res://scripts/test/fractured_combat_outcrops.gd")
const Shelf := preload("res://scripts/test/fractured_shelf_edge.gd")
# Cover the 3x3 spawn check even at the corner of a tile. Ground enemies
# spawn within 200 m, leaving another 200+ m to finish the collision batches.
const CONTACT_REACH := 424.0
const CONTACT_STEP := 8.0
# Our seven rows leave 728 m of cover even at the end of this buffer.
# The narrower Canyon window has to switch earlier.
const ROW_OVERLAP_M := 40.0
var _distant_contacts: Dictionary[Vector2i, PackedVector3Array] = {}
var _contact_origin := Vector2.INF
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
		var edge := minf(smoothstep(65.0, layout.entry_blend, west),
				1.0 - smoothstep(end - layout.exit_blend, end + 70.0, west))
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
		# Outside the forks, leave one irregular combat shelf per interval.
		# Only the reference F6 course retains its continuous wide spine.
		var bend := 88.0 * _shelf.get_noise_2d(x * 0.56, 813.0)
		var flank := absf(z - bend)
		var wind := _shelf.get_noise_2d(x, z * 1.4)
		var side: float
		if layout.platforms.is_empty():
			var width := maxf(86.0, 115.0 + 82.0 * wind + 36.0 * sin(x * 0.009))
			side = smoothstep(width - 42.0, width + 58.0, flank)
		else:
			var platform := layout.platforms[band.index + int(west >= band.center)]
			side = platform.flank(west, z, wind, bend)
		var crossing := 0.0
		if d < band.radius:
			# Let two separate tongues of sand meet the last landings.
			# Vary the coast away from them, keeping the jump edges intact.
			var fade := 1.0 - smoothstep(band.radius * (634.0 / Course.SHORE_M), band.radius, d)
			var near := minf(absf(z - layout.route_z(west)), absf(z - layout.route_z(west, true)))
			var margin := smoothstep(34.0, 110.0, near)
			side *= lerpf(1.0, margin, fade)
			shore += margin * (40.0 + wind * 90.0)
			crossing = (1.0 - smoothstep(shore - 30.0, shore + 115.0, d)) * fade
		if campaign_band and side > 0.0:
			# Keep the edge of the dry shelf outside the departure shoulders.
			# Forks retain their own takeoffs, chasms and landing geometry.
			var distance := campaign_band.departure_distance(Vector2(x, z))
			side *= smoothstep(Band.Corridors.HALF_WIDTH, 52.0, distance)
		return edge * (0.48 + 0.52 * maxf(side, crossing))

	func excavation(point: Vector3, weight: float) -> float:
		# A column is intact or fully excavated. No traversable crack floors.
		if weight < 0.966:
			return 0.0
		if Vector2(point.x, point.z).distance_squared_to(layout.towers[0]) < 33.0 * 33.0:
			return 0.0
		return CHASM_DEPTH


## The rider, its normal probes and nearby enemies often ask for the same
## uncut ground several times per physics tick. Cache only the procedural
## terms. Grid interpolation and the actual support ray always run live.
class LiveField extends CourseField:
	const CAPACITY := 256
	class Probe:
		var tick := -1
		var x := NAN
		var z: float
		var weight: float
		var height: float
		var lip: float

	var _probes: Array[Probe] = []
	var _last := Probe.new()
	var _wash_tick := -1
	var _wash_dunes: Dictionary[float, float] = {}

	func _init(value: int, run: Course) -> void:
		super(value, run)
		_probes.resize(CAPACITY)
		for i in CAPACITY:
			_probes[i] = Probe.new()

	func _probe(x: float, z: float) -> Probe:
		# Grade, crust and grid blending all ask for the same immutable
		# course weight in succession.
		if _last.x == x and _last.z == z:
			return _last
		# Vector2 can round a double. Use it only for picking a slot,
		# then compare the original coordinates before reusing anything.
		var p := _probes[hash(Vector2(x, z)) & (CAPACITY - 1)]
		if p.x != x or p.z != z:
			p.tick = -1
			p.x = x
			p.z = z
			p.weight = super.badlands_weight(x, z)
		_last = p
		return p

	func badlands_weight(x: float, z: float) -> float:
		return _probe(x, z).weight

	func _approach_dune(x: float, z: float) -> float:
		# The centre of the wash maps several different lateral probes
		# to exactly the same dune coordinate, including both normal taps.
		# Keep the actual z for the plate, geology and crossing profiles.
		var lateral := _wash_z(z)
		if lateral != 0.0:
			return _dunes.sample_height(x, lateral)
		var tick := Engine.get_physics_frames()
		if _wash_tick != tick:
			_wash_dunes.clear()
			_wash_tick = tick
		if not _wash_dunes.has(x):
			_wash_dunes[x] = _dunes.sample_height(x, 0.0)
		return _wash_dunes[x]

	func _ground_probe(x: float, z: float) -> Probe:
		var p := _probe(x, z)
		var tick := Engine.get_physics_frames()
		if p.tick != tick:
			p.height = super.graded_height(x, z)
			p.lip = crust_height(z, p.height, p.weight)
			p.tick = tick
		return p

	func graded_height(x: float, z: float) -> float:
		return _ground_probe(x, z).height

	func lip_height(x: float, z: float) -> float:
		# The procedural lip is exact only where streamed triangles
		# cannot influence the answer.
		if _grid_weight(z) <= 0.0:
			return _ground_probe(x, z).lip
		return super(x, z)

	func uncut_normal(x: float, z: float, epsilon: float) -> Vector3:
		# All four taps have already been checked against the strip and
		# grid boundaries. Use the same central difference as the full path.
		var dx := _ground_probe(x - epsilon, z).lip - _ground_probe(x + epsilon, z).lip
		var dz := _ground_probe(x, z - epsilon).lip - _ground_probe(x, z + epsilon).lip
		return Vector3(dx, 2.0 * epsilon, dz).normalized()

	func culling_lip(x: float, z: float) -> float:
		# Ground enemies snap to this exact position before the next cull.
		# Only the procedural lip is stable. Always read a live grid if it
		# could contribute, even if one was installed since the last snap.
		var p := _probe(x, z)
		if p.tick >= 0 and p.tick == Engine.get_physics_frames() - 1:
			if p.weight <= 0.0 or _grid_weight(z) <= 0.0:
				return p.lip
		return lip_height(x, z)


class CourseSlabs extends Slabs:
	var _debris := RandomNumberGenerator.new()

	func _formations() -> Outcrops.Formations:
		if not details.has(Outcrops.FORMATIONS):
			details[Outcrops.FORMATIONS] = CourseRocks.Weathered.new(0)
		return details[Outcrops.FORMATIONS]


	func _place_outcrops(hub: int, rim: PackedInt32Array, radius: float, wall: PackedInt32Array,
			top_start: int, first_cap: int) -> void:
		super._place_outcrops(hub, rim, radius, wall, top_start, first_cap)
		if _colors[hub].r < 0.82 or absf(_slab.p.y) > 380.0:
			return
		var band := (_basin as CourseField).layout.crossing(-_slab.p.x)
		if _slab.kind != Plan.Kind.BROKEN:
			if _ramp:
				_gates(_ramp, true, rim, top_start)
			for incoming in band.ramps:
				if incoming.target == _slab.p:
					_gates(incoming, false, rim, top_start)
		# A separate stream keeps the sequence for landmarks, ramps and
		# sandfalls intact. Only feed the existing non-colliding batches.
		_debris.seed = hash(Vector3i(roundi(_slab.p.x), _basin.world_seed + 811, roundi(_slab.p.y)))
		var region := band.region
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


	# Follow two parallel rays to the actual cap outline. The opposite slab
	# may be offset or have a deep notch, so never place a free-floating post.
	func _gates(jump: Plan.Ramp, launch: bool, rim: PackedInt32Array, first: int) -> void:
		var heading := jump.slab.p.direction_to(jump.target)
		var facing := Vector3(heading.x, 0.0, heading.y)
		var ray := heading if launch else -heading
		var lane := 8.0 if launch else 10.0
		var pair := PackedVector3Array()
		for side in [-lane, lane]:
			var start := _slab.p + ray.orthogonal() * float(side)
			var near := INF
			for i in range(1, rim.size()):
				var a := _vertices[rim[i - 1]]
				var b := _vertices[rim[i]]
				var hit = Geometry2D.segment_intersects_segment(start, start + ray * 160.0,
						Vector2(a.x, a.z), Vector2(b.x, b.z))
				if hit != null:
					near = minf(near, start.distance_to(hit))
			if not is_finite(near) or near < 6.0:
				return
			# From the ramp the near side of a lower plate disappears
			# below the camera. Frame its runout, well inside the drop.
			var inset := 2.6 if launch else minf(near * 0.83, 38.0)
			var foot := start + ray * (near - inset)
			var point := Vector3(foot.x, _bed_height(foot, _uplift), foot.y)
			point.y = _plate_height(point, first)
			if not is_finite(point.y):
				return
			pair.append(point)
		var id := CourseRocks.Works.LAUNCH if launch else CourseRocks.Works.LANDING
		for point in pair:
			_place(id, point, Basis.looking_at(facing), Vector3.ONE)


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


	func _bed_height(point: Vector2, uplift: float, surface_index := -1) -> float:
		var height := super._bed_height(point, uplift, surface_index)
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


func biome_location(point: Vector3) -> PackedStringArray:
	if not course or course.crossings.is_empty():
		return PackedStringArray()
	return PackedStringArray(["Fractures", Course.REGION_NAMES[course.crossing(-point.x).region]])


func _prewarm_height_cache() -> void:
	course = Course.new(layout_seed(), preview_offsets(), world_stretch)
	plan = course
	_height_sampler = LiveField.new(layout_seed(), course)
	_down.collision_mask = 1
	_cliff_contact.friction = 0.49
	_resident = Rect2i()


func _new_field() -> Heights:
	return CourseField.new(layout_seed(), course)


func _new_plates() -> PlateBuilder:
	return CourseSlabs.new()


func _finish_shelf(payload: Dictionary, width: int, field: FloorField) -> void:
	if payload.details.has("remnant"):
		payload.remnant = payload.details.remnant
	var shelf := Shelf.new()
	shelf.weather(payload.mesh_arrays, width)
	# The western tile owns this wall. It can reconstruct the cut on the
	# other side even if the other worker has not started yet.
	var east := ChunkBuilder.verts_per_side_for_chunk(payload.chunk_key.x + 1)
	if east != width:
		shelf.seal_cuts(payload.mesh_arrays, payload.uncut, width, east, field)


func _plate_details(builder: PlateBuilder) -> Dictionary:
	var payload := super._plate_details(builder)
	if campaign_band:
		var key := Vector2i(builder.plume_bounds.position / CHUNK_SIZE)
		if remnants.tiles.has(key):
			var site := remnants.utilities(key, builder)
			if site:
				payload.remnant = site
	var details: Dictionary = payload.outcrops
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
	return payload


func _has_cliffs(key: Vector2i) -> bool:
	return key.x < 0 and key.x >= floori((course.towers[-1].x - 70.0) / CHUNK_SIZE)


func sample_normal(x: float, z: float, epsilon: float = 1.0) -> Vector3:
	var field := _height_sampler as LiveField
	var radius := absf(epsilon)
	# This course has one contiguous run of cliff columns, independent of Z.
	if field and field._grid_weight(absf(z) + radius) <= 0.0 and x + radius < 0.0 \
			and _has_cliffs(Vector2i(floori((x - radius) / CHUNK_SIZE), 0)):
		return field.uncut_normal(x, z, epsilon)
	return super.sample_normal(x, z, epsilon)


func culling_lip(x: float, z: float) -> float:
	var field := _height_sampler as LiveField
	if field and _has_cliffs(Vector2i(floori(x / CHUNK_SIZE), 0)):
		return field.culling_lip(x, z)
	return lip_height(x, z)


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
				dunes.sync_mountain(ridge.stone)
	return any_visible


# Only the campaign streams a full 7x7 visual window. Far tiles use the
# procedural floor for height queries. Keep the worker's exact contact data
# out of the physics world until it is near enough to matter. Once activated,
# a tile stays solid until retirement, even if the rider doubles back.
func _queue_chunk_collision(chunk: Node3D, payload: Dictionary) -> void:
	var key: Vector2i = payload.chunk_key
	if campaign_band and not _within_reach(key, _contact_origin):
		_distant_contacts[key] = payload.collision_faces
		return
	super(chunk, payload)


static func _within_reach(key: Vector2i, origin: Vector2) -> bool:
	var corner := Vector2(key) * CHUNK_SIZE
	var nearest := origin.clamp(corner, corner + Vector2.ONE * CHUNK_SIZE)
	return origin.distance_squared_to(nearest) <= CONTACT_REACH * CONTACT_REACH


func stream_window(window: Rect2i) -> void:
	var track := _get_track_position()
	if _resident.has_area() and window.has_area() and _resident.position.y != window.position.y:
		var middle := (_resident.get_center().y + 0.5) * CHUNK_SIZE
		if absf(track.z - middle) <= 0.5 * CHUNK_SIZE + ROW_OVERLAP_M:
			window.position.y = _resident.position.y
	var origin := Vector2(track.x, track.z)
	if origin.distance_squared_to(_contact_origin) >= CONTACT_STEP * CONTACT_STEP:
		_contact_origin = origin
		for key: Vector2i in _distant_contacts.keys():
			if window.has_point(key) and _within_reach(key, origin):
				_queue_chunk_collision(_active_chunks[key], {
					"chunk_key": key, "collision_faces": _distant_contacts[key],
				})
				_distant_contacts.erase(key)
	super(window)


func _retire_chunk(key: Vector2i, chunk: Node3D) -> void:
	_distant_contacts.erase(key)
	super(key, chunk)
