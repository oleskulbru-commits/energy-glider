extends RefCounted

## Batch the opaque parts of one landmark in a single local mesh.
## Lengths and texture coordinates are in metres. Faces use outward (math) normals.
const Site := preload("res://scripts/test/terraforming/site.gd")
const FITTINGS := preload("res://resources/meshes/terraforming/fittings.res")
const PAINT := 0.0
const WOOD := 1.0
const IRON := 2.0
const STONE := 3.0
const IVORY := Color("ded6bd")
const GOLD := Color("edaa37")
const RED := Color("bc4c31")
const DARK := Color("423b38")
const RUST := Color("97502e")
const STEEL := Color("88807b")
const BLACK := Color("242127")
const SEA := Color("52817e")
const UP := Vector3.UP

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uv := PackedVector2Array()
var tags := PackedVector2Array()
var indices := PackedInt32Array()
var rng := RandomNumberGenerator.new()
var transform := Transform3D.IDENTITY
var site: Site
var version := 0


func begin(layout: Site, value: int) -> void:
	site = layout
	version = site.style
	rng.seed = value + version * 7919 + site.seed_value


func ground(x: float, z: float) -> Vector3:
	return Vector3(x, site.bed.height(x, z), z)


func roll(lo: float, hi: float) -> float:
	return rng.randf_range(lo, hi)


func finish(title: String) -> void:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_TEX_UV] = uv
	data[Mesh.ARRAY_TEX_UV2] = tags
	data[Mesh.ARRAY_INDEX] = indices
	site.parts[title] = data


## Append a Blender module to the current material batch. No extra nodes,
## materials or draw calls. Only rigid socket transforms preserve metre UVs.
func fitting(key: StringName, origin := Vector3.ZERO, axes := Basis.IDENTITY) -> void:
	var part: Array = FITTINGS.modules[key]
	var frame := transform * Transform3D(axes, origin)
	var base := vertices.size()
	var positions: PackedVector3Array = part[Mesh.ARRAY_VERTEX]
	var directions: PackedVector3Array = part[Mesh.ARRAY_NORMAL]
	var corners: PackedInt32Array = part[Mesh.ARRAY_INDEX]
	vertices.append_array(frame * positions)
	normals.append_array(Transform3D(frame.basis, Vector3.ZERO) * directions)
	uv.append_array(part[Mesh.ARRAY_TEX_UV])
	colors.append_array(part[Mesh.ARRAY_COLOR])
	tags.append_array(part[Mesh.ARRAY_TEX_UV2])
	for index in corners:
		indices.append(base + index)


func point(p: Vector3, n: Vector3, coord: Vector2, c: Color, kind: float, ao := 1.0) -> void:
	vertices.append(transform * p)
	normals.append((transform.basis * n).normalized())
	uv.append(coord)
	colors.append(c)
	tags.append(Vector2(kind, ao))


func triangle(a: int, b: int, c: int) -> void:
	indices.append(a)
	indices.append(c)
	indices.append(b)


func square(a: int, b: int, c: int, d: int) -> void:
	triangle(a, b, c)
	triangle(a, c, d)


func panel(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color, kind := PAINT) -> void:
	var n := (b - a).cross(d - a).normalized()
	var offset := Vector2(a.x + a.z, a.y) * 0.57
	# Project in metres. Rectangular UVs stretch tapered panels and the
	# radial wedges of the spillway, especially near their narrow ends.
	var u := a.direction_to(b)
	var v := n.cross(u)
	var i := vertices.size()
	point(a, n, offset, tint, kind)
	point(b, n, offset + Vector2(a.distance_to(b), 0), tint, kind)
	point(c, n, offset + Vector2(u.dot(c-a), v.dot(c-a)), tint, kind)
	point(d, n, offset + Vector2(u.dot(d-a), v.dot(d-a)), tint, kind)
	square(i, i+1, i+2, i+3)


func box(center: Vector3, size: Vector3, tint: Color, axes := Basis.IDENTITY, kind := PAINT) -> void:
	var x := axes.x * size.x * 0.5
	var y := axes.y * size.y * 0.5
	var z := axes.z * size.z * 0.5
	panel(center-x-y+z, center+x-y+z, center+x+y+z, center-x+y+z, tint, kind)
	panel(center+x-y-z, center-x-y-z, center-x+y-z, center+x+y-z, tint, kind)
	panel(center+x-y+z, center+x-y-z, center+x+y-z, center+x+y+z, tint, kind)
	panel(center-x-y-z, center-x-y+z, center-x+y+z, center-x+y-z, tint, kind)
	panel(center-x+y+z, center+x+y+z, center+x+y-z, center-x+y-z, tint.lightened(0.035), kind)
	panel(center-x-y-z, center+x-y-z, center+x-y+z, center-x-y+z, tint.darkened(0.16), kind)


