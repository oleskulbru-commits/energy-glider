extends "res://scripts/test/terraforming/waterworks.gd"

## Local X crosses the wash, +Z is downstream. Leave the middle open all
## the way to the wash floor, including the footings beneath the rubble.
const RADIUS := 264.0
const PITCH := 14.0
const CREST := 53.0
const SPILLWAY := 2
const FIRST_MOUTH := 43.0
const BAY_WIDTH := 31.5
const RAKE := 0.215
const WIND := Vector3(0.34,0.0,0.94)


func build(layout: Site) -> void:
	begin(layout, 19451)
	site.family = Site.CANYON
	site.waterline = [32.6,14.2,18.9][version]
	site.bed._rng.seed = rng.seed
	if version == 1:
		_reservoir_intake()
	else:
		for side: float in [-1.0, 1.0]:
			if version == 0:
				_dam(side)
			else:
				_outfall(side)
			place(Transform3D.IDENTITY)
			_scree(side)
			if version == 0:
				_fallen_crest(side)
	site.parts[Site.SAND] = site.bed.arrays()
	complete()


func _dam(s: float) -> void:
	# Tangent panels follow a circular arch. Two irregular end blocks
	# expose the core of the dam and the bent tendons inside it.
	for i in range(2, 13):
		var angle := s * (i+0.5) * PITCH / RADIUS
		var p := Vector3(sin(angle), 0, 1.0-cos(angle)) * RADIUS + RIGHT*s*12.0
		place(Transform3D(Basis(UP, -angle), p))
		var tint := CEMENT.lerp(SHALE, roll(0, 0.26))
		if i == 2:
			_breach(s, tint)
			continue
		var shell := stone.indices.size()
		cast_section([Vector2(-7.17,-7), Vector2(7.17,-7), Vector2(7.17,CREST),
				Vector2(-7.17,CREST)], -5.6, 14, RAKE, tint)
		var heel := Vector3(s*6.81, -5, 17.3)
		var head := Vector3(s*6.81, 51, 3.44)
		stone.beam(heel, head, 2.25, 3.9, SHALE, FRONT, CAST)
		stone.beam(heel+FRONT*0.8, head+FRONT*0.8, 1.66, 3.1, tint, FRONT, CAST)
		stone.box(Vector3(0,51.36,0), Vector3(14.32,1.79,9.8), SHALE)
		stone.box(Vector3(0,53.1,0), Vector3(14.32,0.84,11.4), tint)
		solid_from(shell)
		stone.fitting(&"haunch", RIGHT*s*6.81)
		rail(Vector3(-7.04,53.48,5.19), Vector3(7.04,53.48,5.19))
		# Maintenance deck and underslung supply lines.
		stone.box(Vector3(0,17.9,11.36), Vector3(14.13,0.76,4.51), SHALE)
		rail(Vector3(-6.9,18.27,13.45), Vector3(6.9,18.27,13.45), 1.09)
		pipe(Vector3(-7,16.85,12.59), Vector3(7,16.85,12.59), 0.42, RUST, 2)
		# The gallery cantilevers out on pairs of gusseted steel brackets.
		for x in [-4.8,4.8]:
			var seat := Vector3(x,14.3,11.05)
			box(seat,Vector3(1.01,1.66,0.43),DARK,Basis(RIGHT,-atan(RAKE)))
			beam(seat, Vector3(x,17.56,13.51),0.44,0.52,OXIDE)
			box(Vector3(x,17.41,12.48),Vector3(0.79,0.27,2.48),STEEL)
			box(Vector3(x,17.9,13.67),Vector3(0.76,0.61,0.11),GOLD)
		# Keep the service bays above the deck and parallel to the dam face.
		var rake := Basis(RIGHT,-atan(RAKE))
		if i == 4:
			fitting(&"lift",Vector3(-s*1.8,18.18,10.49),rake)
		elif i in [5,6,7,9,10]:
			stone.fitting(&"gallery",Vector3(0,18.26,10.12),rake)
		if i == 3:
			_intake(s)
		elif i == 5:
			_headhouse(Vector3(0,53.5,-0.1), s)
		elif i < 8:
			var start := Vector3(s*4, 53, 3.9)
			rod(start,start+UP*4.2,0.116,STEEL)
			box(start+UP*4.2, Vector3(1.28,0.35,0.74), GOLD)


