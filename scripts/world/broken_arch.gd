extends MeshInstance3D

const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")
const WIDTH := 15.0
const BLOCKS := 18
const COLS := 12
# Keep a level landing at the fracture even when the lanes roll close together.
const CREST := 0.8
var start: Vector2
var axis: Vector2
var length_m: float
var grade: float
var peak: float
var gap: float
var shift: float
var walls := PackedVector3Array()

class ArchFlow extends Tunnel.Route:
	var top: float
	var reverse: bool
	func deck_height_at(t: float,_rise: float) -> float:
		return top*smoothstep(0,CREST,1-t if reverse else t)

func set_rise(t: float) -> void:
	position.y = lerpf(-140,grade,t)

func configure(a: Vector2,b: Vector2,deck: float,second: bool,stone: Material) -> void:
	start = a
	axis = a.direction_to(b)
	length_m = a.distance_to(b)
	grade = deck
	peak = 56 if second else 44
	gap = 32 if second else 21
	shift = 10 if second else 0
	# Short inline arches need a gentler crown and room to land.
	peak = minf(peak,0.21*_run())
	position = Vector3(a.x,-140,a.y)
	rotation.y = atan2(axis.x,axis.y)
	material_override = stone
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for far in [false,true]:
		_build_half(s,far)
	s.generate_normals()
	mesh = s.commit()

func _run() -> float:
	return (length_m-gap)*0.5

func _chip(col: int) -> float:
	return 2.1*sin(col*8.75)+0.9*cos(col*1.43)

func _cut(x: float) -> float:
	var u := clampf((x/WIDTH+1)*COLS*0.5,0,COLS)
	var i := floori(u)
	return lerpf(_chip(i),_chip(i+1),u-i)

func _offset(t: float,far: bool) -> float:
	return shift*t if far else 0.0

func height(point: Vector2) -> float:
	var d := point-start
	var z := d.dot(axis)
	var far := z>length_m*0.5
	var along := length_m-z if far else z
	if along< -0.001 or along>_run()+3.1:
		return -INF
	var t := clampf(along/_run(),0,1)
	var x := d.cross(axis)-_offset(t,far)
	if absf(x)>WIDTH or along>_run()+_cut(x)*(-1 if far else 1):
		return -INF
	return position.y+peak*smoothstep(0,CREST,t)

func normal(point: Vector2) -> Vector3:
	var z := (point-start).dot(axis)
	var t := clampf(minf(z,length_m-z)/(_run()*CREST),0,1)
	var slope := peak*6*t*(1-t)/(_run()*CREST)*(1 if z<length_m*0.5 else -1)
	return Vector3(-axis.x*slope,1,-axis.y*slope).normalized()

func _vertex(row: int,col: int,far: bool,underside: bool) -> Vector3:
	var t := float(row)/BLOCKS
	var along := t*_run()
	var x := WIDTH*(2.0*col/COLS-1)
	var y := peak*smoothstep(0,CREST,t)
	if underside:
		y -= 11+65*pow(1-t,3)
	var z := length_m-along if far else along
	if row==BLOCKS:
		z += _chip(col)
	return Vector3(x+_offset(t,far),y,z)

func _quad(s: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,flip: bool,solid := true) -> void:
	for v in ([a,d,c,a,c,b] if flip else [a,b,c,a,c,d]):
		s.add_vertex(v)
		if solid:
			walls.append(v-Vector3.UP*0.45)

func _build_half(s: SurfaceTool,far: bool) -> void:
	for row in BLOCKS:
		var shade := 0.94+0.09*sin(row*17.0)
		for col in COLS:
			var a := _vertex(row,col,far,false)
			var b := _vertex(row,col+1,far,false)
			var c := _vertex(row+1,col+1,far,false)
			var d := _vertex(row+1,col,far,false)
			var u := _vertex(row,col,far,true)
			var v := _vertex(row,col+1,far,true)
			var w := _vertex(row+1,col+1,far,true)
			var q := _vertex(row+1,col,far,true)
			var color := Color(1,0.97,0.89)*shade
			if col==0 or col==COLS-1:
				color = Color(1.32,1.16,0.89)
			if row==BLOCKS-1:
				color *= 0.72+0.18*sin(col*11.0)
			s.set_color(color)
			_quad(s,a,b,c,d,far,false)
			s.set_color(Color(0.78,0.69,0.59)*shade)
			_quad(s,u,q,w,v,far)
			if col==0:
				_quad(s,d,q,u,a,far)
			if col==COLS-1:
				_quad(s,b,v,w,c,far)
			if row==0:
				_quad(s,a,u,v,b,far)
			if row==BLOCKS-1:
				s.set_color(Color(0.55,0.47,0.38)*(1+0.19*sin(col*13.0)))
				_quad(s,c,w,q,d,far)

func activate(terrain: TerrainManager) -> void:
	set_rise(1)
	var body := StaticBody3D.new()
	body.collision_layer = 16
	body.collision_mask = 0
	add_child(body)
	var collider := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(walls)
	collider.shape = shape
	body.add_child(collider)
	for far in [false,true]:
		var a := start+axis*(length_m-_run() if far else 0.0)
		if far:
			a += axis.orthogonal()*shift
		var b := start+axis*(length_m if far else _run())
		var flow := ArchFlow.new(a,b)
		flow.top = peak
		flow.reverse = far
		var wind := Tunnel.new()
		add_child(wind)
		wind.add_to_group("causeway_wind")
		wind.build(terrain,flow,grade,WIDTH)
