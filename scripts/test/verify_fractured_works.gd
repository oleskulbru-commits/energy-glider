extends SceneTree

## godot --headless --script res://scripts/test/verify_fractured_works.gd
const Terrain := preload("res://scripts/test/fractured_combat_terrain.gd")
const Works := Terrain.CourseRocks.Works
var failed := false


class TestCut extends Terrain.FloorField:
	var holes: Vector2

	func excavation(point: Vector3, _weight: float) -> float:
		if is_equal_approx(point.z, holes.x) or is_equal_approx(point.z, holes.y):
			return CHASM_DEPTH
		return 0.0


func _initialize() -> void:
	for width in [ChunkBuilder.RENDER_VERTS_NEAR, ChunkBuilder.RENDER_VERTS_MID, ChunkBuilder.RENDER_VERTS_FAR]:
		_check_edges(width)
	LevelRun.ensure(7241)
	_check_cut_seam(-20)
	_check_cut_seam(-35)
	var offsets := LevelRun.tower_x_offsets_from_origin().slice(0, 8)
	for value in Terrain.Plan.TEST_SEEDS:
		_check_gates(value, offsets)
	quit(1 if failed else 0)


func _check(ok: bool, message: String) -> void:
	if not ok and not failed:
		push_error(message)
		failed = true


func _check_cut_seam(boundary: int) -> void:
	# One cut sampled only by the western grid, one only by the eastern.
	# Each leaves a triangular opening one grid step wide on either side.
	var field := TestCut.new(7241)
	var tile := ChunkBuilder.build(field, boundary - 1, 0)
	var width: int = tile.verts_per_side
	var east := ChunkBuilder.verts_per_side_for_chunk(boundary)
	var steps := Vector2(ChunkBuilder.CHUNK_SIZE / (width - 1), ChunkBuilder.CHUNK_SIZE / (east - 1))
	field.holes = Vector2(8, 16) + steps
	var arrays: Array = tile.mesh_arrays
	var uncut: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	colors.fill(Color(1, 0, 0))
	for i in uncut.size():
		var drop := field.excavation(uncut[i], 1.0)
		arrays[Mesh.ARRAY_VERTEX][i].y -= drop
		colors[i].b = drop / field.CHASM_DEPTH
	var original: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	var first: int = arrays[Mesh.ARRAY_INDEX].size()
	Terrain.Shelf.new().seal_cuts(arrays, uncut, width, east, field)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	_check(points.slice(0, original.size()) == original, "Moved the original fissure lip or bed")
	var area := Vector2.ZERO
	for i in range(first, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		var face := (c - a).cross(b - a)
		_check(absf(face.x) > 0.0 and face.y == 0.0 and face.z == 0.0, "Fissure seal bridged the cut")
		_check(face.normalized().is_equal_approx(arrays[Mesh.ARRAY_NORMAL][indices[i]]), "Inverted fissure wall")
		area[0 if face.x < 0 else 1] += 0.5 * absf(face.x)
	_check(area.is_equal_approx(steps * field.CHASM_DEPTH), "Missing or overlapping fissure walls at %d" % boundary)


func _check_edges(width: int) -> void:
	# Force tight corners, one-cell islands and cuts on all four tile seams.
	var points := PackedVector3Array()
	var uv := PackedVector2Array()
	var normals := PackedVector3Array()
	var color := PackedColorArray()
	for z in width:
		for x in width:
			var p := Vector2(x, z) * ChunkBuilder.CHUNK_SIZE / (width - 1)
			var cut := float(hash(Vector2i(x, z)) % 5 < 2)
			points.append(Vector3(p.x, -Terrain.FloorField.CHASM_DEPTH * cut, p.y))
			uv.append(p)
			normals.append(Vector3.UP)
			color.append(Color(0.96, 0.0, cut))
	var original := points.duplicate()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = color
	arrays[Mesh.ARRAY_INDEX] = ChunkBuilder._build_indices(width)
	Terrain.Shelf.new().weather(arrays, width)
	points = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	_check(points.size() > original.size(), "No chipped edges")
	for i in original.size():
		if original[i].y < 0.0 or i % width in [0, width - 1] or i < width or i >= width * (width - 1):
			_check(points[i] == original[i], "Moved a seam or the floor")
		_check(points[i].distance_to(original[i]) < 1.0, "Rim too far from collision")
	# Interior edges cancel in pairs. Only the four exterior sides stay open.
	var edges := {}
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		_check((c - a).cross(b - a).y > 0.0, "Reversed or degenerate shelf triangle")
		for j in 3:
			var u := indices[i + j]
			var v := indices[i + (j + 1) % 3]
			var key := Vector2i(mini(u, v), maxi(u, v))
			edges[key] = edges.get(key, 0) + (1 if v > u else -1)
	var boundary := 0
	for key in edges:
		if edges[key] != 0:
			boundary += 1
	_check(boundary == 4 * (width - 1), "Split edge does not match its neighbour")
	print("Grid ", width, " triangles ", indices.size() / 3, " boundary edges ", boundary)


func _check_gates(value: int, offsets: Array[float]) -> void:
	var plan := Terrain.Course.new(value, offsets)
	var field := Terrain.CourseField.new(value, plan)
	var owners := {}
	for jump in plan.ramps:
		owners[jump.slab.p] = true
		owners[jump.target] = true
	var counts := {Works.LAUNCH: 0, Works.LANDING: 0}
	for p: Vector2 in owners:
		var slab := Terrain.CourseSlabs.new()
		slab._configure(field)
		var sites := slab._neighbours(Rect2(p - Vector2(128, 128), Vector2(256, 256)))
		for site in sites:
			if site.p != p:
				continue
			var fragments: Array[PackedVector2Array] = []
			var corners := slab._cell(site, sites, fragments)
			slab._build_piece(site, corners, field.badlands_weight(p.x, p.y))
			for id in counts:
				var posts: Array = slab.details.get(id, [])
				_check(posts.size() % 2 == 0, "Unpaired jump gauge")
				for pose: Transform3D in posts:
					# An undercut can be the first triangle stored below the
					# probe. Measure against the uppermost hit on this slab.
					var foot := pose.origin
					var top := -INF
					var mesh := slab._vertices
					var indices := slab._indices
					for i in range(0, indices.size(), 3):
						var hit = Geometry3D.segment_intersects_triangle(foot + Vector3.UP * 8.0,
								foot - Vector3.UP * 18.0, mesh[indices[i]], mesh[indices[i + 1]], mesh[indices[i + 2]])
						if hit != null:
							top = maxf(top, hit.y)
					_check(absf(top - foot.y) < 0.025, "Gauge off the surface at %s" % foot)
				counts[id] += posts.size() / 2
	_check(counts[Works.LAUNCH] == plan.ramps.size() and counts[Works.LANDING] == plan.ramps.size(),
			"Unmarked jump in seed %d" % value)
	print("Seed ", value, " launches ", counts[Works.LAUNCH], " landings ", counts[Works.LANDING])
