extends "res://scripts/test/terraforming/kit.gd"

## A six-frequency icosahedral roof. Cache each joint once so the displaced
## struts and the remaining pieces of glass share the same rupture line.
const Kit := preload("res://scripts/test/terraforming/kit.gd")
const Nursery := preload("res://scripts/test/terraforming/nursery.gd")
const R := 30.0
const N := 6
const CURB := 2.55
const GLASS := Color("568790")
var windows := Kit.new()
var joints := {}
var links := {}
var broken: Array[Vector3] = []


func build(layout: Site) -> void:
	begin(layout, 3683)
	site.family = Site.DOME
	windows.begin(layout, 0)
	foundation()
	roof()
	if version == 2:
		transform = Transform3D(Basis.IDENTITY, Vector3.DOWN * 1.14)
	airlock()
	transform = Transform3D.IDENTITY
	garden()
	_irrigation()
	weather_foundation()
	finish("Conservatory")
	windows.finish(Site.GLASS)


func ring(angle: float) -> Vector3:
	return Vector3(sin(angle), 0, cos(angle))


func foundation() -> void:
	# The two pressure seals follow the original equator, below the fallen ribs.
	for i in 30:
		var dir := ring(i*TAU/30.0)
		var a := dir*R
		var b := ring((i+1)*TAU/30.0)*R
		var outward := (a+b).normalized()
		var tint := IVORY.lerp(STEEL,roll(0.04,0.36))
		var top := CURB
		if buckle(outward) > 0.48:
			top *= roll(0.28,0.61)
		beam(a+UP*(top-2.0), b+UP*(top-2.0), 1.05,4.0, Color("847263"),UP,STONE)
		beam(a+UP*top, b+UP*top, 1.36,0.34, DARK)
		beam(a+UP*(top+0.18), b+UP*(top+0.18), 1.45,0.12, STEEL)
		var face := (a+b)*0.5 + outward*0.61
		var axes := Basis(UP, (i+0.5)*TAU/30.0)
		# Pour the outward anchor at a seam. Failed bays leave their
		# reinforcement cage exposed and a loose facing slab below it.
		if outward.z < 0.89 and i%2 == 0:
			var footing := a+dir*0.58
			if buckle(dir) > 0.26 or (i+version*2)%10 == 6:
				var lower := ground(footing.x,footing.z)
				for u: float in [-0.36,0.36]:
					var toe := lower+axes.x*u+dir*1.12
					var lip := footing+axes.x*u+UP*(top-0.32)
					sweep([toe-UP*0.46,toe+UP*0.21,lip+dir*0.27,lip-dir*0.46],
							[0.075,0.075,0.075,0.075],RUST,6)
				var outer := lower+dir*2.12
				var edge := ground(outer.x,outer.z)
				beam(edge-UP*0.11,lower+UP*0.77,1.51,0.38,Color("987861"),UP,STONE)
			else:
				fitting(&"ring_anchor",footing,Basis(UP,i*TAU/30))
		for k in 3:
			var center := face + axes.x * (k-1)*1.82 + UP*(top-1.04)
			box(center,Vector3(1.76,1.46,0.15), tint,axes)
			box(center+outward*0.082+UP*0.41,Vector3(1.76,0.21,0.05), SEA,axes)
			if k==1 and i%2==0:
				for j in 5:
					box(center+outward*0.11-UP*(0.45-j*0.095),Vector3(1.13,0.048,0.09), DARK,axes)
		for side: int in [-1,1]:
			var base := a + UP*(top-0.15) + dir*side*0.47
			beam(base, a + dir*side*1.65-UP, 0.58,0.57, STEEL, dir.cross(UP))
			beam(base, base.lerp(a + dir*side*1.65-UP,0.27), 0.63,0.62,GOLD, dir.cross(UP))