func _breach(s: float, tint: Color) -> void:
	var base := -roll(16.0, 21.0)
	var notch := 25.0 + 5.3*s
	var cut := PackedVector2Array([Vector2(base*s,-7),Vector2(7.25*s,-7),Vector2(7.25*s,CREST)])
	for v: Vector2 in [Vector2(2,52),Vector2(3,48),Vector2(-1,44),Vector2(0,39),
			Vector2(-6,notch+7),Vector2(-5,notch),Vector2(-12,notch-3),
			Vector2(-10,notch-6),Vector2(base+3,9),Vector2(base+2,5),Vector2(base,3)]:
		var x := (v.x + roll(-1.35,1.35)) * s
		cut.append(Vector2(x,v.y))
		# Spalled concrete overhangs the exposed edge, in front of the cut.
		for j in 3:
			var slab := Vector3(x+s*0.72, v.y-0.38, roll(0,14-v.y*RAKE))
			var span := 0.5 * Vector3(roll(2.0,4.1),roll(0.87,3.14),roll(1.1,4.22))
			var paste := CEMENT.lerp(SHALE,roll(0.3,1.0))
			var tilt := Basis.from_euler(Vector3(roll(-0.31,0.3),roll(-0.38,0.36),roll(-0.35,0.35)))
			# Leave a tongue inside the core and shear the exposed ends.
			var frame := transform
			place(frame * Transform3D(tilt,slab))
			var r := span.x*s
			var h := span.y
			cast_section([Vector2(-r,-0.39*h),Vector2(-0.29*r,-h),Vector2(1.45*r,-h),
					Vector2(1.6*r,0.79*h),Vector2(-0.18*r,h),Vector2(-0.73*r,0.67*h)],
					-span.z,span.z,0.09,paste,true)
			place(frame)
		for j in 5:
			var a := Vector3(x, v.y, roll(-4,13-v.y*RAKE))
			var b := a + Vector3(-s*roll(1.1,4.2),roll(-1.0,2.0),roll(-0.7,0.7))
			rod(a+RIGHT*s*1.65, b, roll(0.06,0.14), RUST, 6)
			if j % 2:
				rod(b, b+Vector3(-s,-roll(0.5,3.4),0), 0.09, DARK, 6)
	var shell := stone.indices.size()
	cast_section(cut, -5.6, 14, RAKE, tint, true)
	solid_from(shell)
	# Lifted reinforcement and a remnant of the walkway at the break.
	var tip := Vector3(-s*5, 52.3, 3)
	beam(Vector3(s*10,53.1,3), tip, 1.68,0.66,RUST)
	for j in 3:
		var a := tip + RIGHT*s*j*1.3
		var b := Vector3(-s*6, notch-2*j, 4+j)
		cable(a,b,roll(3,8),0.086,DARK,-s*roll(4,9))
	# A section of the inspection deck is still hanging from its outer
	# hinge. The torn return has folded down against the exposed core.
	var joint := Vector3(7.15*s,17.94,12.67)
	var droop := 0.56 if s > 0 else 1.13
	var hanger := Basis(UP,PI if s>0 else 0.0)*Basis(FRONT,-droop)
	var end := joint+hanger.x*5.92
	fitting(&"gallery_drop",joint,hanger)
	fitting(&"gallery_drop",end,hanger*Basis(FRONT,droop-1.35)*Basis(RIGHT,s*0.36))
	cable(joint+UP*5.47-FRONT*3.77,end+hanger.z*1.08,1.25,0.124,RUST)
	for j in 4:
		var start := Vector3((4.2-j*1.08)*s,36.3+j*0.3,6.1)
		var torn := start+Vector3(-(8.2+j)*s,-4-j*2.9,3.8)
		sweep([start+RIGHT*s*2,start,start+Vector3(-6*s,-1,0.4),torn,torn-UP*2],
				[0.4,0.4,0.35,0.29,0.22],RUST if j%2 else DARK,8)
	site.failures.append(transform*end)