## Surface-mounted inspection plate. Clipped corners and a rolled lip
## catch the grazing sun. The open back sits inside the host panel.
func cover(base: Vector3, size: Vector2, depth: float, tint: Color, frame := Basis.IDENTITY) -> void:
	var w := size.x * 0.5
	var h := size.y * 0.5
	var cut := minf(minf(w, h) * 0.39, 0.19)
	var rim := minf(cut * 0.54, depth * 0.44)
	var corners := PackedVector2Array([
		Vector2(-w+cut,-h), Vector2(w-cut,-h), Vector2(w,-h+cut), Vector2(w,h-cut),
		Vector2(w-cut,h), Vector2(-w+cut,h), Vector2(-w,h-cut), Vector2(-w,-h+cut)])
	var start := vertices.size()
	for q in corners:
		var p := q - q.sign() * rim
		point(base + frame * Vector3(p.x,p.y,depth), frame.z, p, tint, PAINT)
	for i in range(1,7):
		triangle(start,start+i,start+i+1)
	for i in 8:
		var a := corners[i]
		var b := corners[(i+1)%8]
		var u := base + frame * Vector3(a.x,a.y,0)
		var v := base + frame * Vector3(b.x,b.y,0)
		var lift := frame.z * (depth-rim)
		panel(u,v,v+lift,u+lift,DARK,IRON)
		var inner_a := u + frame * Vector3(-signf(a.x)*rim,-signf(a.y)*rim,depth)
		var inner_b := v + frame * Vector3(-signf(b.x)*rim,-signf(b.y)*rim,depth)
		panel(u+lift,v+lift,inner_b,inner_a,tint.lightened(0.13),IRON)


func axis_frame(tangent: Vector3, hint := Vector3.UP) -> Basis:
	var z := tangent.normalized()
	var guide := hint if absf(z.dot(hint)) < 0.98 else Vector3.RIGHT
	var x := guide.cross(z).normalized()
	return Basis(x, z.cross(x), z)


func beam(a: Vector3, b: Vector3, width: float, depth: float, c: Color, up := Vector3.UP, kind := PAINT) -> void:
	box((a+b)*0.5, Vector3(width, depth, a.distance_to(b)), c, axis_frame(b-a, up), kind)


func rod(a: Vector3, b: Vector3, r: float, c: Color, sides := 8, kind := IRON) -> void:
	var basis := axis_frame(b-a)
	var start := vertices.size()
	var along := a.distance_to(b)
	var segment := 2.0*r*sin(PI/sides)
	for i in sides + 1:
		var u := TAU * i / sides
		var radial := basis.x * cos(u) + basis.y * sin(u)
		point(a + r*radial, radial, Vector2(i*segment,0), c, kind)
		point(b + r*radial, radial, Vector2(i*segment,along), c, kind)
		if i > 0:
			var k := start + i * 2
			square(k-2, k, k+1, k-1)
	for sign_z in [-1.0, 1.0]:
		var base := a if sign_z < 0.0 else b
		start = vertices.size()
		for i in sides:
			var u: float = sign_z * TAU * i / sides
			var radial := basis.x * cos(u) + basis.y * sin(u)
			point(base + r*radial, basis.z*sign_z, Vector2(cos(u), sin(u))*r, c, kind)
			if i > 1:
				triangle(start, start+i-1, start+i)


## Parallel-transport a circular profile along a curved root, hose or branch.
func sweep(path: PackedVector3Array, radius: PackedFloat32Array, tint: Color, sides: int,
		kind := IRON, fluted := false, slack := 0.0) -> void:
	var x := axis_frame(path[1]-path[0]).x
	var distance := 0.0
	var phase := path[0].x * 2.7
	for j in path.size():
		var tangent := (path[mini(path.size()-1, j+1)] - path[maxi(j-1,0)]).normalized()
		if j > 0:
			distance += path[j].distance_to(path[j-1])
		var y := tangent.cross(x).normalized()
		x = y.cross(tangent)
		# Opaque alpha stores the remaining stiffness. Pin the two collars
		# and move the entire cross-section as one, including the UV seam.
		if slack > 0.0:
			var t := float(j) / (path.size() - 1)
			tint.a = 1.0 - slack * 4.0 * t * (1.0 - t)
		for i in sides + 1:
			var angle := TAU*i/sides
			var normal := x*cos(angle) + y*sin(angle)
			var p := radius[j]
			var ao := 1.0
			if fluted:
				var ripple := sin(angle*4.0 + distance*0.5 + phase)
				p *= 1.0 + 0.095*ripple + 0.04*cos(angle*3.0+phase)
				ao = (0.85 + 0.15*ripple) * lerpf(0.52, 1.0, smoothstep(0.0, 0.7, distance))
			point(path[j] + normal*p, normal, Vector2((2*i-sides)*radius[j]*sin(PI/sides)+phase, distance+phase), tint, kind, ao)
			if j > 0 and i > 0:
				var k := vertices.size()-1
				square(k-sides-2, k-sides-1, k, k-1)
	if radius[-1] > 0.024:
		# Duplicate the rim for a hard end face with non-degenerate UVs.
		var end := vertices.size()
		var normal := transform.basis * path[-2].direction_to(path[-1])
		var axis := transform.basis * x
		var y := normal.cross(axis)
		var center := transform * path[-1]
		for i in sides:
			var edge := vertices[end-sides-1+i]
			vertices.append(edge)
			normals.append(normal)
			uv.append(Vector2((edge-center).dot(axis), (edge-center).dot(y)))
			colors.append(tint)
			tags.append(Vector2(kind, 1.0))
			if i > 1:
				triangle(end, end+i-1, end+i)


func cable(a: Vector3, b: Vector3, sag: float, r: float, c := BLACK, drift := 0.0) -> void:
	var path := PackedVector3Array()
	var widths := PackedFloat32Array()
	for i in 17:
		var t := i/16.0
		path.append(a.lerp(b,t) + Vector3(drift, -sag, 0) * (4.0*t*(1.0-t)))
		widths.append(r)
	sweep(path, widths, c, 7, IRON, false, clampf(sag / 3.2, 0.08, 1.0))


func stencil(pos: Vector3, axes: Basis, words: String, height: float, tint: Color) -> void:
	site.markings.append({"text": words, "height": height, "tint": tint,
			"transform": transform * Transform3D(axes, pos)})
