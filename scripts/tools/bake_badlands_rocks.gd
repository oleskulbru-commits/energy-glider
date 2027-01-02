extends SceneTree

## Offline. Run with --headless --script res://scripts/tools/bake_badlands_rocks.gd
## Each 20 m tile stores slope in RG, mineral tint in B and cavity shading
## in A. The two tiles can wrap independently across the same formation.
const OUTPUT := "res://assets/materials/badlands/"
const SIZE := 256
var _noise := FastNoiseLite.new()


func _initialize() -> void:
	_noise.seed = 1949
	_noise.frequency = 1.0
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for layer: String in ["crust", "bedding"]:
		var field := PackedVector3Array()
		field.resize(SIZE * SIZE)
		for y in SIZE:
			for x in SIZE:
				var p := Vector2(x, y)
				field[y * SIZE + x] = _crust(p) if layer == "crust" else _bedding(p)
		var tile := ImageTexture.create_from_image(_pack(field))
		var path := OUTPUT + layer + ".res"
		var error := ResourceSaver.save(tile, path, ResourceSaver.FLAG_COMPRESS)
		if error != OK:
			push_error("Cannot save %s (%s)" % [path, error_string(error)])
			quit(1)
			return
		print("Baked ", path)
	quit()


func _pack(field: PackedVector3Array) -> Image:
	var tile := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var v := field[y * SIZE + x]
			var dx := field[y * SIZE + (x + SIZE - 1) % SIZE].x
			dx -= field[y * SIZE + (x + 1) % SIZE].x
			var dy := field[((y + SIZE - 1) % SIZE) * SIZE + x].x
			dy -= field[((y + 1) % SIZE) * SIZE + x].x
			var slope := Vector3(dx, dy, 2.0).normalized()
			tile.set_pixel(x, y, Color(0.5 + 0.5 * slope.x, 0.5 + 0.5 * slope.y, v.y, v.z))
	tile.generate_mipmaps()
	return tile


# Wrap the field before warping it. Derivatives stay continuous across the seam.
func _field(p: Vector2, period: Vector2, offset: float) -> float:
	var uv := p.posmod(SIZE) / SIZE
	var fade := uv * uv * (Vector2.ONE * 3.0 - 2.0 * uv)
	var q := uv * period + Vector2(offset, -offset)
	var a := lerpf(_noise.get_noise_2d(q.x, q.y),
		_noise.get_noise_2d(q.x - period.x, q.y), fade.x)
	var b := lerpf(_noise.get_noise_2d(q.x, q.y - period.y),
		_noise.get_noise_2dv(q - period), fade.x)
	return lerpf(a, b, fade.y)


# Gap between the two nearest fracture sites in texels. Keep the site
# placement periodic even at the corners of the tile.
func _joint(p: Vector2, count: Vector2) -> float:
	var pitch := Vector2(SIZE, SIZE) / count
	var cell := (p / pitch).floor()
	var nearest := INF
	var second := INF
	for j in range(-1, 2):
		for i in range(-1, 2):
			var grid := cell + Vector2(i, j)
			var key := grid.posmodv(count)
			var site := Vector2(_noise.get_noise_2dv(key), _noise.get_noise_2dv(key + Vector2(91, 17)))
			var d := p.distance_squared_to((grid + Vector2(0.5, 0.5) + site * 0.57) * pitch)
			second = minf(second, maxf(nearest, d))
			nearest = minf(nearest, d)
	return sqrt(second) - sqrt(nearest)


# This surface is also visible on the horizontal tops. Break the joints
# into short, tapering segments and leave a pale lip beside the deeper cuts.
func _crust(p: Vector2) -> Vector3:
	var oxide := _field(p, Vector2(4, 5), 11.0)
	var wear := _field(p, Vector2(11, 9), 21.0)
	var flakes := _field(p, Vector2(32, 36), 7.0)
	var grit := _field(p, Vector2(123, 105), 46.0)
	var q := p + Vector2(oxide, _field(p, Vector2(5, 4), 2.0)) * 8.5
	q += Vector2(wear, flakes) * 1.65 + Vector2(grit, wear) * 0.84
	var open := smoothstep(-0.27, 0.34, wear + oxide * 0.53 + flakes * 0.24)
	var d := _joint(q, Vector2(7, 8))
	var split := (1.0 - smoothstep(0.1, 2.7, d)) * open
	var lip := (1.0 - smoothstep(0.8, 5.0, d)) * open - split
	var chip := 1.0 - smoothstep(0.0, 1.52, _joint(q, Vector2(19, 24)))
	chip *= smoothstep(-0.35, 0.49, -oxide + flakes * 0.72)
	var pits := smoothstep(0.48, 0.86, grit - flakes * 0.52)
	var height := wear * 0.9 + flakes * 0.47 + grit * 0.18 - 1.85 * split - 0.66 * chip - pits * 0.53
	var tint := 0.50 + oxide * 0.33 + wear * 0.17 + flakes * 0.15 + lip * 0.28
	var light := 0.72 + grit * 0.18 + flakes * 0.10 + lip * 0.20 - split * 0.61 - chip * 0.35 - pits * 0.44
	return Vector3(height, tint, light)


# Irregular sediment beds with a few resistant pale ledges and sloping
# fine laminations that stop at the boundary of each softer bed.
func _bedding(p: Vector2) -> Vector3:
	const EDGES := [0, 12, 18, 45, 73, 77, 91, 100, 137, 153, 174, 180, 205, 227, 236, 256]
	const PIGMENT := [0.30, 0.69, 0.49, 0.34, 0.86, 0.64, 0.43, 0.56, 0.27, 0.51, 0.71, 0.42, 0.63, 0.37, 0.53]
	var drift := _field(p, Vector2(2, 2), 19.0)
	var chip := _field(p, Vector2(12, 18), 62.0)
	var scuff := _field(p, Vector2(39, 58), 14.0)
	var h := fposmod(p.y + 8.0 * drift + chip * 1.36 + scuff * 0.55, SIZE)
	var i := 0
	while h >= EDGES[i + 1]:
		i += 1
	var rim := minf(h - EDGES[i], EDGES[i + 1] - h)
	var gouge := (1.0 - smoothstep(0.0, 1.86, rim)) * clampf(0.61 + chip + 0.43 * drift, 0.0, 1.0)
	var ledge := (1.0 - smoothstep(0.3, 2.65, EDGES[i + 1] - h)) * (1.0 - gouge)
	var cross_beds := _field(Vector2(p.x, h + drift * 18.0), Vector2(3, 43), 24.0 + i)
	var streak := _field(Vector2(p.x, h), Vector2(7, 106), 66.0)
	var tint: float = PIGMENT[i] + cross_beds * 0.21 + streak * 0.10 + chip * 0.06 + ledge * 0.23
	var height := tint * 1.6 - 1.2 * gouge + ledge * 0.51 + scuff * 0.11
	var light := 0.72 + streak * 0.10 - gouge * 0.48 + ledge * 0.11
	return Vector3(height, tint, light)