func _fallen_crest(s: float) -> void:
	# Castings below the break are the same colour as the coping above.
	# Keep this fan on the outside of both riding lines.
	var fragments := RandomNumberGenerator.new()
	fragments.seed = hash([site.seed_value, s, "fallen crest"])
	for i in (3 if s>0 else 2):
		var p := ground((36.0 + 7.7 * i) * s, 27.0 + [0.0, 5.6, 1.9][i] + 4 * s)
		var axes := Basis.from_euler(Vector3(0.32 - i * 0.49, -s * (0.84 + 0.58 * i), 0.3 * s - 0.48 * i))
		stone.fitting(&"dam_fall",p,axes)
		for j in 4:
			var root := p+axes*Vector3(3.73,2,0.71*j-1.75)
			var exposed := root+axes.x*(2.07+j*0.4)
			rod(root,exposed,0.124,RUST,6)
			rod(exposed,exposed+axes.x*0.67-UP*(1.1+0.34*j),0.11,DARK,6)
		site.bed.bank(p,WIND,18.0,11.6,1.9)
		for j in 12:
			var offset := RIGHT.rotated(UP, fragments.randf_range(-PI, PI)) * fragments.randf_range(3.3, 8.8)
			var q := ground(p.x + offset.x, p.z + offset.z)
			var grade := clampi(roundi(5.0 - offset.length() * 0.51), 0, 3)
			stone.fitting(&"scree_%d" % grade, q, Basis(UP, fragments.randf_range(-PI, PI)))


func _intake(s: float) -> void:
	var shell := stone.indices.size()
	cast_section([Vector2(-5.9, -4),Vector2(5.9, -4),Vector2(4.63,55),Vector2(-4.63,55)],
			0.8, 20, 0.124, CEMENT)
	for edge in [-3.95, 3.95]:
		stone.beam(Vector3(edge,-2,20.8),Vector3(edge,54,13.84),1.17,2.15,SHALE,FRONT)
		pipe(Vector3(edge,-2,22),Vector3(edge,53,15.1),0.39,OXIDE,7)
	solid_from(shell)
	var badge := Basis(RIGHT,-atan(0.124))
	var c := Vector3(0,39,15.28)
	box(c, Vector3(6.68,5.8,0.34), SEA, badge)
	stencil(c+FRONT*0.22, badge, "INTAKE", 1.24, IVORY)
	fitting(&"eden_civil",c+badge*Vector3(0,-1.52,0.191),badge)
	for h in [36.5,41.5]:
		box(Vector3(0,h,20.42-h*0.124), Vector3(6.66,0.37,0.18), GOLD, badge)
	for h in range(2,30,3):
		var inlet := Vector3(0,h,20.14-h*0.124)
		box(inlet,Vector3(6,1.63,0.22),BLACK,badge)
		for y in [-0.48,0,0.48]:
			box(inlet+badge*Vector3(0,y,0.19),Vector3(5.87,0.12,0.27),STEEL,badge)
		box(inlet+badge*Vector3(0,0.91,0.19),Vector3(6.28,0.22,0.68),SHALE,badge)
		for j in [-1.9,0,1.9]:
			box(Vector3(j,h,20.38-h*0.124), Vector3(0.25,1.76,0.26), RUST, badge)
	stone.box(Vector3(0,54.72,9.1), Vector3(13,1.3,17), SHALE)
	_headhouse(Vector3(0,55.36,10.7), s)


func _headhouse(p: Vector3, s: float) -> void:
	fitting(&"control", p)
	var mast := p + RIGHT*3*s + UP*6
	rod(mast, mast+UP*6.4,0.17,DARK)
	rod(mast+UP*6, mast+UP*8.2,0.089,STEEL)
	box(mast+UP*4.4,Vector3(3.2,0.15,0.19),DARK)
	ladder(p-RIGHT*3.47*s+FRONT*4.25,6.0)


