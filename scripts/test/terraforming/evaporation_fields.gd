extends "res://scripts/test/terraforming/waterworks.gd"

## Evaporation terraces. Civil works follow a survey grid. The old lake
## bottom cuts through the deposit, burying sections of bank and channel.
const BRINE := [Color("709896"), Color("91a89c"), Color("839a9c"), Color("c69270"),
		Color("b79073"), Color("b0a890"), Color("87a49f")]
const CHALK := Color("f1e5cd")
const SALT := Color("d8c7b0")
var erosion := FastNoiseLite.new()


func build(layout: Site) -> void:
	begin(layout, 57063)
	site.family = Site.SALT
	site.saline = true
	site.waterline = 2.27
	erosion.seed = rng.randi()
	erosion.frequency = 0.059
	for s: float in [-1.0, 1.0]:
		match version:
			0: _terraces(s)
			1: _feeders(s)
			2: _reservoir(s)
	_substation()
	complete()


func _substation() -> void:
	var socket: Vector2 = [Vector2(-35.6, 62), Vector2(54.5, 54), Vector2(37.8, 4.3)][version]
	var foot := ground(socket.x, socket.y) + UP * 0.58
	var facing := Basis(UP, 0.98 if version == 0 else -1.08)
	# The switchgear stands on a dry plinth. A short salt-encrusted
	# service causeway leads back to the inner berm, clear of the lane.
	var inland := RIGHT if version == 0 else -RIGHT
	_bank(foot - inland * 1.6, foot + inland * [11.6, 11.4, 7.65][version], 5.5, 0.74)
	stone.box(foot + facing * Vector3(0,-0.63,0.88), Vector3(7.28,1.38,7.96), SHALE, facing)
	stone.box(foot + facing * Vector3(0,0.08,0.88), Vector3(7.58,0.25,8.2), CEMENT, facing)
	fitting(&"switchhouse",foot,facing)
	site.failures.append(foot + facing * Vector3(1.74, 5.75, 2.06))
	var saddle := foot+facing*Vector3(0,0.55,3.34)
	stone.box(saddle,Vector3(3.7,1.45,2.31),SHALE,facing)
	fitting(&"pump",saddle+UP*0.71,facing)
	stone.fitting(&"halite",foot+facing*Vector3(2.22,0,2.5),facing)
	var outlet := saddle+UP*1.59-facing.x*1.36
	var bend := outlet-facing.x*2.58
	sweep([outlet,bend,bend-facing.x*0.53-UP*0.47,bend-facing.x*0.53-UP*3.1],
			[0.29,0.29,0.29,0.29],OXIDE,10,PAINT)
	for side: float in [-1.0,1.0]:
		var lead := foot+facing*Vector3(1.21*side,7.36,0)
		cable(lead,foot+facing*Vector3(3.22*side,-0.2,-2.95),1.16,0.082,BLACK,1.52*side)


func _terraces(s: float) -> void:
	var lead := -92.0 + roll(-4, 4)
	var start := 24.0 if s < 0 else 29.0
	var depths := [roll(51,65),roll(51,65),roll(51,65)]
	for col in 2:
		var width := roll(41.0, 56.0)
		var z := lead
		for row in 3:
			var depth: float = depths[row]
			var center := Vector3(s*(start+width*0.5),0,z+depth*0.5)
			_bed(center, Vector2(width,depth), 0, BRINE[rng.randi_range(0,BRINE.size()-1)])
			var a := Vector3(start*s,0,z)
			var b := a + RIGHT*width*s
			var c := a + FRONT*depth
			_bank(a,c,roll(2.6,3.4),roll(1.03,1.72))
			_bank(a,b,2.57,roll(0.85,1.45))
			if row == 2:
				_bank(c,c+RIGHT*width*s,2.9,1.02)
			if col == 1:
				_bank(b,b+FRONT*depth,2.3,1.12)
			else:
				_sluice(a+FRONT*(depth-7), s, 0.73, 12+row+int(s)*3)
			z += depth
		start += width
	if s < 0:
		_conduit(Vector3(-22.6,0,62), Vector3(-22.6,0,-80), 0.65)


