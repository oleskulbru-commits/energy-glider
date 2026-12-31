extends MeshInstance3D

const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")
enum Kind { CLASSIC, BANKED, TRANSFER, BROKEN }
const NAMES := ["CLASSIC","BANKED","TRANSFER","BROKEN LIP"]
const BOTTOM := -140.0
const ROWS := 48
const COLS := 24
var kind: Kind
var receiving := false
var toe: Vector2
var axis: Vector2
var lateral: Vector2
var width: float
var length_m: float
var grade: float
var pitch: float
var bank: float
var target: Vector2
var target_y: float
var wind: Tunnel
var walls := PackedVector3Array()

class Flow extends Tunnel.Route:
	var profile: Callable
	var reverse: bool
	func deck_height_at(t: float,_rise: float) -> float:
		return profile.call(1-t if reverse else t,0.0)

func set_rise(t: float) -> void:
	position.y = lerpf(BOTTOM,grade,t)

func _lip(x: float) -> float:
	if kind!=Kind.BROKEN:
		return length_m
	var notch := smoothstep(0.04,0.36,x/width)
	return length_m-notch*(14+2*sin(x*1.5)+sin(x*3))

func _profile(t: float,x: float) -> float:
	# Circular transition with a flat run-in. The broken edge cuts into
	# this same arc, exposing a lower takeoff on one side.
	var u := maxf(0,(t-0.30)/0.70)
	var radius := length_m*0.70/sin(pitch)
	return radius*(1-sqrt(maxf(0,1-pow(u*sin(pitch),2))))+bank*x*u*u

func height(point: Vector2) -> float:
	var d := point-toe
	var z := d.dot(axis)
	var x := d.dot(lateral)
	if z<0 or absf(x)>width or z>_lip(x):
		return -INF
	return grade+_profile(z/length_m,x)

func normal(point: Vector2) -> Vector3:
	var d := point-toe
	var x := d.dot(lateral)
	var t := d.dot(axis)/length_m
	var slope := (_profile(t+0.001,x)-_profile(t-0.001,x))/(0.002*length_m)
	var g := axis*slope+lateral*(_profile(t,x+0.5)-_profile(t,x-0.5))
	return Vector3(-g.x,1,-g.y).normalized()

func launch(pos: Vector3,motion: Vector3,gravity: float,drag: float) -> Vector3:
	if receiving:
		return Vector3.ZERO
	var point := Vector2(pos.x,pos.z)
	var travel := Vector2(motion.x,motion.z)
	var d := point-toe
	var x := d.dot(lateral)
	var left := _lip(x)-d.dot(axis)
	if left<0 or left>4.5 or travel.dot(axis)<12 or absf(pos.y-height(point))>2:
		return Vector3.ZERO
	# The updraft aims along the route. Preserve lateral input and leave
	# the player in normal flight after this single impulse.
	var aim := target-point
	var range_m := aim.length()
	if kind==Kind.BROKEN:
		range_m -= (length_m-_lip(x))*3.5
		aim = axis*sqrt(range_m*range_m-pow(aim.dot(lateral),2))+lateral*aim.dot(lateral)
	var speed := clampf(travel.length(),35,55)
	var duration := range_m/speed
	# Solve the damped vertical arc, including the short gravity fade at takeoff.
	var factor := (1-exp(-drag*duration))/drag if drag>0.001 else duration
	var drop := gravity*(duration-factor)/drag if drag>0.001 else gravity*duration*duration*0.5
	var lift := (target_y-height(point)+drop)/factor-gravity*0.25
	var heading := aim.normalized().rotated(clampf(axis.angle_to(travel),-0.4,0.4)*0.45)
	return Vector3(heading.x*speed,lift,heading.y*speed)

func configure(style: Kind,base: Vector2,direction: Vector2,run: float,half_width: float,
		angle: float,deck: float,stone: Material,catcher := false) -> void:
	kind = style
	toe = base
	axis = direction
	lateral = axis.orthogonal()
	length_m = run
	width = half_width
	grade = deck
	pitch = deg_to_rad(angle)
	receiving = catcher
	if kind==Kind.BANKED and not receiving:
		bank = 0.32*lateral.x
	position = Vector3(toe.x,BOTTOM,toe.y)
	material_override = stone
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in ROWS:
		for col in COLS:
			var a := _vertex(row,col)
			var b := _vertex(row,col+1)
			var c := _vertex(row+1,col+1)
			var d := _vertex(row+1,col)
			var tint := Color(1,0.97,0.91)*(0.94+0.06*sin(floori(row/6.0)*17))
			if col==0 or col==COLS-1:
				tint = Color(0.56,0.45,0.36)
			if row==ROWS-1:
				tint = Color(1.35,1.14,0.78) if kind!=Kind.BROKEN or col<=12 else Color(0.52,0.4,0.31)
			s.set_color(tint)
			for v in [a,b,c,a,c,d]:
				s.add_vertex(v)
			if col==0:
				_wall(s,d,a)
			if col==COLS-1:
				_wall(s,b,c)
			if row==ROWS-1:
				_wall(s,c,d)
			if row==0:
				_wall(s,a,b)
	s.generate_normals()
	mesh = s.commit()

func _vertex(row: int,col: int) -> Vector3:
	var x := width*(2.0*col/COLS-1)
	var z := _lip(x)*row/ROWS
	var d := axis*z+lateral*x
	return Vector3(d.x,_profile(z/length_m,x),d.y)

func _wall(s: SurfaceTool,a: Vector3,b: Vector3) -> void:
	var low_a := Vector3(a.x,BOTTOM,a.z)
	var low_b := Vector3(b.x,BOTTOM,b.z)
	s.set_color(Color(0.77,0.69,0.59))
	for v in [a,low_a,b,b,low_a,low_b]:
		s.add_vertex(v)
		walls.append(v-Vector3.UP*0.55)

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
	var end := toe+axis*length_m
	var route := Flow.new(end if receiving else toe,toe if receiving else end)
	route.profile = _profile
	route.reverse = receiving
	wind = Tunnel.new()
	add_child(wind)
	wind.add_to_group("causeway_wind")
	wind.build(terrain,route,grade,width)
