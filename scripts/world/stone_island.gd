extends MeshInstance3D

enum Kind { FLAT, TILTED, FRACTURED, SINKING }
const BOTTOM := -140.0
const RADIUS := 38.0
const SIDES := 15
var kind: Kind
var center: Vector2
var grade: float
var ground: TerrainManager
var outline := PackedVector2Array()
var slopes: Array[Vector2] = []
var walls := PackedVector3Array()
var elapsed := -1.0
var sinking_transfer := false
const SINK_DELAY := 0.65
var shaking_stone: MeshInstance3D

func set_rise(t: float) -> void:
	position.y = lerpf(BOTTOM,grade,t)

func _sector(d: Vector2) -> int:
	return clampi(floori(fposmod(d.angle(),TAU)*SIDES/TAU),0,SIDES-1)

func height(point: Vector2) -> float:
	var d := point-center
	if d.length_squared()>RADIUS*RADIUS or not Geometry2D.is_point_in_polygon(d,outline):
		return -INF
	var y := position.y+slopes[_sector(d)].dot(d)
	if kind==Kind.SINKING and elapsed>=0 and y<=ground.natural_height(point.x,point.y):
		return -INF
	return y

func normal(point: Vector2) -> Vector3:
	var g := slopes[_sector(point-center)]
	return Vector3(-g.x,1,-g.y).normalized()

func configure(terrain: TerrainManager, at: Vector2, axis: Vector2, deck: float, style: Kind, stone: Material, rng: RandomNumberGenerator, transfer := false) -> void:
	ground = terrain
	center = at
	kind = style
	sinking_transfer = transfer and kind==Kind.SINKING
	grade = deck-1.5
	position = Vector3(at.x,BOTTOM,at.y)
	material_override = stone
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SIDES:
		outline.append(Vector2.from_angle(TAU*i/SIDES)*rng.randf_range(0.84,1.0)*RADIUS)
	# Three tilted plates share their boundary heights. Recess only the visible
	# seams so a board can skim across the cracks without catching a corner.
	var lifts := [2.5,-1.8,1.3]
	for i in SIDES:
		var g := Vector2.ZERO
		if sinking_transfer:
			# Keep the receiving edge low and give the outgoing jump a little lift.
			g = axis*0.025
		elif kind==Kind.TILTED:
			g = axis*0.19
		elif kind==Kind.FRACTURED:
			var k := floori(i/5.0)
			var a := outline[k*5]
			var b := outline[((k+1)%3)*5]
			g = (a.orthogonal()*lifts[(k+1)%3]-b.orthogonal()*lifts[k])/b.cross(a)
			# Consecutive jumps need a low receiving edge and a rising takeoff
			# even when the world-space fracture points downhill.
			if transfer:
				g = g*0.2+axis*0.025
		slopes.append(g)
		var u := outline[i]
		var v := outline[(i+1)%SIDES]
		for j in 5:
			var d := u*(j/4.0)
			grade = maxf(grade,ground.natural_height(at.x+d.x,at.y+d.y)+1-g.dot(d))
		_face(surface,i,u,v,g)
	surface.generate_normals()
	mesh = surface.commit()

func _face(s: SurfaceTool,i: int,u: Vector2,v: Vector2,g: Vector2) -> void:
	var a := Vector3(u.x,g.dot(u),u.y)
	var b := Vector3(v.x,g.dot(v),v.y)
	var left := a
	var right := b
	var shade := 1.0
	if kind==Kind.FRACTURED:
		shade = [0.89,1.04,0.96][floori(i/5.0)]
		if i%5==0:
			left = a.lerp(b,0.057)
		if i%5==4:
			right = b.lerp(a,0.057)
		s.set_color(Color(0.28,0.22,0.18))
		if left!=a:
			_tri(s,Vector3.ZERO,a-Vector3.UP*0.55,left)
		if right!=b:
			_tri(s,Vector3.ZERO,right,b-Vector3.UP*0.55)
	s.set_color(Color(1,0.97,0.91)*shade)
	_tri(s,Vector3.ZERO,left*0.94,right*0.94)
	s.set_color(Color(1.24,1.09,0.82) if kind!=Kind.SINKING else Color(1.5,0.54,0.21))
	_quad(s,left*0.94,left,right,right*0.94)
	var low_a := Vector3(a.x,BOTTOM,a.z)
	var low_b := Vector3(b.x,BOTTOM,b.z)
	s.set_color(Color(0.77,0.7,0.61)*(0.94+0.06*sin(i*71.0)))
	_quad(s,a,low_a,low_b,b)
	for p in [a,low_a,b,b,low_a,low_b]:
		walls.append(p-Vector3.UP*0.4)

func _tri(s: SurfaceTool,a: Vector3,b: Vector3,c: Vector3) -> void:
	s.add_vertex(a)
	s.add_vertex(b)
	s.add_vertex(c)

func _quad(s: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	_tri(s,a,b,c)
	_tri(s,a,c,d)

func activate() -> void:
	set_rise(1)
	if kind==Kind.SINKING:
		# Vibrate only the visible stone. The walls and hover plane descend steadily.
		shaking_stone = MeshInstance3D.new()
		shaking_stone.mesh = mesh
		shaking_stone.material_override = material_override
		add_child(shaking_stone)
		mesh = null
	var body := StaticBody3D.new()
	body.collision_layer = 16
	body.collision_mask = 0
	add_child(body)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(walls)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)

func advance(rider: GliderPlayer,delta: float) -> float:
	if kind!=Kind.SINKING or position.y<=BOTTOM:
		return 0.0
	var pos := rider.global_position
	var top := height(Vector2(pos.x,pos.z))
	var aboard := rider.is_grounded() and absf(pos.y-top)<=2
	if elapsed<0:
		if not aboard:
			return 0.0
		elapsed = 0
	elapsed += delta
	var t := maxf(0,elapsed-SINK_DELAY)
	# Give riders time to cross the plate before the full plunge.
	var drop := t*6.0
	if sinking_transfer:
		var slow := minf(t,2.0)
		drop = slow*0.35+6.0*(t-slow)
	position.y = minf(position.y,maxf(BOTTOM,grade-drop))
	var strength := smoothstep(0,0.18,t)*smoothstep(BOTTOM,BOTTOM+2,position.y)
	shaking_stone.position = Vector3(
		0.075*sin(t*39)+0.035*sin(t*67),
		0.055*sin(t*52),
		0.065*sin(t*31)-0.04*sin(t*59)
	)*strength
	return 0.13*strength if aboard else 0.0
