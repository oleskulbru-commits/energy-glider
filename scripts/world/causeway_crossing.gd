extends RefCounted

# Local +Z follows the broken stone from its hinge to its tip.
const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")
const SHIFT := 8.0
const CLEARANCE := 8.0
var rim_height := 0.0
var seat := 0.0
const SETTLE := 0.65
var bridge: bool
var center: float
var peak := 0.0
var gap := 0.0
var skew := 0.0
var length_m: float
var radius: float
var flat: float
var floor_y: float
var start: Vector2
var forward: Vector2
var lateral: Vector2
var parts: Array[MeshInstance3D] = []
var winds: Array[Tunnel] = []
var elapsed := 0.0
var lower_axis: Vector2
var lower_radius: float
var cuts: Vector2

func _init(span, lower, elevated: bool, grade: float, bearing_height := 0.0) -> void:
	rim_height = bearing_height
	bridge = elevated
	cuts = span.cuts
	floor_y = grade
	start = span.start
	forward = span.axis
	lateral = Vector2(forward.y,-forward.x)
	length_m = span.length_m
	radius = span.radius
	flat = span.deck_radius
	lower_axis = lower.axis
	lower_radius = lower.radius
	var cross := forward.cross(lower_axis)
	center = (lower.start-start).cross(lower_axis)/cross
	skew = -lateral.cross(lower_axis)/cross
	if bridge:
		# Measure to the two edges of the flat riding face along the upper shaft.
		seat = lower.deck_radius/absf(cross)
		peak = 2.0*radius+rim_height+CLEARANCE
	else:
		gap = lower_radius/absf(cross)

func _shift(z: float) -> float:
	return 0.0 if bridge or z<center else SHIFT*clampf((length_m-z)/(length_m-center-gap),0,1)

func _lift(z: float) -> float:
	return peak*minf(z/center,(length_m-z)/(length_m-center))

# Align the fracture and both bearing lines with the lower road, fading
# the skew back to the original mitre at each outer end.
func _skew_weight(z: float) -> float:
	return clampf(minf(z/(center-seat),(length_m-z)/(length_m-center-seat)),0,1)

func _soffit(z: float) -> float:
	var distance := absf(z-center)
	if distance<=seat:
		return rim_height+CLEARANCE*(1.0-distance/seat)
	var run := (center if z<center else length_m-center)-seat
	return lerpf(rim_height,-2.0*radius,(distance-seat)/run)

func _along(d: Vector2) -> float:
	var z := d.dot(forward)
	var x := d.dot(lateral)
	if bridge:
		var local := z-skew*x
		if local<center-seat:
			return (z-cuts.x*x)*(center-seat)/(center-seat+(skew-cuts.x)*x)
		if local>center+seat:
			var run := length_m-center-seat
			return center+seat+(local-center-seat)*run/(run+(cuts.y-skew)*x)
		return local
	if z<center:
		return (z-cuts.x*x)*center/(center-cuts.x*x)
	return center+(z-center)*(length_m-center)/(length_m-center+cuts.y*x)

func height(point: Vector2, rider_y: float) -> float:
	var d := point-start
	var z := _along(d)
	var x := d.dot(lateral)
	if z< -0.002 or z>length_m+0.002 or absf(x-_shift(z))>flat:
		return -INF
	if not bridge and absf(d.dot(forward)-center-skew*x)<gap*0.75:
		return -INF
	var top := floor_y+_lift(z)
	# A rider underneath the bridge must continue sampling the lower road.
	return top if top<=rider_y+2.0 else -INF

func normal(point: Vector2) -> Vector3:
	var d := point-start
	var dx := _lift(_along(d-Vector2.RIGHT))-_lift(_along(d+Vector2.RIGHT))
	var dz := _lift(_along(d-Vector2.DOWN))-_lift(_along(d+Vector2.DOWN))
	return Vector3(dx,2,dz).normalized()

func _bounds(second: bool) -> Vector2:
	return Vector2(center+gap,length_m) if second else Vector2(0,center-gap)

func _hull(span, second: bool) -> void:
	var ends := _bounds(second)
	if bridge:
		var edge := center+(seat if second else -seat)
		_hull_section(span,second,ends.x,edge)
		_hull_section(span,second,edge,ends.y)
	else:
		_hull_section(span,second,ends.x,ends.y)

func _hull_section(span,second: bool,a: float,b: float) -> void:
	var points := PackedVector3Array()
	for z in [a,b]:
		var top := floor_y+_lift(z)
		var inner: bool = z>0 and z<length_m
		for sign_x in [-1.0,1.0]:
			for v in [Vector2(flat,-0.15),Vector2(radius,flat-radius),Vector2(radius,-2*radius)]:
				var x: float = sign_x*v.x+_shift(z)
				var y: float = top+v.y
				if v.y < -radius:
					y = floor_y+_soffit(z) if bridge else -130
				var cut := skew if inner else (cuts.y if second else cuts.x)
				points.append(Vector3(x,y,z+cut*x))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	var collider := CollisionShape3D.new()
	collider.shape = shape
	span.rubble.add_child(collider)

