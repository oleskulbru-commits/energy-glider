extends RefCounted

## Match the course triangles, including when a ruin crosses a chunk boundary.
## Never read another worker's buffers. Sample just the missing lattice points.
const SIZE := ChunkBuilder.CHUNK_SIZE

class Tile:
	var width: int
	var vertices: PackedVector3Array
	var normals: PackedVector3Array
	var colors: PackedColorArray
	var light: PackedByteArray

	var pending: PackedByteArray
	var corner: Vector2
	var stitch := -1

	func _init(key: Vector2i, arrays: Array, fixed_width := 0) -> void:
		# Badlands append ledges after the lattice, so the vertex count
		# alone cannot tell us the row stride.
		width = fixed_width if fixed_width else ChunkBuilder.verts_per_side_for_chunk(key.x)
		if arrays.is_empty():
			corner = Vector2(key) * SIZE
			if not fixed_width:
				stitch = ChunkBuilder.stitch_column(key.x)
			vertices.resize(width * width)
			pending.resize(vertices.size())
			pending.fill(1)
			return
		vertices = arrays[Mesh.ARRAY_VERTEX]
		normals = arrays[Mesh.ARRAY_NORMAL]
		colors = arrays[Mesh.ARRAY_COLOR]
		if arrays[Mesh.ARRAY_CUSTOM0] != null:
			light = arrays[Mesh.ARRAY_CUSTOM0]

	func sample(i: int, source: Callable) -> void:
		if not pending[i]:
			return
		var col := i % width
		var row := i / width
		var p := corner + Vector2(col, row) * (SIZE / (width - 1))
		var y: float
		if col == stitch:
			# ChunkBuilder.prepare_ground joins different densities at 8 m anchors.
			var step := ChunkBuilder.SHARED_STEP
			var z := floorf(p.y / step) * step
			y = lerpf(source.call(p.x, z), source.call(p.x, z + step), (p.y - z) / step)
		else:
			y = source.call(p.x, p.y)
		vertices[i] = Vector3(p.x, y, p.y)
		pending[i] = 0

	func probe(i: int) -> Color:
		i *= 4
		return Color8(light[i], light[i + 1], light[i + 2], light[i + 3])

var source: Callable
var fixed_width := 0
var frame := Transform3D.IDENTITY
var tiles: Dictionary[Vector2i, Tile] = {}
var _rng := RandomNumberGenerator.new()
# All overlapping banks at a site share a sparse, metre-scale surface.
# Keep it in local coordinates so shore orientation cannot rotate the wind
# profiles away from the structures that cast them.
const STEP := 0.86
var _relief: Dictionary[Vector2i, float] = {}
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _indices := PackedInt32Array()
var _banks := PackedColorArray()
var _probes := PackedByteArray()


func height(x: float, z: float, paint := false) -> float:
	var p := frame * Vector3(x, 0.0, z)
	var pos := Vector2(p.x, p.z)
	var key := Vector2i((pos / SIZE).floor())
	if not tiles.has(key):
		assert(source.is_valid(), "Missing ground snapshot at %s" % key)
		tiles[key] = Tile.new(key, [], fixed_width)
	var tile := tiles[key]
	var uv := (pos - Vector2(key) * SIZE) * ((tile.width - 1) / SIZE)
	var grid := Vector2i(uv).min(Vector2i.ONE * (tile.width - 2))
	var f := uv - Vector2(grid)
	var i := grid.x + grid.y * tile.width
	var stride := 1
	if f.x + f.y > 1.0:
		i += tile.width + 1
		stride = -1
		f = Vector2.ONE - f
	var j := i + stride
	var k := i + stride * tile.width
	if not tile.pending.is_empty():
		tile.sample(i, source)
		tile.sample(j, source)
		tile.sample(k, source)
	var rest := 1.0 - f.x - f.y
	if paint:
		# Match the slope's lighting at the seam, even on a steep dune.
		# Ground normals are in tile space, the bank rotates with the site.
		var normal: Vector3
		if tile.normals.is_empty():
			# Only the open Canyon wash has drifts spanning campaign tiles.
			normal = (tile.vertices[k] - tile.vertices[i]).cross(tile.vertices[j] - tile.vertices[i]).normalized()
			_banks.append(Color.RED)
		else:
			normal = tile.normals[i] * rest + tile.normals[j] * f.x + tile.normals[k] * f.y
			_banks.append(tile.colors[i] * rest + tile.colors[j] * f.x + tile.colors[k] * f.y)
		_normals.append(normal * frame.basis)
		var probe := Color(0.5, 0.5, 0.5, 0.5)
		if not tile.light.is_empty():
			probe = tile.probe(i) * rest + tile.probe(j) * f.x + tile.probe(k) * f.y
		_probes.append_array([probe.r8, probe.g8, probe.b8, probe.a8])
	return rest * tile.vertices[i].y + f.x * tile.vertices[j].y + f.y * tile.vertices[k].y - p.y