func roof() -> void:
	for i in 5:
		var phi := i*TAU/5.0
		var a := (ring(phi)*2.0 + UP).normalized()
		var b := (ring(phi+TAU/5.0)*2.0 + UP).normalized()
		var c := (ring(phi+PI/5.0)*2.0 - UP).normalized()
		var d := (ring(phi-PI/5.0)*2.0 - UP).normalized()
		facet(UP, a, b)
		facet(a, c, b)
		facet(a, d, c)
	# A few deglazed bays still hang from the surviving hinge, folding
	# inwards under their own weight. Their torn cables terminate on the ribs.
	var hinge_points := PackedVector3Array()
	for p: Vector3 in broken:
		if hinge_points.size() < 5 and p.y > 8 and p.z > -4:
			var clear := true
			for other in hinge_points:
				if p.distance_squared_to(other)<37.0:
					clear = false
					break
			if clear:
				hinge_points.append(p)
				var outward := (p-UP*CURB).normalized()
				var tangent := (UP if absf(outward.y) < 0.999 else Vector3.RIGHT).cross(outward).normalized()
				var low := p-UP*5.16-outward*1.31+tangent*0.89
				var corner := p+tangent*3.14-UP*3.23-outward*0.77
				beam(p,low,0.21,0.33,IVORY,tangent)
				beam(low,corner,0.15,0.21,STEEL,outward)
				cable(p,corner,0.68,0.068,BLACK)
				pane(p,low,low.lerp(corner,0.47),GLASS)
		if p.y > 5.0 and rng.randf()<0.23:
			var q := p + Vector3(roll(-1.7,1.7), -roll(2.1, minf(p.y-0.6,8.8)), roll(-0.8,1.6))
			cable(p,q,1.0,0.043,BLACK,0.49)
			rod(q,q-UP*0.3,0.072,GOLD,6)


func facet(a: Vector3,b: Vector3,c: Vector3) -> void:
	var ab := (b-a)/N
	var ac := (c-a)/N
	for i in N:
		for j in N-i:
			var p := a + ab*i + ac*j
			cell(p,p+ab,p+ac)
			if i+j+1<N:
				cell(p+ab,p+ab+ac,p+ac)


func buckle(n: Vector3) -> float:
	# Tilt the fault away from the entrance or crush the crown inwards.
	match version:
		1:
			return smoothstep(0.25, 0.89, n.dot(Vector3(-0.69, 0.61, 0.39)))
		2:
			return smoothstep(0.09, 0.94, n.dot(Vector3(0.26, 0.91, 0.31)))
	return smoothstep(0.19, 0.91, n.dot(Vector3(0.73, 0.55, 0.41)))


func joint(n: Vector3) -> Vector3:
	var key := Vector3i((n*1000).round())
	if joints.has(key):
		return joints[key]
	var collapse := buckle(n) * smoothstep(0.01,0.43,n.y)
	var p := UP*CURB + n*R
	if version == 2:
		p.y = CURB + n.y * (16.0 - 7.2 * n.x)
		p -= Vector3(3.5, minf(9.8, p.y - 1.0), 3.1) * collapse
	elif version == 1:
		p += Vector3(6.8, -minf(19.0, n.y * R + 1.3), -4.1) * collapse
	else:
		p -= Vector3(6.6, minf(18.5, n.y * R + 1.3), 2.8) * collapse
	p += Vector3(roll(-1.9,1.9),roll(-2.3,2.3),roll(-1.8,1.8))*collapse
	p.y = maxf(0.68,p.y)
	joints[key] = p
	return p


func cell(va: Vector3,vb: Vector3,vc: Vector3) -> void:
	if (va+vb+vc).y < 0.01:
		return
	var n := (va+vb+vc).normalized()
	var a := joint(va.normalized())
	var b := joint(vb.normalized())
	var c := joint(vc.normalized())
	var collapse := buckle(n)
	if collapse > 0.90 or (collapse > 0.59 and rng.randf() < 0.32) or (version == 1 and n.y > 0.81):
		return
	rib(a,b)
	rib(b,c)
	rib(c,a)
	var tone := GLASS.lerp(Color("9bbbba"),roll(0,0.86))
	# Preserve intact groups on the sheltered side. The failure travels
	# across neighbouring bays towards the buckle.
	var breakage: float = [0.095, 0.72, 0.18][version] + 0.15*smoothstep(0.18,0.66,n.x)
	if collapse > 0.55 or rng.randf() < breakage + 0.53 * collapse:
		if rng.randf() < (0.35 if version == 1 else 0.65):
			shard(a,b,c,tone)
		if rng.randf() < (0.11 if version == 1 else 0.23):
			shard(b,c,a,tone)
		if collapse > 0.45 or (version == 1 and n.y > 0.69):
			broken.append(a)
		return
	pane(a,b,c,tone)