func _reservoir_intake() -> void:
	# The grilles sit in the old basin. Set the tunnel against the nearest
	# rise of the bank, with the pump house above the silt line.
	var shore := 104.0
	for x in range(89, 141, 3):
		if site.bed.height(x, -8) >= 8.0:
			shore = x
			break
	var center := ground(shore - 52.0, -8.0)
	site.offsets.fill(center - Vector3(52,0,-8))
	var shell := stone.indices.size()
	place(Transform3D(Basis.IDENTITY, center))
	# Old wet well, with a broad apron and a ring of screened lower inlets.
	stone.rod(UP*-6, UP*2.8, 12.1, SHALE, 24, CAST)
	stone.rod(UP*2.41, UP*3.22, 12.6, CEMENT, 24, CAST)
	stone.rod(UP*1.83, UP*29.35, 8.03, CEMENT, 24, CAST)
	solid_from(shell)
	for j in 12:
		var az := TAU*j/12.0
		var frame := Basis(UP, az)
		place(Transform3D(frame, center))
		var tint := CEMENT.lerp(SHALE, roll(0.04, 0.24))
		stone.box(Vector3(0, 16.04, 7.8), Vector3(4.4, 26.9, 0.72), tint)
		stone.fitting(&"well_rib",Vector3(-2.14,0,0))
		if j in [1, 2, 3, 4, 5, 9]:
			continue
		box(Vector3(0, 8.14, 8.19), Vector3(3.96, 9.88, 0.4), BLACK.darkened(0.47))
		# Deep louvres catch light through the bent trash screens.
		for k in 12:
			box(Vector3(0,3.68+k*0.79,8.48),Vector3(3.84,0.14,0.59),
					RUST if k%5==0 else STEEL,Basis(RIGHT,0.56))
		for k in 8:
			var x := (k-3.5)*0.47
			var top := Vector3(x, 12.87, 8.54)
			var low := Vector3(x, 3.22, 10.43)
			if j == 11 and k > 3:
				low = top.lerp(low, roll(0.3, 0.79))+FRONT*0.76
			beam(low, top, 0.18, 0.26, DARK if k%2 else RUST)
		for k in 4:
			var crossbar := Vector3(0, 3.28, 10.54) + Vector3(0, 3.13, -0.65)*k
			beam(crossbar - RIGHT*1.9, crossbar + RIGHT*1.9, 0.27, 0.28, RUST)
			for end: float in [-1.0,1.0]:
				var cleat := crossbar + RIGHT*end*1.79
				cover(cleat,Vector2(0.53,0.63),0.21,DARK)
				rod(cleat+FRONT*0.19,cleat+FRONT*0.29,0.116,STEEL,6)
		box(Vector3(0,13.22,9.12),Vector3(3.9,0.33,0.18),OXIDE)
		for x in [-1.64,1.64]:
			box(Vector3(x,13.22,9.24),Vector3(0.34,0.34,0.11),GOLD)
		stone.box(Vector3(0, 13.19, 8.3), Vector3(4.33, 0.82, 1.58), SHALE)
	# Tick marks with a white crust concentrated below the high-water line.
	place(Transform3D(Basis.IDENTITY, center))
	var waterline := roll(7.3, 11.5)
	site.waterline = center.y + waterline
	stone.rod(UP*(waterline-0.27), UP*(waterline+0.21), 9.04, LIME, 24, CAST)
	for h in [13.75, 22.02, 27.96, 29.1, 33.5]:
		var r := 9.12 if h > 27 else 8.57
		stone.rod(UP*(h-0.27), UP*(h+0.21), r, SHALE, 24, CAST)
	rod(UP*25.78, UP*27.77, 8.62, OXIDE, 24, PAINT)
	rod(UP*25.55, UP*25.88, 8.67, IVORY, 24, PAINT)
	rod(UP*29.15, UP*33.54, 7.52, BLACK, 24, IRON)
	fitting(&"headrace")
	for i in 24:
		var a := TAU*i/24
		var u := FRONT.rotated(UP, a)
		var v := FRONT.rotated(UP, a+TAU/24)
		rod(u*7.69+UP*29, u*7.69+UP*33.73, 0.17, STEEL, 7)
		if i != 21:
			rail(u*8.87+UP*29.3, v*8.87+UP*29.3)
		if i%3 == 0:
			box(u*7.61+UP*32.66, Vector3(1.35, 0.68, 0.31), GOLD, Basis(UP, a))
	place(Transform3D(Basis(UP, -PI/6), center))
	box(Vector3(0, 20.1, 8.32), Vector3(5.29, 4.52, 0.65), SEA)
	stencil(Vector3(0, 20.1, 8.74), Basis.IDENTITY, "INTAKE", 0.98, IVORY)
	fitting(&"eden_plate",Vector3(0,18.90,8.668))
	for h in [18.14, 22.06]:
		box(Vector3(0, h, 8.69), Vector3(5.2, 0.29, 0.11), GOLD)
	place(Transform3D(Basis(UP, -PI/3), center))
	ladder(Vector3(0, 13.72, 8.74), 15.61)
	place(Transform3D(Basis(UP, -PI/2), center))
	for k in 14:
		box(Vector3(0, 14.8+k, 8.25), Vector3(2.72 if k%4 == 0 else 1.15, 0.16, 0.32), IVORY if k%2 else RUST)
	place(Transform3D(Basis.IDENTITY, center))
	rod(Vector3(0, 36, 2), Vector3(0, 41, 2), 0.16, STEEL)
	rod(Vector3(0, 40.3, 2), Vector3(0, 44.4, 2), 0.075, DARK)
	rod(Vector3(-1.8, 39.1, 2), Vector3(1.8, 39.1, 2), 0.14, RUST)
	cable(Vector3(0, 41, 2), Vector3(6, 35.26, 1), 0.5, 0.055, DARK)
	cable(Vector3(0, 41, 2), Vector3(-5.8, 35.35, 1), 0.5, 0.055, DARK)
	place(Transform3D.IDENTITY)
	# Close to the floor, twin mains enter a reinforced tunnel at the old shoreline.
	shell = stone.indices.size()
	for i in 2:
		var p := center+Vector3(6, 5.6, 2.32-i*4.64)
		pipe(p, p+RIGHT*47, 1.72, OXIDE if i == 0 else STEEL, 6)
		for k in 5:
			var foot := p+RIGHT*(10+8*k)
			stone.box(foot-UP*4.44, Vector3(1.84, 6.42, 4.72), SHALE)
			stone.box(foot-UP*1.87, Vector3(2.33, 0.72, 5.03), CEMENT)
		var mouth := p+RIGHT*33.99
		stone.rod(mouth, mouth+RIGHT*4, 2.48, SHALE, 16, CAST)
		rod(mouth-RIGHT*0.09, mouth+RIGHT*0.15, 2.08, DARK, 16)
	place(Transform3D(Basis.IDENTITY, center))
	stone.box(Vector3(52, 4.2, 0), Vector3(22, 13.21, 18.1), CEMENT)
	stone.box(Vector3(52, 10.9, 0), Vector3(23, 1.17, 19), SHALE)
	rail(Vector3(40.7, 11.44, -9), Vector3(40.7, 11.44, 9))
	rail(Vector3(40.7, 11.44, 9), Vector3(54, 11.44, 9))
	for j in [8.0, -8.0]:
		stone.box(Vector3(41, 4.2, j), Vector3(3.4, 13.21, 1.48), SHALE)
	solid_from(shell)
	_headhouse(Vector3(46, 11.46, 0), -1)
	# The service crossing between the headhouse and the intake has
	# snapped above the twin mains. Both broken ends retain a handrail.
	var pier := Vector3(41,11.47,4.82)
	var tower_end := Vector3(7.32,14.0,4.15)
	var dipped := Basis(UP,PI)*Basis(FRONT,-0.56)
	fitting(&"gallery_drop",pier,dipped)
	fitting(&"gallery_drop",tower_end,Basis(FRONT,-0.17))
	var low := pier+dipped.x*5.8
	cable(low,tower_end+Vector3(5.7,-1,0),4.9,0.18,BLACK)
	cable(pier+UP*5-FRONT*2,low,1.08,0.09,OXIDE)
	site.failures.append(center+low)
	place(Transform3D.IDENTITY)
	# Sand collects beside the battered feet and downwind of the piers.
	# The screen inlets and the central lane stay clear.
	for j in [0, 2, 4, 7, 9, 11]:
		var axis := Basis(UP, TAU*j/12.0)
		var foot := center + axis * Vector3(-2.14, 0, 11.78)
		var lee := smoothstep(-0.85,0.67,axis.z.dot(WIND))
		site.bed.bank(foot,WIND,roll(10,16),roll(8,11),roll(0.48,1.71)*lerpf(0.24,1.0,lee))
	for j in 5:
		site.bed.bank(center+Vector3(16+j*8,0,4.26), FRONT, roll(10,14), 7.2, roll(0.36,1.21))


