extends "res://scripts/test/terraforming/kit.gd"

## Shared cast concrete and service fittings for the two water reclamation sites.
## The steel uses the salvage kit. Concrete and sediment share a second batch.
const Masonry := preload("res://scripts/test/terraforming/kit.gd")
const CAST := 0.0
const FRACTURE := 1.0
const CRUST := 2.0
const PAN := 3.0
const CEMENT := Color("ac9982")
const SHALE := Color("716259")
const LIME := Color("dfd2b7")
const OXIDE := Color("ae4829")
const RIGHT := Vector3.RIGHT
const FRONT := Vector3.BACK # Raising +Z faces the oncoming rider.
var stone := Masonry.new()
# Bake the structural shells into the terrain collider. Keep the thousands
# of fittings, cables and salt crystals out of physics.
var solids := PackedVector3Array()


func begin(layout: Site, value: int) -> void:
	super.begin(layout, value)
	stone.begin(layout, value)


func place(frame: Transform3D) -> void:
	transform = frame
	stone.transform = frame


func complete() -> void:
	stone.finish(Site.MINERALS)
	finish("Service steel")


## Retain the original, simple riding envelope for shaped Blender castings.
func solid_box(center: Vector3, size: Vector3, axes := Basis.IDENTITY) -> void:
	var proxy := Masonry.new()
	proxy.transform = transform
	proxy.box(center, size, CEMENT, axes)
	solid_from(0, proxy)


func solid_from(first: int, batch: Masonry = stone) -> void:
	for i in range(first, batch.indices.size()):
		solids.append(batch.vertices[batch.indices[i]])


# A watertight prism with a battered front. The broken outlines of the
# breach and the intake piers use the same face triangulation.
func cast_section(outline: PackedVector2Array, rear: float, face: float, rake: float,
		color: Color, torn := false) -> void:
	if Geometry2D.is_polygon_clockwise(outline):
		outline.reverse()
	var tris := Geometry2D.triangulate_polygon(outline)
	assert(not tris.is_empty())
	var near := PackedVector3Array()
	var far := PackedVector3Array()
	for p in outline:
		near.append(Vector3(p.x, p.y, face - p.y * rake))
		far.append(Vector3(p.x, p.y, rear))
	var pitch := sqrt(1.0 + rake*rake)
	var base := stone.vertices.size()
	for i in outline.size():
		stone.point(near[i], Vector3(0, rake, 1).normalized(), outline[i] * Vector2(1, pitch), color, CAST)
		stone.point(far[i], -FRONT, outline[i], color.darkened(0.07), CAST)
	for i in range(0, tris.size(), 3):
		var a := base + 2 * tris[i]
		var b := base + 2 * tris[i+1]
		var c := base + 2 * tris[i+2]
		stone.triangle(a, b, c)
		stone.triangle(c+1, b+1, a+1)
	for i in outline.size():
		var j := (i+1) % outline.size()
		var edge := outline[i] - outline[j]
		var chip := torn and absf(edge.x) > 0.05 and absf(edge.y) > 0.05
		stone.panel(near[i], far[i], far[j], near[j], SHALE if chip else color, FRACTURE if chip else CAST)


func rail(a: Vector3, b: Vector3, height := 1.26, shared_start := false) -> void:
	var segments := maxi(1, ceili(a.distance_to(b) / 3.6))
	for i in range(1 if shared_start else 0, segments + 1):
		var foot := a.lerp(b, float(i)/segments)
		rod(foot - UP*0.12, foot + UP*height, 0.056, DARK, 5)
	for f in [0.47, 1.0]:
		var lift: Vector3 = UP * height * f
		rod(a + lift, b + lift, 0.066, GOLD if f == 1.0 else RUST, 6, PAINT)


func ladder(bottom: Vector3, height: float) -> void:
	for side in [-0.42, 0.42]:
		var foot: Vector3 = bottom + RIGHT * side
		rod(foot, foot + UP * (height + 0.86), 0.065, RUST)
		for j in ceili(height / 2.4):
			var p := foot + UP * j * 2.4
			rod(p - FRONT*0.50, p, 0.052, DARK)
	for i in int(height / 0.39) + 1:
		var p := bottom + UP * i * 0.39
		rod(p - RIGHT * 0.4, p + RIGHT * 0.4, 0.045, STEEL, 5)


func pipe(a: Vector3, b: Vector3, radius: float, tint: Color, count := 3) -> void:
	var shell := indices.size()
	rod(a, b, radius, tint, 14, PAINT)
	if radius >= 1.0:
		solid_from(shell, self)
	var d := (b-a).normalized() * radius
	for i in count:
		var p := a.lerp(b, (i+0.5)/count)
		rod(p - d*0.23, p + d*0.23, radius*1.12, DARK, 14)
		rod(p - d*0.14, p + d*0.14, radius*1.18, STEEL, 14)


func marker(p: Vector3, number: String, height := 4.2) -> void:
	# Sun-bleached enamel and segmented gauge staff on a socket.
	stone.box(p, Vector3(1.34, 1.54, 1.34), SHALE, Basis.IDENTITY, CAST)
	box(p + UP*height*0.5, Vector3(0.38, height, 0.33), IVORY)
	for i in int(height-1):
		box(p + UP*(i+0.87), Vector3(0.4, 0.42, 0.35), RED)
	var q := p + UP*(height-0.52)
	box(q, Vector3(2.16, 1.58, 0.18), DARK)
	box(q+FRONT*0.095, Vector3(2.01, 1.44, 0.032), OXIDE)
	stencil(q+FRONT*0.132, Basis.IDENTITY, number, 0.99, IVORY)


func wheel(p: Vector3, radius: float) -> void:
	rod(p - FRONT*0.41, p + FRONT*0.13, radius*0.16, DARK)
	var path := PackedVector3Array()
	var widths := PackedFloat32Array()
	for k in 17:
		var q := p + RIGHT.rotated(FRONT, TAU * k/16.0) * radius
		path.append(q)
		widths.append(0.054)
		if k % 4 == 0 and k < 16:
			rod(p, q, 0.047, RED, 6, PAINT)
	sweep(path, widths, RED, 6, PAINT)