# Retain the same block scale and grain as unbroken stone. Cut the last
# ring obliquely against the other pillar and chip its individual corners.
func _stone(course, span, second: bool) -> ArrayMesh:
	var ends := _bounds(second)
	var size := ends.y-ends.x
	var original: ArrayMesh = course._monolith(size,radius,true,1,(seat if second else size-seat) if bridge else -1.0)
	var arrays := original.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in vertices.size():
		var v := vertices[i]
		var z := ends.x+v.y
		var distance := v.y if second else size-v.y
		var x := v.x+_shift(z)
		var weight := 1.0-smoothstep(0.0,minf(size,72.0),distance)
		var chip := 0.25+1.8*absf(sin(v.x*0.71+v.z*0.38))
		if bridge:
			# Matching fracture faces meet under the chipped riding surface.
			weight = 1.0-smoothstep(0.0,seat,distance)
			chip = (0.45 if v.z < -flat*0.95 else 0.04)+(1 if second else -1)*1.2*sin(v.x*0.62)
		var cut := (0.0 if bridge else skew*x)+chip*(1 if second else -1)
		var tint := colors[i]
		if distance<1.0:
			tint = tint.darkened(0.35)
		mesh.set_color(tint)
		var end_cut: float = span.fit_vertex(v,v.y,size,not second,second)
		var y := _lift(z)-radius-v.z
		if bridge:
			var outer := cuts.y if second else cuts.x
			var old_cut := outer*x*distance/size
			end_cut += lerpf(outer,skew,_skew_weight(z))*x-old_cut
			# Only adjust the lower courses. Keep the riding surface unchanged.
			y += (_soffit(z)-(_lift(z)-2*radius))*clampf(v.z/flat,0,1)
		mesh.add_vertex(Vector3(x,y,z+weight*cut+end_cut))
	mesh.set_smooth_group(-1)
	mesh.generate_normals()
	return mesh.commit()

func _wind(course, a: float, b: float) -> void:
	var from := start+forward*a+lateral*_shift(a)
	var to := start+forward*b+lateral*_shift(b)
	var tunnel := Tunnel.new()
	course.add_child(tunnel)
	tunnel.add_to_group("causeway_wind")
	tunnel.build(course.terrain,Tunnel.Route.new(from,to),floor_y+_lift(a),flat,_lift(b)-_lift(a))
	winds.append(tunnel)

func _debris(course, span, silent: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 152 if bridge else 151
	for second in [false,true]:
		var z := center+(gap if second else -gap)
		var at := Vector3(_shift(z),floor_y+peak,z)
		# Keep the riding line clear. The broken faces leave dark fragments
		# and lighter chips along the shoulders.
		for i in 18:
			var chip := MeshInstance3D.new()
			var r := rng.randf_range(0.24,1.15)
			chip.mesh = course._monolith(r*2.7,r)
			chip.material_override = course.stone
			var x := (1 if i%2 else -1)*rng.randf_range(flat*0.66,flat)
			var dz := rng.randf_range(0,5)*(1 if second else -1)
			chip.position = at+Vector3(x,-0.35*r,dz+skew*(x+at.x))
			chip.rotation = Vector3(rng.randf_range(-1,1),rng.randf_range(-3,3),1.2)
			span.add_child(chip)
		if not silent:
			var dust: CPUParticles3D = course._plume(span,at)
			dust.amount = 210
			dust.restart()
			var chips: CPUParticles3D = course._plume(span,at)
			chips.amount = 38
			chips.mesh = course._monolith(1.7,0.8)
			chips.material_override = course.stone
			chips.angular_velocity_min = -340
			chips.angular_velocity_max = 340
			chips.initial_velocity_min = 9
			chips.initial_velocity_max = 26
			chips.gravity = Vector3.DOWN*24
			chips.restart()
	if silent:
		return
	var crack := AudioStreamPlayer3D.new()
	crack.stream = course.CRASH
	crack.bus = &"SFX"
	crack.pitch_scale = 1.45
	crack.unit_size = 120
	crack.position = Vector3(0,floor_y+peak,center)
	span.add_child(crack)
	crack.finished.connect(crack.queue_free)
	crack.play()

func fracture(course, span, silent: bool) -> void:
	span.shaft.hide()
	for second in [false,true]:
		var piece := MeshInstance3D.new()
		piece.mesh = _stone(course,span,second)
		piece.material_override = course.stone
		span.add_child(piece)
		parts.append(piece)
	_debris(course,span,silent)
	settle(SETTLE if silent else 0.0)

func settle(delta: float) -> bool:
	elapsed = minf(SETTLE,elapsed+delta)
	var remaining := 1.0-smoothstep(0,SETTLE,elapsed)
	var tip := parts[1]
	parts[0].position.y = floor_y
	tip.position = Vector3(0,floor_y,0)
	# Pivot the detached half down around the fracture. At impact the
	# halves are collinear. The anchored half stays where it struck.
	var b := Basis.IDENTITY
	if bridge:
		b.z.y = remaining*(peak/center+peak/(length_m-center))
		b.x.y = -skew*b.z.y
		tip.position.y -= b.z.y*center
	else:
		b.z.x = remaining*SHIFT/(length_m-center-gap)
		tip.position.x = -b.z.x*length_m
	tip.basis = b
	return elapsed>=SETTLE

func finish(course, span) -> void:
	for second in [false,true]:
		_hull(span,second)
		var ends := _bounds(second)
		_wind(course,ends.x,ends.y)
	span.rubble.collision_mask = 0
	span.rubble.collision_layer = 16
	span.rubble.physics_material_override = PhysicsMaterial.new()
	span.rubble.physics_material_override.friction = 0.0
	span.wind = winds[0]