func _outfall(s: float) -> void:
	for j in 5:
		var x := (FIRST_MOUTH+j*BAY_WIDTH)*s
		place(Transform3D(Basis.IDENTITY, RIGHT*x))
		_culvert(j, s)
		if not j:
			_headhouse(Vector3(s*10,29.1,2.4),s)
			# Riprap training walls taper into the sand.
			var shell := stone.indices.size()
			for edge: float in [-1.0,1.0]:
				var a := Vector3(edge*13.87, 3.7, 13)
				var b := Vector3(edge*16.0,-5.84, 49 if edge*s > 0 else 37)
				stone.beam(a,b,1.8,8.6,CEMENT)
				stone.beam(a+UP*4.26,b+UP*4.26,2.1,0.48,SHALE)
				pipe(a+UP*4.94,b+UP*4.94,0.49,RUST,6)
			solid_from(shell)
			ladder(Vector3(s*13.63,7.6,14.51),21.7)
			var rail_end := Vector3(-s*14.6,28.96,13.56)
			var bent := Basis(UP,0.0 if s>0 else PI)*Basis(FRONT,-1.23)
			fitting(&"gallery_drop",rail_end,bent)
			cable(rail_end+RIGHT*s*6,rail_end+bent.x*5.82,1.07,0.11)
			site.failures.append(transform*rail_end)
		if j < 2:
			# The wind packed the outer barrel full before it reached
			# the inner one. Keep the clear wash between the wing walls.
			var mouth := Vector3(x+3.48*s,0,9.2)
			site.bed.bank(mouth,WIND,28.0,17.4,(2.1 if s>0 else 3.8)+3.4*j)
			stone.fitting(&"dam_fall",Vector3(7.6*s,0,15.3),Basis.from_euler(Vector3(0.1,s*0.58,-s*0.45)))