func _feeders(s: float) -> void:
	var offset := 14.0 if s < 0 else -17.0
	var yaw := s*0.14
	var axis := Basis(UP,yaw)
	var center := Vector3(43*s, 0, 0)
	_bed(center, Vector2(15,202), yaw, BRINE[0], true)
	for edge: float in [-1.0,1.0]:
		var p := center + axis.x*edge*7.37
		_bank(p+axis.z*100,p-axis.z*100,2.5,1.13, true)
	for row in 3:
		var reach := -64.0+61.0*row+offset
		var split := center+axis.z*reach
		var length := roll(56,78)
		var mouth := split+axis.x*s*6.5
		_bed(mouth+axis.x*s*length*0.5, Vector2(length,9.6), yaw, BRINE[row+2], true)
		for edge: float in [-1.0,1.0]:
			var a := mouth + axis.z*4.94*edge
			_bank(a,a+axis.x*s*length,2.2,1.16, true)
		_sluice(split, s, 1.09, 21+row+int(s)*4, yaw)
		if row == 1:
			_conduit(mouth+axis.z*8,mouth+axis.z*8+axis.x*length*s,1.09)
	var pipe_start := center-axis.x*s*11.0
	_conduit(pipe_start+axis.z*85,pipe_start-axis.z*79,1.26 if s < 0 else 0.68)


func _reservoir(s: float) -> void:
	var z := -6.0 if s < 0 else 18.0
	var a := Vector3(s*30,0,z-82)
	var b := Vector3(s*125,0,a.z)
	_bed(Vector3(77.5*s,0,z),Vector2(95,164),0,BRINE[3] if s < 0 else BRINE[0])
	_bank(a,b,5,2.5)
	_bank(b,b+FRONT*164,4,1.42)
	_bank(a+FRONT*164,b+FRONT*164,4.6,2.23)
	_bank(a,a+FRONT*164,6.3,2.21)
	# Raised curtain wall. The broken section and its talus open onto
	# the pan on opposite sides at different points along the route.
	var breach := 12 if s < 0 else 7
	for i in 18:
		var p := a+FRONT*(4.6+i*9.1)
		var distance := absi(i-breach)
		var t := smoothstep(0,4,distance)
		var height := lerpf(1.8, 7.55, t)+roll(-0.62,0.62)
		var yaw := roll(-0.29,0.29)*(1.0-t)
		var lean := s*lerpf(0.7,0.018,t)*roll(-1,1)
		var basis := Basis(UP,yaw)*Basis(FRONT,lean)
		var wall := ground(p.x,p.z)
		var shell := stone.indices.size()
		stone.box(wall+UP*(height-2)*0.5,Vector3(3.95,height+2,9.22),CEMENT,basis)
		solid_from(shell)
		solid_box(wall+UP*height,Vector3(4.53,0.64,9.35),basis)
		stone.fitting(&"coping",wall+UP*height,basis)
		shell = stone.indices.size()
		var buttress := wall + FRONT*3.92
		stone.beam(buttress-RIGHT*s*4.1-UP, buttress-RIGHT*s*1.8+UP*height,1.43,1.86,SHALE,RIGHT)
		solid_from(shell)
		# Coping joins and paired drain outlets, tilted with each slab.
		var cap := wall+UP*height
		stone.box(cap+basis*Vector3(0,0.34,-3.34),Vector3(4.43,0.13,0.54),CEMENT,basis)
		if distance >= 3:
			for drain_z in [-2.54,1.5]:
				var spout := wall+UP*(height-2)*0.5 + basis*Vector3(-s*1.89,0.6,drain_z)
				var key := hash([site.seed_value,i,s,drain_z]) % 7
				var socket := basis*Basis(UP,-s*PI*0.5)
				if key == 0:
					rod(spout,spout+socket.z*0.18,0.58,BLACK,10)
				else:
					fitting(&"scupper",spout,socket)
				if key in [1,2]:
					var q := spout+socket.z*0.91
					stone.fitting(&"halite",ground(q.x,q.z),socket)
		var heel := wall-RIGHT*s*2.62
		var inland := Basis(UP,-s*PI*0.5)
		if i in [2,15]:
			var face := wall+UP*(height-2)*0.5+basis*Vector3(-s*2.003,2.17,-0.63)
			fitting(&"eden_plate",face,basis*inland)
		if distance > 2 and i%2 == 0:
			stone.fitting(&"wall_shoe",heel-RIGHT*s*1.21+FRONT*3.82+UP*0.38,inland)
		elif distance <= 2:
			# Expose bent tie rods where the shifted cap has torn off the wall.
			for dz: float in [-2.75,-2.24,1.83,2.37]:
				var tie := cap+basis*Vector3(-s*1.93,0.0,dz)
				var torn := tie+basis*Vector3(-s*0.82,-0.62,0.12)
				var anchor := wall+UP*(height-2)*0.5+basis*Vector3(-s*1.68,height*0.5-0.36,dz)
				rod(tie,torn,0.086,RUST,7)
				rod(torn,anchor,0.086,RUST,7)
			var chip := ground(heel.x-2.71*s,heel.z-2.03)
			stone.fitting(&"scree_%d" % (2+distance),chip-UP*0.12,Basis(UP,i*1.44))
		for j in 6:
			var size := roll(0.82,2.04)
			_bloom(heel+FRONT*roll(-4.5,4.5)+UP*roll(0.17,0.86), size)
		if i%4 == 1 and t > 0.65:
			marker(wall+UP*height,"%02d" % (31+i))
		if distance <= 2:
			for k in 7:
				_bloom(wall-RIGHT*s*roll(2.8,7.6)+FRONT*roll(-4,4),roll(0.6,3.4))
	for i in 8:
		var p := ground(s*(35.0+11*i), a.z+163)
		var shell := stone.indices.size()
		var h := roll(2.2,6.1)
		stone.box(p+UP*h*0.35,Vector3(11.3,1.3*h,2.8),CEMENT,Basis(FRONT,roll(-0.12,0.12)))
		solid_from(shell)
		_bank(p-RIGHT*5,p+RIGHT*5,3,2.6)