func bank(center: Vector3, downwind: Vector3, length: float, width: float, peak: float) -> void:
	var wind := Vector2(downwind.x,downwind.z).normalized()
	var side := Vector2(wind.y,-wind.x)
	var phase := _rng.randf_range(0.0, TAU)
	var origin := Vector2(center.x,center.z)
	var extent := (wind.abs()*length*0.65 + side.abs()*width*0.74)
	var low := Vector2i(((origin-extent)/STEP).floor())
	var high := Vector2i(((origin+extent)/STEP).ceil())
	for z in range(low.y, high.y+1):
		for x in range(low.x, high.x+1):
			var d := Vector2(x,z)*STEP - origin
			var t := d.dot(wind)/length
			t /= 0.64 if t > 0.0 else 0.36
			if absf(t) >= 1.0:
				continue
			var bend := 0.13*sin(4.1*t+phase)*t
			var s := (d.dot(side)/width-bend)/(0.51+0.075*sin(t*7.0+phase))
			if absf(s) >= 1.0:
				continue
			var weight := (1.0-t*t)*(1.0-s*s)
			var rise := peak*weight*weight*(0.94+0.06*cos(6.0*s+5.0*t+phase))
			if rise <= 0.014:
				continue
			var key := Vector2i(x,z)
			# Blend the crests once, avoiding intersecting sheets of sand.
			var other: float = _relief.get(key,0.0)
			var k := minf(0.3, minf(other,rise))
			_relief[key] = maxf(other,rise)+0.25*k*smoothstep(0.0,k+0.001,k-absf(other-rise))


func _sample(key: Vector2i, ids: Dictionary[Vector2i,int]) -> int:
	if ids.has(key):
		return ids[key]
	var index := _points.size()
	ids[key] = index
	var p := Vector2(key)*STEP
	var rise: float = _relief.get(key,0.0)
	var y := height(p.x,p.y,true)
	_points.append(Vector3(p.x,y+rise-0.047,p.y))
	var dx: float = _relief.get(key+Vector2i.RIGHT,0.0) - _relief.get(key+Vector2i.LEFT,0.0)
	var dz: float = _relief.get(key+Vector2i.DOWN,0.0) - _relief.get(key+Vector2i.UP,0.0)
	var gradient := Vector3(dx,0,dz)*smoothstep(0.03,0.21,rise)/(2.0*STEP)
	var n := _normals[index]
	_normals[index] = (n-gradient*n.y).normalized()
	return index


func _surface() -> void:
	var ids: Dictionary[Vector2i,int] = {}
	var cells: Dictionary[Vector2i,bool] = {}
	# One submerged ring closes the join even where adjacent drifts meet.
	for key in _relief:
		cells[key] = true
		cells[key-Vector2i.RIGHT] = true
		cells[key-Vector2i.DOWN] = true
		cells[key-Vector2i.ONE] = true
	for cell in cells:
		var a := _sample(cell,ids)
		var b := _sample(cell+Vector2i.RIGHT,ids)
		var c := _sample(cell+Vector2i.ONE,ids)
		var d := _sample(cell+Vector2i.DOWN,ids)
		_indices.append_array([a,b,c,a,c,d])
	_relief.clear()


func arrays() -> Array:
	_surface()
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = _points
	data[Mesh.ARRAY_NORMAL] = _normals
	data[Mesh.ARRAY_COLOR] = _banks
	data[Mesh.ARRAY_CUSTOM0] = _probes
	data[Mesh.ARRAY_INDEX] = _indices
	return data
