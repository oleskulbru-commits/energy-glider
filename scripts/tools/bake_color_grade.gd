extends SceneTree

## Rebuild with --headless --script res://scripts/tools/bake_color_grade.gd
## then let the editor reimport, or run once with --headless --import.
## Turns the DaVinci Resolve LUT into the texture used by game_world_env.tres.
## The .cube takes ARRI Wide Gamut 3 / LogC3 (EI 800) and returns sRGB.
##
## Godot looks up color correction after tonemapping, in sRGB, clamped to 0-1.
## The environment therefore uses Reinhard only to fit scene light up to WHITE
## into that range. The bake undoes Reinhard, so the LUT alone sets the look.
const SOURCE := "res://assets/color/filmic_lut.cube"
const OUTPUT := "res://assets/color/filmic_lut.exr"
const SIZE := 64
## Blue slices per row and column. Must match the slices in filmic_lut.exr.import.
const GRID := 8
## Must match tonemap_white in game_world_env.tres.
const WHITE := 16.0


func _initialize() -> void:
	var cube := load_cube(SOURCE)
	if cube.is_empty():
		push_error("Cannot read a 3D LUT from %s" % SOURCE)
		quit(1)
		return
	var axis := PackedFloat32Array()
	for i in SIZE:
		axis.append(scene_light((i + 0.5) / SIZE))
	var atlas := Image.create(SIZE * GRID, SIZE * GRID, false, Image.FORMAT_RGBH)
	for b in SIZE:
		for g in SIZE:
			for r in SIZE:
				atlas.set_pixelv(atlas_pixel(r, g, b), grade(cube, Vector3(axis[r], axis[g], axis[b])))
	var error := atlas.save_exr(OUTPUT)
	if error != OK:
		push_error("Cannot save %s (%s)" % [OUTPUT, error_string(error)])
		quit(1)
		return
	quit()


static func atlas_pixel(r: int, g: int, b: int) -> Vector2i:
	return Vector2i(b % GRID, b / GRID) * SIZE + Vector2i(r, g)


## Scene light that Godot's Reinhard and sRGB encoding turn into `encoded`.
static func scene_light(encoded: float) -> float:
	var y := Color(encoded, 0.0, 0.0).srgb_to_linear().r
	var b := 1.0 - y
	return (sqrt(b * b + 4.0 * y / (WHITE * WHITE)) - b) * WHITE * WHITE * 0.5


## Final sRGB color for linear Rec. 709 scene light.
static func grade(cube: Dictionary, light: Vector3) -> Color:
	# Rec. 709 to ARRI Wide Gamut 3. Both use a D65 white point.
	return _sample(cube, Vector3(
		_log_c3(light.dot(Vector3(0.631321, 0.270801, 0.097878))),
		_log_c3(light.dot(Vector3(0.036820, 0.793037, 0.170143))),
		_log_c3(light.dot(Vector3(0.017370, 0.148789, 0.833841)))
	))


static func load_cube(path: String) -> Dictionary:
	var size := 0
	var values := PackedColorArray()
	for raw in FileAccess.get_file_as_string(path).split("\n", false):
		var line := raw.strip_edges()
		if line.begins_with("LUT_3D_SIZE"):
			size = line.get_slice(" ", 1).to_int()
		elif not line.is_empty() and (line[0].is_valid_int() or line[0] in "-."):
			var rgb := line.split_floats(" ", false)
			if rgb.size() == 3:
				values.append(Color(rgb[0], rgb[1], rgb[2]))
	if size < 2 or values.size() != size * size * size:
		return {}
	return {"size": size, "values": values}


static func _log_c3(x: float) -> float:
	if x > 0.010591:
		return 0.247190 * log(5.555556 * x + 0.052272) / log(10.0) + 0.385537
	return 5.367655 * x + 0.092809


static func _sample(cube: Dictionary, code: Vector3) -> Color:
	var size: int = cube.size
	var values: PackedColorArray = cube.values
	var at := code.clamp(Vector3.ZERO, Vector3.ONE) * (size - 1)
	var low := Vector3i(at).min(Vector3i.ONE * (size - 2))
	var t := at - Vector3(low)
	var i := low.x + size * (low.y + size * low.z)
	var row := size
	var slice := size * size
	var near := values[i].lerp(values[i + 1], t.x).lerp(
		values[i + row].lerp(values[i + row + 1], t.x), t.y
	)
	i += slice
	var far := values[i].lerp(values[i + 1], t.x).lerp(
		values[i + row].lerp(values[i + row + 1], t.x), t.y
	)
	return near.lerp(far, t.z)
