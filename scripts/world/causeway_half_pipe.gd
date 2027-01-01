extends RefCounted

const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")
enum Kind { STRAIGHT, CURVED, BANKED, BROKEN }
const NAMES := ["STRAIGHT","CURVED","BANKED","BROKEN"]
const ROWS := 80
const COLS := 32
const FIRST := 23
const LAST := 56
const CUT_IN := 2
var kind: Kind
var start: Vector2
var axis: Vector2
var length_m: float
var radius: float
var rise: float
var grade: float
var cuts: Vector2
var route: ChannelFlow
var walls := PackedVector3Array()
var bearing := 0.0
const THICKNESS := 14.0
var fragments: Array[MeshInstance3D] = []
var elapsed := 0.0

class ChannelFlow extends Tunnel.Route:
	var kept_side := 0
	var mitre: Vector2
	var depth: float
	var shoulder := 0.0
	var lean: float
	var half_width: float
	var run: float

	func edge(x: float,side: float) -> float:
		var chip := 1.4*sin(x*0.58+side)+0.85*sin(x*1.9)+0.6*sin(x*3.6-side)
		return shoulder-1.2+chip+side*x*0.09

	func lift(t: float) -> float:
		return THICKNESS*minf(t,1-t)*run/(run/2-shoulder) if shoulder>0 else 0.0

	func fracture(row: int) -> float:
		var chip := sin(row*17.21+kept_side*1.73)*0.84+sin(row*4.2)*0.35
		return kept_side*(half_width*2*CUT_IN/COLS+chip)

	func missing(t: float,x: float) -> bool:
		if shoulder>0:
			var z := (t-0.5)*run
			return absf(z)<edge(x,signf(z))
		var r := t*ROWS
		if kept_side==0 or r<=FIRST or r>=LAST:
			return false
		var i := floori(r)
		var edge := lerpf(fracture(i),fracture(i+1),r-i)
		return (x-edge)*kept_side<0

	func has_deck(t: float,x: float) -> bool:
		if kept_side==0 and shoulder==0:
			return true
		return not missing((t*run-mitre.x*x)/(run+(mitre.y-mitre.x)*x),x)

	func offset_at(t: float) -> float:
		return bend*pow(sin(PI*t),2)

	func cross_height(t: float,x: float) -> float:
		var u := clampf(x/half_width,-1,1)
		var fade := smoothstep(0,42,minf(t,1-t)*run)
		return lift(t)+depth*fade*u*u*(0.70+0.30*u*u+lean*u)

func _init(span,style: Kind,deck: float,variant: int,seat := 0.0) -> void:
	bearing = seat
	kind = style
	grade = deck
	start = span.start
	axis = span.axis
	length_m = span.length_m
	radius = span.radius
	rise = span.rise
	cuts = span.cuts
	var sign_side := 1 if variant==0 else -1
	route = ChannelFlow.new(start,span.end,sign_side*36.0 if style==Kind.CURVED else 0.0)
	route.run = length_m
	route.kept_side = sign_side if style==Kind.BROKEN else 0
	route.mitre = cuts
	route.half_width = radius
	route.depth = radius*0.65
	route.lean = sign_side*0.29 if style==Kind.BANKED else 0.0
	span.shaft.mesh = _mesh()

# Fit the local length to the same diagonal joint plane as the adjacent stone.
func _coords(point: Vector2) -> Vector2:
	var d := point-start
	var z := d.dot(axis)
	var x := d.cross(axis)
	# Leave room for both normal samples right at the lip.
	if absf(x)>radius+absf(route.bend)+1.0:
		return Vector2(INF,INF)
	var t := (z-cuts.x*x)/(length_m+(cuts.y-cuts.x)*x)
	return Vector2(x-route.offset_at(t),t)

func in_break(point: Vector2) -> bool:
	var q := _coords(point)
	return absf(q.x)<=radius and route.missing(q.y,q.x)

func height(point: Vector2) -> float:
	var q := _coords(point)
	if q.y< -0.00002 or q.y>1.00002 or absf(q.x)>radius or route.missing(q.y,q.x):
		return -INF
	return grade+rise*q.y+route.cross_height(q.y,q.x)

func _surface(point: Vector2) -> float:
	var q := _coords(point)
	if not is_finite(q.x):
		return 0.0
	return rise*q.y+route.cross_height(q.y,q.x)

func normal(point: Vector2) -> Vector3:
	var dx := _surface(point-Vector2.RIGHT*0.25)-_surface(point+Vector2.RIGHT*0.25)
	var dz := _surface(point-Vector2.DOWN*0.25)-_surface(point+Vector2.DOWN*0.25)
	return Vector3(dx,0.5,dz).normalized()

func _vertex(row: int,col: int,half: int) -> Vector3:
	var t := float(row)/ROWS
	var side := radius*(2.0*col/COLS-1)
	if kind==Kind.BROKEN and row>=FIRST and row<=LAST and col==int(COLS/2)+route.kept_side*CUT_IN:
		side = route.fracture(row)
	if half!=0:
		var edge := route.edge(side,half)
		var distance := lerpf(edge,length_m/2,absf(2*t-1))
		t = 0.5+half*distance/length_m
	var x := side+route.offset_at(t)
	var z := t*length_m+lerpf(cuts.x,cuts.y,t)*x
	return Vector3(x,rise*t+route.cross_height(t,side),z)

