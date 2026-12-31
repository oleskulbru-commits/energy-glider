extends MeshInstance3D

const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")
const RADIUS := 90.0
const DISTANCE := 135.0
const BANK := 26.0
const RINGS := 45
const SECTORS := 108
const SUBMERGED := -140.0
var mouth: Vector2
var side: float
var grade: float
var wind: Tunnel
var split := false
var broken_mesh: ArrayMesh
var walls := PackedVector3Array()

# The chord lies flush against the centre deck. Fade the bank at both
# ends so the player can enter and leave without climbing a step.
static func lift(x: float, z: float) -> float:
	var r := sqrt(x*x+z*z)/RADIUS
	return BANK*r*r*r*smoothstep(0,44,z)

# Keep the broken edge level and lean the two outer rims in opposite directions.
func bank_height(x: float,z: float) -> float:
	return lift(x,z)+smoothstep(0,55,z)*(side*3.0+x*0.034)

class Carve extends Tunnel.Route:
	var bank: Callable
	func offset_at(t: float) -> float:
		return bend*4*t*(1-t)

	func deck_height_at(t: float, _rise: float) -> float:
		return bank.call(lerpf(72,-72,t),absf(offset_at(t)))

func height(point: Vector2) -> float:
	var d := point-mouth
	if d.y*side<0 or d.length_squared()>RADIUS*RADIUS:
		return -INF
	if not split:
		return grade+BANK*pow(d.length()/RADIUS,3)
	return grade+bank_height(d.x,d.y*side)

func normal(point: Vector2) -> Vector3:
	var d := point-mouth
	if not split:
		var slope := -3*BANK*d.length()/(RADIUS*RADIUS*RADIUS)
		return Vector3(slope*d.x,1,slope*d.y).normalized()
	var z := d.y*side
	return Vector3(bank_height(d.x-1,z)-bank_height(d.x+1,z),2,side*(bank_height(d.x,z-1)-bank_height(d.x,z+1))).normalized()

func set_rise(progress: float) -> void:
	position.y = lerpf(SUBMERGED,grade,progress)

func build(origin: Vector2, direction: float, deck: float, stone: Material) -> void:
	mouth = origin
	side = direction
	grade = deck
	position = Vector3(origin.x,SUBMERGED,origin.y)
	rotation.y = PI if side<0 else 0.0
	material_override = stone
	broken_mesh = _geometry(false)
	mesh = _geometry(true) if side>0 else null

func _geometry(whole: bool, solid_rim := false) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Radial masonry with dark joints and a lighter coping around the rim.
	for sector in (SECTORS*2 if whole else SECTORS):
		var a := PI*sector/SECTORS
		var b := PI*(sector+1)/SECTORS
		var shade := 0.93+0.06*sin(floorf(sector/6.0)*73)
		for ring in RINGS:
			var color := Color(1,0.97,0.91)*shade
			if ring==RINGS-1:
				color = Color(1.32,1.19,0.95)
			elif ring in [15,31,43]:
				color = Color(0.51,0.43,0.38)
			surface.set_color(color)
			var p := _vertex(a,ring,whole)
			var q := _vertex(b,ring,whole)
			var u := _vertex(a,ring+1,whole)
			var v := _vertex(b,ring+1,whole)
			surface.add_vertex(p)
			surface.add_vertex(u)
			surface.add_vertex(v)
			if ring>0:
				surface.add_vertex(p)
				surface.add_vertex(v)
				surface.add_vertex(q)
		var left := _vertex(a,RINGS,whole)
		var right := _vertex(b,RINGS,whole)
		_wall(surface,left,right,shade,solid_rim or not whole)
	if not whole:
		# Broken lip sits above a shallow dark fissure. The riding plane
		# stays continuous, including where larger chips have come away.
		for i in range(-RINGS,RINGS):
			var x := RADIUS*i/RINGS
			var next := RADIUS*(i+1)/RINGS
			var a := _lip(x)
			var b := _lip(next)
			var p := Vector3(x,-0.24,0)
			var q := Vector3(next,-0.24,0)
			surface.set_color(Color(0.22,0.17,0.14))
			for v in [p,q,a,a,q,b]:
				surface.add_vertex(v)
			_wall(surface,a,b,0.5,true)
	surface.generate_normals()
	return surface.commit()

func _lip(x: float) -> Vector3:
	var t := x*side
	var chip := pow(absf(sin(t*1.32+0.7)),10)
	var cut := 0.22+0.18*sin(t*2.7)+chip*1.15
	return Vector3(x,-0.05-0.14*chip,cut)

func _vertex(angle: float, ring: int, whole: bool) -> Vector3:
	var r := RADIUS*ring/RINGS
	var x := cos(angle)*r
	var z := sin(angle)*r
	if whole:
		return Vector3(x,BANK*pow(r/RADIUS,3),z)
	var lip := _lip(x)
	var edge := 1.0-smoothstep(0,3,z)
	return Vector3(x,bank_height(x*side,z)+lip.y*edge,z+lip.z*edge)

func _wall(surface: SurfaceTool, a: Vector3, b: Vector3, shade: float, solid: bool) -> void:
	var bottom_a := Vector3(a.x,SUBMERGED,a.z)
	var bottom_b := Vector3(b.x,SUBMERGED,b.z)
	surface.set_color(Color(0.74,0.69,0.63)*shade)
	for v in [a,bottom_a,b,b,bottom_a,bottom_b]:
		surface.add_vertex(v)
		if solid:
			walls.append(v-Vector3.UP*0.4)

func separate(center: float, offset: float) -> void:
	split = true
	mesh = broken_mesh
	mouth.y = center+side*offset
	position.z = mouth.y

func activate(terrain: TerrainManager) -> void:
	set_rise(1)
	_add_walls()
	var route := Carve.new(mouth+Vector2.RIGHT*72,mouth-Vector2.RIGHT*72,side*61)
	route.bank = bank_height
	wind = Tunnel.new()
	add_child(wind)
	wind.add_to_group("causeway_wind")
	wind.build(terrain,route,grade,12)

func _add_walls() -> void:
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
