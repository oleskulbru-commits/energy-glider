extends RefCounted

## Bake the shape of the sand on the worker. Every render density contains
## this same 8 m lattice. Signed slopes keep the bake independent of the sun.
const Band := preload("res://scripts/terrain/campaign_band.gd")
const SIDE := ChunkBuilder.COLLISION_VERTS_PER_SIDE
const STEP := ChunkBuilder.CHUNK_SIZE / (SIDE - 1)
const REACH := 3
const PITCH := SIDE + REACH * 2
const META := &"dune_light"

var _probes := PackedColorArray()
var crossing_x := 0.0


func bake(render: Dictionary, sampler: DuneHeight, profile: Band.DuneProfile = null, start_m := 0.0) -> void:
	var points: PackedVector3Array = render.mesh_arrays[Mesh.ARRAY_VERTEX]
	var width: int = render.verts_per_side
	var stride := (width - 1) / (SIDE - 1)
	var heights := PackedFloat32Array()
	heights.resize(PITCH * PITCH)
	# Only sample beyond the mesh for the border. The two sides of a join
	# see the same neighbouring slopes, even across a change in vertex count.
	for row in range(-REACH, SIDE + REACH):
		var start := (row + REACH) * PITCH + REACH
		for col in range(-REACH, SIDE + REACH):
			if row >= 0 and row < SIDE and col >= 0 and col < SIDE:
				heights[start + col] = points[(row * width + col) * stride].y
			elif (row >= 0 and row < SIDE) or (col >= 0 and col < SIDE):
				heights[start + col] = sampler.sample_height(points[0].x + col * STEP, points[0].z + row * STEP)

	_probes.resize(SIDE * SIDE)
	for col in SIDE:
		var ochre := profile.ochre(-points[col * stride].x - start_m) if profile else 0.48
		for row in SIDE:
			var i := (row + REACH) * PITCH + col + REACH
			var east := heights[i + 1]
			var west := heights[i - 1]
			var north := heights[i - PITCH]
			var south := heights[i + PITCH]
			var normal := Vector3(west - east, STEP * 2.0, north - south).normalized()
			# A plane, even a steep one, has zero curvature. Compare both
			# rims at 8 and 24 metres so narrow lips and wide bowls register.
			var near := (east + west + north + south - 4.0 * heights[i]) / (4.0 * STEP)
			var far := (heights[i - REACH] + heights[i + REACH] + heights[i - PITCH * REACH]
					+ heights[i + PITCH * REACH] - 4.0 * heights[i]) / (4.0 * STEP * REACH)
			var bowl := clampf(0.5 + near * 2.0 + far * 3.0, 0.0, 1.0)
			_probes[row * SIDE + col] = Color(0.5 + normal.x * 0.5, 0.5 + normal.z * 0.5, bowl, ochre)
	render.mesh_arrays[Mesh.ARRAY_CUSTOM0] = _vertex_bytes(width, stride)


# Expand on the worker, keeping just four unsigned bytes per render vertex.
# The small lattice stays with the chunk for moving receivers and shale.
func _vertex_bytes(width: int, stride: int) -> PackedByteArray:
	var rows := PackedColorArray()
	rows.resize(width * SIDE)
	for row in SIDE:
		for col in width:
			var left := mini(col / stride, SIDE - 2)
			var i := row * SIDE + left
			var u := (col - left * stride) / float(stride)
			rows[row * width + col] = _probes[i].lerp(_probes[i + 1], u)
	var packed := PackedInt32Array()
	packed.resize(width * width)
	for row in width:
		var lower := mini(row / stride, SIDE - 2)
		var v := (row - lower * stride) / float(stride)
		for col in width:
			var i := lower * width + col
			packed[row * width + col] = rows[i].lerp(rows[i + width], v).to_abgr32()
	return packed.to_byte_array()


func sample(local: Vector2) -> Color:
	var p := (local / STEP).clamp(Vector2.ZERO, Vector2.ONE * (SIDE - 1))
	var col := mini(floori(p.x), SIDE - 2)
	var row := mini(floori(p.y), SIDE - 2)
	var i := row * SIDE + col
	var a := _probes[i].lerp(_probes[i + 1], p.x - col)
	var b := _probes[i + SIDE].lerp(_probes[i + SIDE + 1], p.x - col)
	return a.lerp(b, p.y - row)