func _bed(center: Vector3, span: Vector2, yaw: float, tint: Color, eroded := false) -> void:
	var axes := Basis(UP,yaw)
	var nx := ceili(span.x/2.6)
	var nz := ceili(span.y/2.6)
	var stride := nx+1
	var level := roll(0.05,0.21)
	# Store the remaining liquid head in the fractional material ID.
	var fill := 0.15 + 0.85 * float(hash([site.seed_value,center]) % 997) / 996.0
	if eroded and span.y > 150.0:
		fill = 0.91
	for row in nz+1:
		for col in nx+1:
			var uv := Vector2(float(col)/nx,float(row)/nz)
			var delta := span*(uv-Vector2.ONE*0.5)
			var p := center + axes.x*delta.x + axes.z*delta.y
			var edge := span*0.5-delta.abs()
			var d := minf(edge.x,edge.y)
			var grain := erosion.get_noise_2d(p.x,p.z)
			# Level residue is gradually occluded by the original wash.
			var floor_y := site.bed.height(p.x,p.z)
			p.y = lerpf(floor_y+0.09,level,0.63) + grain*0.095
			p.y += 0.14*(1.0-smoothstep(0,2.6,d))
			# The outer sand cuts into the feeder ends. A second crosswind
			# reveals fingers of the original lake bed through the silt.
			if eroded:
				var run := edge.x if span.x > span.y else edge.y
				p.y -= 0.74*(1.0-smoothstep(0.0,16.0,run+6.0*grain))
			p.y -= 0.34 * smoothstep(0.11,0.44,grain)
			# Store thickness separately so the shader can erode exposed
			# islands at grain scale instead of revealing straight grid edges.
			var pigment := tint.lerp(SALT,clampf(0.1+grain*0.51,0,0.6))
			pigment.a = clampf(0.5+(p.y-floor_y)*1.7,0.0,1.0)
			p.y = maxf(p.y, floor_y+0.063)
			stone.point(p,UP,delta,pigment,PAN+0.36*fill,d)
			if row and col:
				var k := stone.vertices.size()-1
				stone.square(k-stride-1,k-1,k,k-stride)