func rib(a: Vector3,b: Vector3) -> void:
	var key := AABB(a,Vector3.ZERO).expand(b)
	if links.has(key):
		return
	links[key] = true
	var out := ((a+b)*0.5-UP*CURB).normalized()
	var col := IVORY.lerp(STEEL,roll(0.0,0.41))
	beam(a,b,0.16,0.42,DARK,out)
	beam(a+out*0.21,b+out*0.21,0.29,0.105,col,out)
	beam(a-out*0.16,b-out*0.16,0.22,0.073,STEEL,out)
	for p: Vector3 in [a,b]:
		if links.has(p):
			continue
		links[p]=true
		var face := (p-UP*CURB).normalized()
		rod(p-face*0.35,p+face*0.31,0.41,DARK,6)
		rod(p+face*0.31,p+face*0.42,0.345,col,6,PAINT)
		rod(p+face*0.42,p+face*0.51,0.142,GOLD if rng.randf()<0.38 else STEEL,6)


func pane(a: Vector3, b: Vector3, c: Vector3, tone: Color) -> void:
	var normal := (b-a).cross(c-a).normalized()
	var k := windows.vertices.size()
	windows.point(a,normal,Vector2.ZERO,tone,0)
	windows.point(b,normal,Vector2(1,0),tone,0)
	windows.point(c,normal,Vector2(0,1),tone,0)
	# UV remains barycentric for the edge seal. UV2 is glass in metres.
	var tangent := a.direction_to(b)
	windows.tags[k] = Vector2.ZERO
	windows.tags[k+1] = Vector2(a.distance_to(b), 0)
	windows.tags[k+2] = Vector2((c-a).dot(tangent), (c-a).dot(normal.cross(tangent)))
	windows.triangle(k,k+1,k+2)


func shard(a: Vector3, b: Vector3, c: Vector3, tone: Color) -> void:
	var prev := a
	for i in range(1,7):
		var edge := a.lerp(b,i/6.0)
		var tip := edge.lerp(c, roll(0.065,0.31)) if i<6 else b
		if i<6:
			pane(prev,edge,tip,tone)
		if i>1:
			pane(prev,a.lerp(b,(i-1)/6.0),edge,tone)
		beam(prev,tip,0.026,0.033, Color("d5dfd4"))
		prev = tip