# Author in landed coordinates, then rotate back onto the upright shaft.
func _face(s: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	for v in [a,b,c,a,c,d]:
		s.add_vertex(Vector3(v.x,v.z,-radius-v.y))

func _bottom(v: Vector3) -> Vector3:
	if bearing<=0:
		return Vector3(v.x,-2*radius,v.z)
	var z := v.z-length_m/2
	var d := absf(z)
	if route.shoulder>0:
		# The broken bottom edge bears on the shoulder. The chipped top overhangs it.
		var fraction := clampf(inverse_lerp(route.edge(v.x,signf(z)),length_m/2,d),0,1)
		var reach := lerpf(bearing,length_m/2,fraction)
		return Vector3(v.x,-THICKNESS*fraction,length_m/2+signf(z)*reach)
	return Vector3(v.x,-THICKNESS,v.z)

func _wall(s: SurfaceTool,a: Vector3,b: Vector3,outer := false) -> void:
	var low_a := _bottom(a)
	var low_b := _bottom(b)
	s.set_color(Color(0.69,0.62,0.53))
	_face(s,a,low_a,low_b,b)
	# The horizontal collision box reaches a metre ahead of the rider.
	# Leave its nose clear when climbing the steep outside rim.
	var inset := 2.2 if outer else 0.45
	for v in [a,low_a,low_b,a,low_b,b]:
		var trim := 0.0 if bearing>0 and (v==low_a or v==low_b) else inset
		walls.append(v+Vector3.UP*(grade-trim))

func _mesh(half := 0) -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cut := int(COLS/2)+route.kept_side*CUT_IN
	var lo := 0 if route.kept_side>0 else cut
	var hi := cut if route.kept_side>0 else COLS
	for row in ROWS:
		if (half<0 and row>=ROWS/2) or (half>0 and row<ROWS/2):
			continue
		var broken := kind==Kind.BROKEN and row>=FIRST and row<LAST
		for col in COLS:
			var removed_side := kind==Kind.BROKEN and col>=lo and col<hi
			if broken and removed_side:
				continue
			var a := _vertex(row,col,half)
			var b := _vertex(row,col+1,half)
			var c := _vertex(row+1,col+1,half)
			var d := _vertex(row+1,col,half)
			var tint := Color(1,0.97,0.9)*(0.96+0.045*sin(floori(row/5.0)*37))
			if col==0 or col==COLS-1:
				tint = Color(1.28,1.14,0.92)
			elif col in [2,COLS-3] or row%10==0:
				tint = Color(0.72,0.64,0.54)
			if (broken and col in [lo-1,hi]) or (removed_side and row in [FIRST-1,LAST]):
				tint = Color(0.43,0.36,0.30)
			s.set_color(tint)
			_face(s,a,b,c,d)
			s.set_color(Color(0.55,0.48,0.41))
			var bottom := _bottom(a)
			var right := _bottom(b)
			var far := _bottom(c)
			var left := _bottom(d)
			_face(s,bottom,left,far,right)
			if bearing>0:
				for v in [bottom,left,far,bottom,far,right]:
					walls.append(v+Vector3.UP*grade)
			if col==0 or (broken and col==hi):
				_wall(s,d,a,col==0)
			if col==COLS-1 or (broken and col==lo-1):
				_wall(s,b,c,col==COLS-1)
			if half>0 and row==ROWS/2:
				_wall(s,a,b)
			if half<0 and row==ROWS/2-1:
				_wall(s,c,d)
			if row==0 or (removed_side and row==LAST):
				_wall(s,a,b)
			if row==ROWS-1 or (removed_side and row==FIRST-1):
				_wall(s,c,d)
	s.generate_normals()
	return s.commit()

func snap(span) -> void:
	span.shaft.hide()
	walls.clear()
	route.shoulder = bearing
	for half in [-1,1]:
		var part := MeshInstance3D.new()
		part.mesh = _mesh(half)
		part.material_override = span.shaft.material_override
		span.add_child(part)
		part.position.y = grade-radius
		part.rotation.x = PI/2
		fragments.append(part)
	settle(0)

func settle(delta: float) -> bool:
	elapsed = minf(0.72,elapsed+delta)
	# The detached end keeps falling about the second shoulder.
	var slope := 2*THICKNESS/(length_m/2-bearing)*(1-smoothstep(0,0.72,elapsed))
	var tip := fragments[1]
	var basis := Basis(Vector3.RIGHT,PI/2)
	basis.y.y = slope
	tip.basis = basis
	tip.position.y = grade-radius-slope*(length_m/2+bearing)
	return elapsed>=0.72

func land(course,span) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(walls)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	span.rubble.add_child(collider)
	span.rubble.collision_layer = 16
	span.rubble.collision_mask = 0
	span.wind = Tunnel.new()
	course.add_child(span.wind)
	span.wind.add_to_group("causeway_wind")
	span.wind.build(course.terrain,route,grade,radius,rise)