func _bank(a: Vector3, b: Vector3, width: float, height: float, eroded := false) -> void:
	var along := a.direction_to(b)
	var across := UP.cross(along)
	var count := ceili(a.distance_to(b)/1.53)
	const WEIGHTS := [0.0,0.27,0.79,0.97,1.0,0.88,0.33,0.0]
	const RISE := [-0.51,-0.37,-0.23,-0.05,0.07,0.21,0.42,0.51]
	var stride := WEIGHTS.size()
	for i in count+1:
		var axis := a.lerp(b,float(i)/count)
		var n := erosion.get_noise_2d(axis.x,axis.z)
		var h := height * clampf(0.93 + n*0.91 + roll(-0.12,0.11),0.24,1.27)
		if eroded:
			var end := float(mini(i, count-i))
			h *= smoothstep(0.0,10.0,end+3*n)
		axis += across*width*n*0.48
		for j in stride:
			var p: Vector3 = axis + across*width*(2.0*RISE[j]+roll(-0.07,0.07))
			p.y = site.bed.height(p.x,p.z) + h*WEIGHTS[j]*roll(0.86,1.03) - 0.09
			var norm: Vector3 = (UP + across*(RISE[j]*2.0+roll(-0.14,0.14))).normalized()
			var tint := CHALK.lerp(SALT,roll(0,0.9))
			stone.point(p,norm,Vector2(p.x,p.z),tint,CRUST,0.62+0.38*WEIGHTS[j])
			if i and j:
				var k := stone.vertices.size()-1
				stone.square(k-stride-1,k-1,k,k-stride)
	for i in int(count*0.58):
		var p := a.lerp(b,roll(0.08,0.92))+across*width*roll(-0.76,0.76)
		var q := ground(p.x,p.z)
		_bloom(q+UP*height*roll(0.09,0.44),roll(0.24,0.93)*height)


# Successive thinner shelves clot the bases of walls. Each starts below
# the sampled floor, including on the sloping banks of a broken reservoir.
func _bloom(p: Vector3, scale: float) -> void:
	# Sluice sockets are local to their rotated apron, while the height
	# sampler expects a site position. Bring the result back before batching.
	var sample := transform * p
	var foot := transform.affine_inverse() * ground(sample.x,sample.z) - UP*0.16
	var h := minf(maxf(p.y-foot.y,0.05),scale*0.57)+scale*roll(0.24,0.53)
	var r := scale*roll(0.66,1.12)
	var phase := roll(0, TAU)
	var tint := SALT.lerp(CHALK,roll(0,0.92))
	const PROFILE := [Vector2(1.19,0),Vector2(0.97,0.38),Vector2(0.79,0.51),
			Vector2(0.86,0.64),Vector2(0.68,0.88),Vector2(0.28,1.0)]
	var base := stone.vertices.size()
	for row in PROFILE.size():
		var ring: Vector2 = PROFILE[row]
		for j in 7:
			var radial := RIGHT.rotated(UP,phase+TAU*j/7)
			var q := foot + radial*r*ring.x*roll(0.83,1.19) + UP*h*ring.y*roll(0.94,1.05)
			var normal := (radial*(1.0-ring.y*0.79)+UP*(0.38+ring.y*0.5)).normalized()
			stone.point(q,normal,Vector2(q.x,q.z),tint,CRUST,0.57+ring.y*0.43)
			if row > 0:
				var i := base + row*7 + j
				var next := base + row*7 + (j+1)%7
				stone.square(i-7, next-7, next, i)
	var top := stone.vertices.size()-7
	for j in range(1,6):
		stone.triangle(top,top+j,top+j+1)
	# Small angular salt cubes break through the crust in sheltered pockets.
	if scale > 0.78:
		for i in 3:
			var q := foot + RIGHT.rotated(UP,roll(0,TAU))*0.61*r+UP*h*roll(0.48,0.76)
			var orient := Basis.from_euler(Vector3(roll(-0.5,0.5),roll(-1,1),roll(-0.64,0.64)))
			stone.box(q,Vector3.ONE*roll(0.19,0.39)*scale,tint,orient,CRUST)