func airlock() -> void:
	# Collapsed vestibule, with the inner shutter still visible.
	var origin_z := R+2.45
	fitting(&"lock", Vector3(0,0,origin_z))
	fitting(&"extractor_%d" % version, Vector3(1.63,5.26,origin_z-1.74))
	for j in 9:
		box(Vector3((j-4)*0.60,5.47,origin_z+2.005),Vector3(0.47,0.29,0.04),DARK)
		for k in 3:
			box(Vector3((j-4)*0.60,5.38+k*0.09,origin_z+2.03),Vector3(0.46,0.03,0.05),STEEL)
	var door := Vector3(0,0,R+6.12)
	box(door+UP*1.6, Vector3(4.24,4.0,0.31),Color("100f15"),Basis.IDENTITY,IRON)
	for side: int in [-1,1]:
		var at := door + Vector3(side*2.86,1.78,0)
		box(at, Vector3(1.69,5.15,1.32),IVORY)
		box(at + Vector3(0,1.41,0.68),Vector3(1.7,1.06,0.08),GOLD)
		box(at + Vector3(-side*0.57,0,0.7),Vector3(0.22,4.79,0.25),DARK)
		# Louvered return, recessed seal and captive shutter rollers.
		var vent := at + Vector3(0.08*side,-0.5,0.64)
		cover(vent,Vector2(0.94,1.26),0.109,STEEL)
		for j in 7:
			var lip := vent + Vector3(0,-0.44+j*0.145,0.12)
			box(lip,Vector3(0.72,0.092,0.06),BLACK)
			box(lip+Vector3(0,0.04,0.036),Vector3(0.75,0.042,0.12),IVORY,Basis(Vector3.RIGHT,0.39))
		var rail := at + Vector3(-side*0.57,0,0.831)
		box(rail,Vector3(0.105,4.71,0.06),STEEL)
		for y: float in [-1.21,0.13,1.38]:
			var lock := rail+UP*y
			cover(lock, Vector2(0.35,0.42),0.12,DARK)
			rod(lock+Vector3.BACK*0.11,lock+Vector3.BACK*0.18,0.09,GOLD,6)
		cover(at+Vector3(side*0.08,0.46,0.65),Vector2(0.94,0.42),0.096,SEA)
		box(at+Vector3(side*0.08,0.46,0.76),Vector3(0.58,0.092,0.044),DARK)
	# The shutter has pulled out of one rail. Its severed feed runs into the sand.
	for j in 12:
		var warp := pow(j/11.0,3)
		var a := door+Vector3(-2.04,3.54-0.232*j,0.27+0.34*warp)
		var b := door+Vector3(2.04,3.54-float([0.165,0.098,0.256][version])*j,0.27+0.34*warp*version)
		beam(a,b,0.132,0.188,STEEL if j<11 else DARK)
		if j==11:
			for stripe in 8:
				var p := a.lerp(b,stripe/8.0+0.06)+Vector3.BACK*0.086
				beam(p-Vector3(0.17,0.035,0),p+Vector3(0.17,0.035,0),0.04,0.098,GOLD)
	for x: float in [0.55,0.77,1.64]:
		var p := door+Vector3(x,1.97,0.183)
		cable(p,p+Vector3(-0.18,-roll(0.82,1.48),0.13),0.21,0.034,DARK,0.12)
	var lug := door+Vector3(3.55,4.43,0.57)
	var end := ground(6.0,39.5) - transform.origin
	sweep([lug,lug+Vector3(0.96,-0.31,0.11),lug+Vector3(1.39,-1.22,0.13),
		ground(4.85,37.47)-transform.origin+UP*0.33,ground(5.0,37.88)-transform.origin+UP*0.14,end+UP*0.09,
		ground(8.2,40.1)-transform.origin-UP*0.3],[0.14,0.14,0.134,0.134,0.139,0.127,0.13],BLACK,10)
	for k in 2:
		var top := door + Vector3(-2.84+k*0.56,4.81,-2.05)
		sweep([top,top+UP*1.0,top+Vector3(0,1.35,-0.24),
			top+Vector3(0,1.35,-3.45),top+Vector3(0,0,-3.84)],
			[0.19,0.18,0.18,0.18,0.19],STEEL,10)
		rod(top,top+UP*0.47,0.23,DARK,10)
		rod(top+UP*0.47,top+UP*0.67,0.20,GOLD,10,PAINT)
	fitting(&"airlock_arch",door)
	box(door+Vector3(0,4.34,0.63),Vector3(5.31,1.26,0.79),DARK)
	fitting(&"eden_lock",door+Vector3(0,4.34,1.0))
	var unit := "%02d" % [3, 8, 17][version]
	stencil(door+Vector3(0,3.884,1.179),Basis.IDENTITY,"BIOSPHERE COMPLEX",0.227,IVORY)
	stencil(door+Vector3(3.11,3.17,0.74),Basis.IDENTITY,unit,0.71,BLACK)
	# Stub of the water manifold attached to the western face.
	for i in 3:
		var p := Vector3(-6.1-i*2.52,0,31.85-i*0.61)
		fitting(&"cistern",p)
		cable(p+UP*5.47,Vector3(-4.1,4.76,R+1.68),0.49,0.075,DARK)
		var q := p+Vector3(0,1.39,1.58)
		rod(q, q-UP*2.42,0.22,STEEL,10)
		rod(q,p+UP*1.39,0.25,GOLD,10,PAINT)
		var bottom := q+UP*0.2
		var elbow := bottom+UP*(3.54-i*0.49)
		sweep([bottom,elbow,elbow+Vector3(0,0.2,-0.18),elbow+Vector3(0,0.2,-0.62)],
			[0.088,0.088,0.088,0.088],STEEL,9)
		for j in 4:
			var mount := bottom+UP*(j*0.72)
			rod(mount,mount+UP*0.125,0.13,DARK,9)
		rod(p+UP*5.56,p+UP*5.64,0.36,STEEL,10)
		# Sight glass, protective rails and clamp rings on the water bottles.
		var gauge := p+Vector3(-0.66,2.15,1.03)
		var face := Basis(UP,-0.57)
		cover(gauge,Vector2(0.37,1.58),0.116,DARK,face)
		box(gauge+face.z*0.12,Vector3(0.139,1.21,0.06),SEA,face)
		for h in [-0.56,0.0,0.56]:
			box(gauge+face.z*0.17+UP*h,Vector3(0.31,0.061,0.066),GOLD,face)
		for h in [0.69,4.78]:
			var latch := p+Vector3(0.67,h,1.025)
			cover(latch,Vector2(0.44,0.36),0.14,STEEL,Basis(UP,0.57))
			rod(latch+Vector3(0.056,0,0.111),latch+Vector3(0.107,0,0.184),0.084,DARK,6)
	# A folded section in front of the breach, still held together at two hubs.
	# Terrain samples below are already in site coordinates, including on
	# the sunken lock. Lower the manufactured parts only.
	transform = Transform3D.IDENTITY
	var hinge := ground(11,33.5)+UP*1.86
	var valley := ground(14.1,34.2)+UP*0.31
	var hub := ground(17.4,30.4)+UP*2.66
	var a0 := ground(6,31)
	var a1 := ground(8.5,36.8)
	var a2 := ground(18.8,35.36)
	var a3 := ground(22.36,27.5)
	for pair in [[a0,a1],[a1,valley],[valley,hub],[hub,a0]]:
		rib(hinge,pair[0])
		rib(pair[0],pair[1])
		shard(pair[0],hinge,pair[1],GLASS)
	for pair in [[a2,valley],[a3,a2],[valley,a3]]:
		rib(hub,pair[0])
		rib(pair[0],pair[1])
		pane(hub,pair[0],pair[1],GLASS)
	cable(hinge,valley,0.70,0.057,BLACK)
	for j in 9:
		var center := Vector3(roll(5,23) * (-1.0 if version == 1 else 1.0),0,roll(14,26))
		var dir := ring(roll(-0.11,0.43))
		var a := ground(center.x,center.z)
		var b := a+dir*roll(4.1,10.2)
		b.y = ground(b.x,b.z).y + 0.03
		var tip := (a+b)*0.5+UP*roll(0.36,2.42) + Vector3.RIGHT*roll(-1.1,1.1)
		beam(a-UP*0.6,tip,0.22,0.37,IVORY)
		beam(tip,b,0.17,0.27,STEEL)
		pane(a,tip,b,GLASS)