func _culvert(id: int, s: float) -> void:
	# The mouth and arch meet on the same circle. Extrude that profile
	# back into a shaded barrel, with expansion collars on the inside.
	var center := UP*10.3 + FRONT*13.5
	if id == 0:
		stone.fitting(&"outfall_fin",Vector3(-s*15.24,0,-1.5))
	stone.fitting(&"arch",center)
	if id < 2:
		stone.fitting(&"throat",center)
	var rim := 11.4
	for k in 40:
		var a := RIGHT.rotated(FRONT, TAU*k/40.0)
		var b := RIGHT.rotated(FRONT, TAU*(k+1)/40.0)
		var u := center + a*rim
		var v := center + b*rim
		var c := CEMENT.lerp(SHALE,roll(0.05,0.34))
		var outer_a := a*(15.82/maxf(absf(a.x),absf(a.y)))
		var outer_b := b*(15.82/maxf(absf(b.x),absf(b.y)))
		# Stagger iron locking shoes along the surviving arch stones.
		if k%2 == 0 and k != (id+2)*2:
			var radial := (a+b).normalized()
			var seat := center + radial*(rim-0.72) + FRONT*1.105
			var shoe := Basis(radial.cross(FRONT),radial,FRONT)
			cover(seat,Vector2(0.64,1.27),0.19,OXIDE,shoe)
			for offset: float in [-0.33,0.33]:
				var p := seat+radial*offset+FRONT*0.17
				rod(p,p+FRONT*0.13,0.126,DARK,6)
		# The slightly overlapping collision shells seal the joints. Clip
		# the visible pours to the shared seam so their faces never double up.
		solids.append_array(transform * PackedVector3Array([
				u,center+outer_b,center+outer_a, u,v,center+outer_b]))
		outer_a.x = clampf(outer_a.x,-BAY_WIDTH*0.5,BAY_WIDTH*0.5)
		outer_b.x = clampf(outer_b.x,-BAY_WIDTH*0.5,BAY_WIDTH*0.5)
		stone.panel(u,center+outer_a,center+outer_b,v,c)
		# One contact strip spans all five visual rings of the barrel.
		var end := FRONT*29.0
		solids.append_array(transform * PackedVector3Array([u,v-end,v, u,u-end,v-end]))
		for layer in 5:
			var z := FRONT*(5.8*layer)
			var next := FRONT*(5.8*(layer+1))
			var shade := SHALE.darkened(0.32+layer*0.16)
			stone.panel(u-z,v-z,v-next,u-next,shade)
			var lip := FRONT*(1.15 if layer==0 else 0.33)
			var width := 1.46 if layer==0 else 0.38
			var ca := u-z-a*width
			var cb := v-z-b*width
			stone.panel(ca+lip,u-z+lip,v-z+lip,cb+lip,c if not layer else shade)
			stone.panel(ca+lip,cb+lip,cb,ca,SHALE if not layer else shade)
			if not layer:
				stone.panel(u,u+lip,v+lip,v,c)
	# Recess the solid back behind the grille, leaving the barrel open.
	var shell := stone.indices.size()
	stone.box(center-FRONT*29, Vector3(31.4,31.4,0.33), BLACK.darkened(0.8))
	solid_from(shell)
	var lintel := Vector3(0,27.45,-1.5)
	var pier := Vector3(-s*15.24,11.2,-1.5)
	solid_box(lintel,Vector3(31.56,3.0,31))
	solid_box(pier,Vector3(1.23,33.7,31))
	stone.box(lintel,Vector3(BAY_WIDTH,3.0,31),CEMENT)
	stone.box(pier,Vector3(1.23,33.7,30.78),SHALE)
	var rail_end := s*BAY_WIDTH*0.5
	rail(Vector3(-rail_end,29,13.6),Vector3(rail_end,29,13.6),1.26,id>0)
	# The concrete ends at Z=14. Seat the back against the recessed
	# facade, with a raised enamel face and separate layers for the signs.
	var face := Vector3(0,25.63,14.18)
	box(face-FRONT*0.4,Vector3(29.4,4.55,0.8),SEA)
	if id == 0:
		stencil(face+Vector3(0,-0.10,0.07),Basis.IDENTITY,"SPILLWAY",2.53,IVORY)
		fitting(&"eden_plate",face+Vector3(-s*9.61,-0.10,0.028))
	for edge: float in [-1.0,1.0]:
		box(face+Vector3(edge*12.82,-0.10,0.05),Vector3(2.72,0.61,0.16),GOLD)
		pipe(Vector3(edge*7,26.21,12),Vector3(edge*7,34.22,12),0.59,RUST)
	# Rain hood and downturned drip edge on the service lintel.
	box(Vector3(0,27.98,14.1),Vector3(29.9,0.24,1.46),DARK)
	box(Vector3(0,27.92,14.81),Vector3(29.76,0.31,0.12),STEEL)
	# Each penstock lost a different number of grating bars.
	var grille := indices.size()
	for k in range(-8,9,2):
		var length := sqrt(100.0-k*k)
		var a := center+Vector3(k,length+1.7,-2.2)
		var f := roll(0.12,0.52) if id==0 and s<0 else roll(0.48,1.0)
		beam(a,a-UP*(2*length+3)*f+FRONT*roll(0.1,1.8),0.41,0.52,RUST)
	solid_from(grille, self)