# An old screw sluice. Posts are sunk into independent concrete aprons.
func _sluice(p: Vector3, s: float, scale: float, id: int, yaw := 0.0) -> void:
	var center := ground(p.x,p.z)
	place(Transform3D(Basis(UP,yaw),center))
	site.gates.append(center)
	var w := 5.82*scale
	var h := 6.72*scale
	var lift := roll(-0.84, 1.19)
	# One failed lift per bank. Keep the concrete feet and jammed gate.
	var row := (site.gates.size()-1)%3
	var failed := row == hash([site.seed_value,s,"sluice"]) % 3
	for edge: float in [-1.0,1.0]:
		var heel := RIGHT*w*edge
		stone.fitting(&"sluice_foot",heel)
		solid_box(heel+UP*0.83,Vector3(2.74,4.43,6.3))
		solid_box(heel+UP*3.08,Vector3(3.11,0.4,6.63))
		var post_h := (3.52 if edge == s else 4.48) if failed else h
		box(heel+UP*post_h*0.5,Vector3(0.76,post_h,1.3),RUST)
		for depth in [-0.71,0.71]:
			box(heel+UP*post_h*0.5+FRONT*depth,Vector3(1.02,post_h,0.18),OXIDE)
		ladder(heel+FRONT*1.11,post_h)
		_bloom(heel+FRONT*2.83+UP*0.9,1.58)
		if failed:
			var tear := heel+UP*post_h
			beam(tear,tear+Vector3(-edge*0.87,0.28,1.54),0.65,0.27,OXIDE)
			stone.fitting(&"halite",heel+FRONT*2.94,Basis(UP,edge))
	var panel_center := UP*(1.46+lift)
	var gate := indices.size()
	box(panel_center,Vector3(2*w,4.1,0.45),SEA)
	solid_from(gate, self)
	for j in 5:
		var rib := panel_center+UP*(0.82*j-1.79)
		if id%3 == 1 and j in [1,2]:
			# A corroded weld lets the end of a stiffener curl off the gate.
			var tear := rib+Vector3(w*s*0.68,0,0.33)
			beam(rib+Vector3(-w*s,0,0.33),tear,0.21,0.18,DARK)
			var bent := tear+Vector3(w*s*0.14,-0.09,0.21)
			beam(tear,bent,0.21,0.18,RUST)
			beam(bent,bent+Vector3(w*s*0.072,-0.38,0.15),0.19,0.18,RUST)
		else:
			box(rib,Vector3(2*w,0.18,0.68),DARK)
	var plate := panel_center + Vector3(0,0.09,0.32)
	box(plate,Vector3(1.68,0.39,0.24),DARK)
	fitting(&"eden_seal",plate+FRONT*0.137)
	# Diagonal bracing ties the upper lift points into the bottom beam.
	for side: float in [-1.0,1.0]:
		var foot := panel_center+Vector3(side*0.29,-1.82,0.36)
		var head := panel_center+Vector3(side*w*0.84,1.59,0.36)
		beam(foot,head,0.14,0.27,SEA.lightened(0.16),FRONT)
		cover(head-FRONT*0.11, Vector2(0.48,0.54),0.22,DARK)
		rod(head+FRONT*0.09,head+FRONT*0.21,0.096,STEEL,6)
	for k in [-0.57,0.57]:
		var post: Vector3 = RIGHT*k*w
		if failed:
			var stem := post+panel_center
			sweep([stem,stem+UP*1.94,stem+Vector3(0.2,2.19,0.46),
					stem+Vector3(1.68*k,2.36,2.91)],[0.14,0.14,0.13,0.11],STEEL,8)
			continue
		rod(post+panel_center,post+UP*(h+1.36),0.132,STEEL)
		# Lift screw gland, bearing housing and keeper on the moving gate.
		var keeper := post+panel_center+UP*1.98
		box(keeper,Vector3(0.86,0.29,0.86),DARK)
		rod(keeper,keeper+UP*0.28,0.29,GOLD,10)
		for y in [h-0.55,h+1.04]:
			rod(post+UP*y,post+UP*(y+0.21),0.254,STEEL,10)
		box(post+UP*(h+0.49),Vector3(1.22,1.18,1.13),OXIDE)
		cover(post+UP*(h+0.63)+FRONT*0.54,Vector2(1.04,0.74),0.13,STEEL)
		rod(post+UP*(h+0.55)+FRONT*0.62,post+UP*(h+0.55)+FRONT*0.91,0.18,DARK,10)
		wheel(post+UP*(h+0.55)+FRONT*0.84,0.57)
	if failed:
		var tilt := Basis(UP,-s*0.24)*Basis(FRONT,s*0.18)*Basis(RIGHT,0.42)
		var mount := Vector3(-s*0.86,w*0.16+0.26,4.73)
		site.failures.append(transform*Vector3(-w*s,4.33,0.71))
		cable(Vector3(w*s,3.5,0.8),mount+tilt*Vector3(w*s,0.3,0),1.54,0.085)
		place(transform*Transform3D(tilt,mount))
		h = 0.0
	fitting(&"gantry_%d" % version, UP*h)
	fitting(&"pump",UP*(h+0.32))
	# Cross shaft and couplings between the motor and both gate screws.
	var shaft := UP*(h+1.25)
	rod(shaft-RIGHT*w*0.57,shaft+RIGHT*w*0.57,0.107,STEEL,10)
	for side: float in [-1.0,1.0]:
		var joint := shaft+RIGHT*side*w*0.57
		rod(joint-RIGHT*side*0.37,joint+RIGHT*side*0.2,0.28,RUST,10)
		rod(joint-RIGHT*side*0.41,joint-RIGHT*side*0.33,0.32,DARK,10)
	for x in [-w, w]:
		var shoe := Vector3(x,h,1.25)
		cover(shoe,Vector2(1.32,0.54),0.15,OXIDE)
		for u: float in [-0.4,0.4]:
			var pin := shoe+RIGHT*u+FRONT*0.13
			rod(pin,pin+FRONT*0.104,0.097,STEEL,6)
	rail(Vector3(-w-1,h+0.31,1.2),Vector3(w+1,h+0.31,1.2))
	if not failed:
		marker(RIGHT*(w+1.8)*s,"%02d" % id, h+1.51)
	place(Transform3D.IDENTITY)


