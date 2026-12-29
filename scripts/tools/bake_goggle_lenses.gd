extends SceneTree

## Rebuild with --headless --script res://scripts/tools/bake_goggle_lenses.gd
## Clockwise around the gasket in the goggles' local XY plane, relative to
## y = 9.70. The openings on the imported frame have slightly different widths.
const RIM := [
	Vector2(0.041, 0.111), Vector2(0.070, 0.135), Vector2(0.110, 0.154),
	Vector2(0.180, 0.156), Vector2(0.242, 0.154), Vector2(0.283, 0.144),
	Vector2(0.308, 0.133), Vector2(0.314, 0.111), Vector2(0.314, 0.065),
	Vector2(0.312, 0.022), Vector2(0.302, 0.004), Vector2(0.260, -0.013),
	Vector2(0.219, -0.019), Vector2(0.176, -0.023), Vector2(0.141, -0.015),
	Vector2(0.122, 0.001), Vector2(0.088, 0.043), Vector2(0.052, 0.087),
]
const CENTER := Vector2(0.186, 0.070)
const RINGS := [1.13, 0.96, 0.76, 0.43]
const OUTPUT := "res://resources/meshes/glider_skin/goggle_lenses.res"

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _uv := PackedVector2Array()
var _indices := PackedInt32Array()


func _initialize() -> void:
	_lens(1)
	_lens(-1)
	var mesh := ArrayMesh.new()
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = _points
	data[Mesh.ARRAY_NORMAL] = _normals
	data[Mesh.ARRAY_TEX_UV] = _uv
	data[Mesh.ARRAY_INDEX] = _indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	mesh.surface_set_name(0, "Mirror glass")
	var error := ResourceSaver.save(mesh, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Cannot save %s (%s)" % [OUTPUT, error_string(error)])
		quit(1)
		return
	print("Baked ", OUTPUT)
	quit()


func _lens(side: int) -> void:
	var count := RIM.size()
	var base := _points.size()
	# Seat the outer ring under the lip so oblique views leave no gap.
	for radius: float in RINGS:
		for xy: Vector2 in RIM:
			_point(CENTER.lerp(xy, radius), side, radius)
	var middle := _points.size()
	_point(CENTER, side, 0.0)
	for ring in RINGS.size():
		for i in count:
			var a := base + ring * count + i
			var b := base + ring * count + (i + 1) % count
			if ring == RINGS.size() - 1:
				_triangle(a, b, middle, side)
			else:
				_triangle(a, b, a + count, side)
				_triangle(b, b + count, a + count, side)


func _point(xy: Vector2, side: int, radius: float) -> void:
	var x := xy.x * (1.0 if side < 0 else 0.947)
	var y := xy.y if side < 0 else CENTER.y + (xy.y - CENTER.y) * 0.97
	# Use the slope of the curved glass for smooth mirror reflections.
	var z := 0.836 - x * 0.16 - 1.22 * x * x - 1.92 * (y - CENTER.y) * (y - CENTER.y)
	_points.append(Vector3(side * x, 9.70 + y, z))
	_normals.append(Vector3(side * (0.16 + 2.44 * x), 3.84 * (y - CENTER.y), 1.0).normalized())
	_uv.append(Vector2(radius, (xy.y + 0.023) / 0.18))


func _triangle(a: int, b: int, c: int, side: int) -> void:
	_indices.append(a)
	_indices.append(b if side > 0 else c)
	_indices.append(c if side > 0 else b)