func _scree(s: float) -> void:
	# A fan of fallen rock at each exposed footing, getting finer as it
	# runs out. Use the *actual* wall arc or wing slope, not the open wash.
	for i in 8:
		var x := 30.0 + i*6.7 + roll(-1.4,1.4)
		var z := 14.8 + (x-12.0)*(x-12.0)/(2.0*RADIUS) + roll(-0.6,0.6)
		if version == 2:
			var t := (i+roll(0.14,0.85))/8.0
			x = lerpf(29.13,27.0,t) + roll(-0.86,0.86)
			z = 13.0 + 24.0*t
		var radius := roll(3.1,5.4) if version == 0 else roll(1.6,2.84)
		var p := ground(s*x,z)
		var height := radius * (0.22 if version == 0 else 0.16)
		site.bed.bank(p,WIND,radius*3.7,radius*2.23,height*(0.89+0.11*s))
		if i == 1:
			# Fallen reinforcement trapped in the talus immediately below the break.
			var toe := ground(p.x-s*2.91,p.z+1.3)
			var end := ground(p.x+s*2.93,p.z+2.24)
			stone.beam(toe+UP*0.11,end+UP*0.42,0.91,0.63,SHALE,UP,FRACTURE)
			for dz: float in [-0.22,0.22]:
				var pin := toe+FRONT*dz+UP*0.23
				rod(pin+RIGHT*s,pin-RIGHT*s*0.95,0.069,RUST,6)
				rod(pin-RIGHT*s*0.95,pin-RIGHT*s*1.76+UP*0.48,0.069,RUST,6)
		# Keep the original 15 draws per pocket. The other half of the
		# breach (including its collider) uses the same seeded stream.
		for k in 15:
			var run := 0.08 if k == 0 else roll(0.21,1.0)
			var offset := Vector3(roll(-0.83,0.83),0,roll(0.23,1.63))*run*radius
			var tilt := Vector3(roll(-0.16,0.15),roll(-PI,PI),roll(-0.14,0.14))
			var grade := clampi(roundi(radius*(1.0-run)*roll(0.55,1.14)),0,5)
			var embed := roll(-0.065,0.065)
			# Thin repeated groups along the training wall as it disappears.
			if k > (4 if version == 0 else 2) or (version == 2 and i > 5):
				continue
			var q := ground(p.x+offset.x,p.z+offset.z)
			stone.fitting(&"scree_%d" % grade, q+UP*embed, Basis.from_euler(tilt))