func _conduit(a: Vector3, b: Vector3, radius: float) -> void:
	var along := a.direction_to(b)
	var count := ceili(a.distance_to(b)/13.0)
	var rupture := 2 + hash([site.seed_value,a,b]) % maxi(count-3,1)
	var last := a
	var bend := UP.cross(along)
	for i in count+1:
		var t := float(i)/count
		var p := a.lerp(b,t)
		p.y = site.bed.height(p.x,p.z)
		var q := p + UP*radius*(1.18+sin(6.5*t)*0.96)
		stone.box(p,Vector3(radius*3.5,(q.y-p.y)*1.54+0.46,1.63),SHALE,axis_frame(along))
		if radius < 1.0 and i == rupture:
			# Only non-colliding branches part. Preserve the rideable mains.
			var left := last.lerp(q,0.41)+UP*1.18
			var right := last.lerp(q,0.65)+bend*1.46
			for ends in [[last,left],[q,right]]:
				var start: Vector3 = ends[0]
				var tip: Vector3 = ends[1]
				var axis := axis_frame(tip-start)
				pipe(start,tip-axis.z*0.56,radius,RUST,1)
				fitting(&"split_pipe",tip,axis)
			var spill := left.lerp(right,0.64)
			stone.fitting(&"halite",ground(spill.x,spill.z),Basis(UP,1.63))
		elif i > 0:
			pipe(last,q,radius,RUST,2)
			# Socket flange over the saddle, with an exposed oxidised seal.
			var d := last.direction_to(q)*radius
			rod(q-d*0.39,q+d*0.26,radius*1.16,OXIDE,14)
			rod(q-d*0.22,q+d*0.09,radius*1.24,DARK,14)
			rod(q-d*0.16,q+d*0.03,radius*1.26,STEEL,14)
		if i == 0 or i == count:
			rod(p-UP*0.57,q+UP*0.12,radius*1.24,RUST,12)
			_bloom(p-UP*0.2,radius*1.93)
			if i % 3 == 1:
				_bank(last+bend*radius,q+bend*radius,radius*2.92,radius*1.59)
		if i%4 == 1:
			rod(q,q+UP*2.47,0.27,STEEL)
			rod(q+UP*2.41,q+UP*2.73,0.45,RED)
			wheel(q+UP*2.19+FRONT*0.4,0.68)
		last = q