func garden() -> void:
	var plants := Nursery.new()
	plants.begin(site, 781)
	for x in [-17,-9,0,8,16]:
		for z in [-12,-4,4,12]:
			var p := ground(x,z)
			box(p,Vector3(5.65,0.75,6.83),DARK)
			box(p+UP*0.32, Vector3(5.46,0.23,6.67),Color("663b27"),Basis.IDENTITY,STONE)
			var crown: int = [16,-17,8][version]
			if x == crown and z == 12:
				plants.skeleton(p, -1.0 if x < 0 else 1.0)
			else:
				plants.snag(p, roll(0.42, 0.97) - version * 0.095, rng.randf() < 0.22 + version * 0.16)
	plants.finish("Fallow beds")


func _irrigation() -> void:
	# Pick actual surviving frame hubs. The low end of the platform has
	# torn loose and its feed hose still reaches the buried nursery beds.
	var side := -1.0 if version == 1 else 1.0
	var start := Vector3(-4*side,9.43-1.56*version,17.2)
	var frame := Basis(UP,PI if side<0 else 0.0)*Basis(Vector3.BACK,-0.32-0.16*version)
	fitting(&"gallery_drop",start,frame)
	fitting(&"irrigator",start+frame*Vector3(2.31,-0.56,0),frame)
	site.failures.append(start+frame.x*5.3)
	for pin: Vector3 in [Vector3(0,0,-1.12), Vector3(0,0,1.12),Vector3(5.23,0,1.12)]:
		var eye := start + frame*pin
		var nearest := Vector3.INF
		for key in links:
			if key is Vector3 and key.y > eye.y+1.0 and eye.distance_squared_to(key)<eye.distance_squared_to(nearest):
				nearest = key
		if nearest.is_finite():
			rod(eye,nearest,0.085,STEEL,6)
	for s: float in [-1.0,1.0]:
		var a := start+frame*Vector3(2.31+s*1.5,-1.38,0)
		cable(a,ground(a.x+s*3,13.2),1.4,0.112,Color("425941"),s*1.44)
	for x in [-9,0,8]:
		var pipe := ground(x,15.08)+UP*0.71
		fitting(&"irrigator",pipe,Basis(Vector3.BACK,0.029*x))



func weather_foundation() -> void:
	var sand := site.bed
	sand._rng.seed = rng.seed
	for i in 19:
		var theta := TAU * i / 19.0 + roll(-0.09, 0.09)
		var normal := ring(theta)
		var along := normal.rotated(UP, PI * 0.5)
		var heel := normal * roll(29.8, 30.9)
		# Bank behind the collapsed ribs. Keep the airlock sill and sight
		# glasses readable instead of surrounding the whole dome with humps.
		var leeward := smoothstep(-0.36, 0.92, normal.x)
		var drift := roll(0.18, 0.72) + 0.13 * version + leeward * (0.41 + 0.73*version)
		if normal.z < 0.89:
			var wind := Vector3(0.96,0,0.28)
			var shelter := smoothstep(-0.56,0.79,normal.dot(wind))
			var length := roll(13.0,24.0)
			# Narrow windward scoops expose the anchor shoes. Dune tails
			# point away from the lee of the ring, including behind the breach.
			sand.bank(heel+normal*shelter,wind,length,7.1+drift*3.8,drift*(0.32+0.68*shelter))
		# Loose panes slide down the rim and catch in the sand.
		for j in 4:
			var p := heel + normal * roll(1.2, 4.65) + along * roll(-3.9, 3.9)
			var anchor := ground(p.x, p.z)
			var tip := anchor + normal * roll(-0.5, 0.73) + UP * roll(0.11, 0.54)
			var a := anchor - along * roll(0.3, 0.86) - UP * 0.12
			var b := anchor + along * roll(0.27, 1.16) - UP * 0.08
			pane(a, tip, b, GLASS)
			beam(a, tip, 0.037, 0.039, STEEL)
	for edge: int in [-1, 1]:
		var mouth := Vector3(edge * 4.5, 0, 35.25)
		sand.bank(mouth, Vector3(0.96,0,0.28), 10.7, 7.8, (0.49+0.18*version)*(1.0 if edge>0 else 0.42))
	if version == 2:
		sand.bank(Vector3(5.4, 0, 34.1), Vector3.RIGHT, 16.4, 12.6, 1.51)
		sand.bank(Vector3(15.9, 0, 20), Vector3.RIGHT, 33.0, 19.6, 3.48)
		sand.bank(Vector3(-12, 0, 9), Vector3.FORWARD, 39.0, 23.2, 3.4)
	sand.bank(Vector3(15.2,0,32.3),Vector3(1,0,0.32),21.0,10.3,0.74+version*0.61)
	site.parts[Site.SAND] = sand.arrays()
