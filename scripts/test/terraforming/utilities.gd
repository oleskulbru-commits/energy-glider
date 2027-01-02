extends "res://scripts/test/terraforming/kit.gd"

## The service corridor originally ran straight through one slab. Each half
## retains the same bore spacing but travels with its own piece of crust.
const EAST := Vector3.RIGHT
const NEAR := Vector3.BACK
const HEADING := -0.71
const LEFT_ANCHOR := Vector3(-7.2,-4.2,0.8)
const RIGHT_ANCHOR := Vector3(12.0,-2.8,-0.1)
const YELLOW := Color("ffc344")


func build(layout: Site) -> void:
	begin(layout, 3715)
	site.family = Site.UTILITY
	var left_anchor := LEFT_ANCHOR if site.anchors.is_empty() else site.anchors[0]
	var right_anchor := RIGHT_ANCHOR if site.anchors.is_empty() else site.anchors[1]
	site.offsets[0] = left_anchor - LEFT_ANCHOR
	site.offsets[1] = right_anchor - RIGHT_ANCHOR
	for side in 2:
		var left := side == 0
		var seat := Transform3D(Basis(UP,0.0 if left else PI),left_anchor if left else right_anchor)
		transform = seat
		abutment(left)
		var sign_z := 1.0 if left else -1.0
		stone_apron(sign_z)
		match version:
			0:
				var lower := Vector3(0, -2.86, -1.3 if left else 0.73)
				var tilt := Basis(NEAR, -0.13 if left else -0.44) * Basis(UP, -0.24 if left else 0.14)
				transform = seat * Transform3D(tilt, Vector3.ZERO)
				main(5.9 if left else 5.05, left)
				transform = seat * Transform3D(Basis(NEAR, -0.38 if left else -0.45), lower)
				service(5.15 if left else 7.25)
			1:
				exchanger(seat, left)
			2:
				cable_vault(sign_z)
		transform = seat
		catwalk(sign_z, (5.6 if left else 3.4) - 0.51 * version)
		pendants(sign_z)
		if left == (version != 1):
			_service_lift(sign_z)
		else:
			var hinge := Vector3(1.2,-2.1,2.84*sign_z)
			fitting(&"gallery_drop",hinge,Basis(NEAR,-1.47)*Basis(EAST,0.23*sign_z))
			cable(hinge+UP*2,hinge+Vector3(0.6,-5.27,0.72),0.62,0.087,RUST,1.46)
	transform = Transform3D.IDENTITY
	for i in 3:
		var a := left_anchor+Vector3(1.7+i*0.38,-2.84,2.21+i*0.10)
		var b := right_anchor+Vector3(-2.74,-3.46-i*0.31,2.75)
		cable(a,b, 5.9+i*1.77, 0.074 if i==0 else 0.047,BLACK if i!=1 else RUST, -1.5+i)
	if version == 2:
		for i in 6:
			var a := left_anchor + Vector3(1.1, 1.3 - 0.51 * i, 1.4 - 0.49 * i)
			var b := right_anchor + Vector3(-1.1, 1.3 - 0.51 * i, 1.4 - 0.49 * i)
			cable(a, b, 3.8 + 0.89 * i + roll(-0.57, 0.57), 0.113,
				GOLD if i == 1 else BLACK, roll(-2, 1))
	finish("Exposed service vaults")


func _service_lift(side: float) -> void:
	# One wall carries the shaft. Keep its outline clear of the pipes
	# and leave the entire centre of the jump unsupported.
	var head := Vector3(0.36,8.44-version*0.81,-3.35*side)
	var foot := head-UP*(head.y+14.0)
	var forward := Basis(UP,PI*0.5)
	fitting(&"hoist",head,forward)
	box(head,Vector3(3.36,0.41,2.08),DARK)
	site.failures.append(transform*(head+EAST*1.11))
	for s: float in [-1,1]:
		var row := head+NEAR*s*0.79
		var base := Vector3(0.32,-13.9,row.z)
		beam(row,base,0.24,0.26,STEEL)
		beam(row+EAST,base+EAST,0.155,0.21,YELLOW)
		beam(Vector3(-2.23,2.3,row.z),row,0.27,0.25,RUST)
		for j in 6:
			var a := base+UP*(3.3*j)
			beam(a,a+EAST,0.21,0.19,DARK)
			beam(a,a+UP*3.3+EAST,0.1,0.16,STEEL)
	# A skewed lift cage and dark recessed service entrance below the vault.
	var cage := Vector3(1.06,-9.04,head.z)
	var tilt := Basis(NEAR,-0.29)*Basis(UP,0.11)
	box(cage,Vector3(2.43,0.34,2.52),GOLD,tilt)
	for s: float in [-1,1]:
		var p := cage+tilt.z*s*1.15
		beam(p,p+tilt.y*2.71,0.21,0.23,RUST)
		beam(p+tilt.y*1.08-tilt.x,p+tilt.y*1.08+tilt.x,0.12,0.16,GOLD)
	rod(head+UP*0.98+EAST*0.61,cage+tilt.y*2.73,0.061,BLACK,6)
	beam(cage+tilt.y*2.7-tilt.z*1.2,cage+tilt.y*2.7+tilt.z*1.2,0.23,0.26,STEEL)
	box(foot+UP*3.62-EAST*0.85,Vector3(1.85,7.82,2.28),BLACK,Basis.IDENTITY,STONE)
	for j in 5:
		beam(foot+UP*(1.31*j)-NEAR,foot+UP*(1.31*j)+NEAR,0.22,0.25,RUST)


func abutment(left: bool) -> void:
	var side := 1.0 if left else -1.0
	fitting(&"portal")
	# Keep identification on the recessed lintel, clear of split services.
	fitting(&"eden_plate",Vector3(0.965,2.61,0),Basis(UP,PI*0.5))
	fitting(&"vault_cheek",Vector3(-0.62,0,side*4.24))
	# Stressed reinforcement emerges from the broken concrete and turns
	# back into the exposed strata. Nothing crosses the playable gap.
	for tier in 6:
		var root := Vector3(-0.67,1.8-1.13*tier,side*4.26)
		var reach := 0.51+0.21*sin(2.7*tier+version)
		var outer := root+NEAR*side*1.13
		var tooth := outer+EAST*reach-UP*(0.29+tier*0.053)
		sweep([root,outer-EAST*0.12,tooth,tooth+EAST*0.39-UP*0.17],
				[0.068,0.067,0.067,0.057],RUST,6)
		if tier%2 == 0:
			rod(outer-NEAR*side*0.21,outer-UP*1.36,0.05,DARK,6)
	box(Vector3(-5.63,-1,0),Vector3(11.1,8.1,8.35),Color("817266"),Basis.IDENTITY,STONE)
	for i in 9:
		var z := (i-4)*0.94
		var foot := roll(-6.85,-4.86)
		var top := roll(2.6,3.10)
		var edge := roll(0.05,0.34)
		box(Vector3(-2+edge,(top+foot)*0.5,z),Vector3(4.0,top-foot,0.93),STEEL.darkened(roll(0.10,0.34)),Basis.IDENTITY,STONE)
		var bar := Vector3(edge-0.28,foot+0.02,z)
		sweep([bar,bar-UP*roll(0.45,1.1),bar+Vector3(roll(-0.72,0.85),-roll(1.23,2.7),0.46)],
			[0.042,0.043,0.038], RUST,6)
	box(Vector3(0.24,-0.45,0),Vector3(0.36,6.42,5.08),DARK)
	for i in [-1,1]:
		var p := Vector3(0.44,0,i*2.41)
		beam(p-UP*4.44,p+UP*2.88,0.44,0.44,IVORY)
		beam(p-UP*1.9,p+UP*1.89,0.46,0.46,SEA)
		beam(p+UP*1.91,p+UP*2.37,0.47,0.47,YELLOW)
		for j in 5:
			var b := p+Vector3(0.25,2.51-j*1.5,0)
			rod(b-EAST*0.1,b+EAST*0.07,0.09,DARK,6)
	var sign_site := Vector3(0.64,0,3.33*side)
	box(sign_site, Vector3(0.45,4.64,1.29), IVORY)
	box(sign_site+Vector3(0.25,1.49,0), Vector3(0.07,1.16,1.27), YELLOW)
	stencil(sign_site+Vector3(0.31,1.49,0),Basis(UP,PI/2),["12", "24", "09"][version],0.83,DARK)
	var facing := Basis(UP,PI/2)
	cover(sign_site+EAST*0.214-UP*0.1, Vector2(1.18,1.44),0.098,DARK,facing)
	for i in 9:
		var lip := sign_site+Vector3(0.355,0.42-i*0.13,0)
		box(lip,Vector3(0.154,0.062,0.96),STEEL,Basis(NEAR, -0.43))
	# A terminal box feeds the smaller braided service lines.
	var junction := sign_site + EAST*0.21-UP*1.47
	cover(junction, Vector2(1.14,1.06),0.195,SEA,facing)
	cover(junction+EAST*0.184, Vector2(0.78,0.67),0.074,IVORY,facing)
	for z: float in [-0.41,0.41]:
		for y in [-0.39,0.39]:
			var bolt := junction+Vector3(0.19,y,z)
			rod(bolt,bolt+EAST*0.065,0.057,DARK,6)
		var feed := junction+NEAR*z+EAST*0.07-UP*0.49
		rod(feed,feed-UP*0.24,0.104,YELLOW,8)
		cable(feed-UP*0.22,feed-NEAR*side*0.5-UP*1.71-EAST*0.64,0.34,0.063,BLACK,0.18)
	# Torn cover slabs and broken rock on the portion of the vault exposed to the sun.
	for i in 8:
		var z := i-3.5
		var extension := roll(0.36,1.14)
		var nose := Vector3(-extension,2.99,z)
		var tilt := Basis(NEAR,roll(-0.086,0.0))
		box(nose-EAST*3.12,Vector3(6.6,0.45,0.98),Color("735347"),tilt,STONE)
		for k in 4:
			var center := nose-EAST*3.12+tilt*Vector3(roll(-1.38,2.91),0.24,roll(-0.34,0.34))
			var dims := Vector3(roll(0.44,1.76),roll(0.23,0.52),roll(0.42,1.27))
			talus(center,dims,Color("9e6047").darkened(roll(0,0.33)),tilt*Basis(UP,roll(-0.73,0.72))*Basis(EAST,roll(-0.23,0.2)))
	for step in 6:
		var p := Vector3(-step*0.93,1.9,side*4.22)
		beam(p-UP*6.91,p+UP*0.69,0.22,0.22,DARK)
		beam(p+NEAR*side*0.14,p+NEAR*side*0.14-UP*2,0.075,0.075, GOLD)
	for k in 4:
		var p := Vector3(0.68,0.16-k*0.56,-side*3.26)
		var end := p+Vector3(roll(1.5,3.34),-roll(0.14,2.22),roll(-0.7,0.4))
		rod(p-EAST*2.22,p,0.25,DARK,10)
		sweep([p,p+EAST*0.68,p.lerp(end,0.76)+UP*0.34,end],
			[0.144,0.145,0.145,0.145],RED if k==1 else STEEL,9,PAINT)
		rod(end,end+Vector3(0.10,-0.07,0.01),0.107,BLACK,8)


func talus(p: Vector3, size: Vector3, color: Color, axes: Basis) -> void:
	# Split pieces of the surrounding rock, lodged above the exposed vault.
	var corners := PackedVector3Array()
	for i in 7:
		var t := TAU*i/7.0
		corners.append(Vector3(cos(t),0,sin(t)) * roll(0.33,0.62))
	var apex := p + axes*(Vector3(0.12,0.70,-0.04)*size)
	for i in 7:
		var a := corners[i]
		var b := corners[(i+1)%7]
		var u := p + axes*((a*0.77+UP*0.36)*size)
		var v := p + axes*((b*0.77+UP*0.36)*size)
		panel(p+axes*((a-UP*0.54)*size),u,v,p+axes*((b-UP*0.54)*size),color,STONE)
		var n := (apex-u).cross(v-u).normalized()
		var start := vertices.size()
		var axis := u.direction_to(apex)
		for pt: Vector3 in [u,apex,v]:
			point(pt,n,Vector2((pt-u).dot(axis),(pt-u).dot(n.cross(axis))),color,STONE)
		triangle(start,start+1,start+2)


func spoke(angle: float) -> Vector3:
	return UP*cos(angle)+NEAR*sin(angle)


func cuff(x: float, width: float, radius: float, tint: Color, kind := PAINT) -> void:
	rod(EAST*x,EAST*(x+width),radius,tint,32,kind)


func main(length: float, left: bool) -> void:
	# A deep dark bore, layered cladding and the recessed seal behind the tear.
	cuff(-2,2.66,2.32,DARK)
	cuff(0.66,0.14,2.17,STEEL)
	cuff(0.80,0.20,2.10,YELLOW)
	cuff(1.00,0.14,1.88,BLACK)
	cuff(1.14,0.08,1.65,Color("0f0d14"),IRON)
	for i in 20:
		var p := EAST+spoke(i*TAU/20.0)*1.94
		rod(p,p+EAST*0.16,0.088,DARK,6)
	fitting(&"isolator", EAST*2.31)
	fitting(&"torn_jacket",EAST*(length-1.88),Basis(EAST,0.49 if left else -0.28))
	var n := 48
	var tear := PackedVector3Array()
	# Retain broad bent sheets with a few torn tabs where the seam has split.
	var phase := roll(0,TAU)
	for i in n:
		var t := i*TAU/n
		var crimp := sin(2*t+phase)*0.16 - cos(5*t)*0.08
		var split := int((i+2)%16)
		var tab := 0.62 if split == 2 or split == 3 else 0.0
		var rim := (1.57+crimp+tab*0.51+roll(-0.04,0.04))*spoke(t)
		var offset := 0.29*sin(t+1.7)+0.17*sin(t*4.0+phase)+roll(-0.11,0.11)
		tear.append(rim+EAST*(length+offset+tab))
	for i in n:
		var t := i*TAU/n
		var a := spoke(t)
		var b := spoke(t+TAU/n)
		var start := EAST*1.13
		var torn_a := tear[i]
		var torn_b := tear[(i+1)%n]
		var last := EAST*(length-0.78)
		var liner := Color("373237").darkened(roll(0.05,0.31))
		panel(start+1.52*a,start+1.52*b,last+1.52*b,last+1.52*a,IVORY)
		panel(last+1.52*a,last+1.52*b,torn_b,torn_a,STEEL)
		panel(start+1.38*b,start+1.38*a,last+1.38*a,last+1.38*b,liner,IRON)
		panel(last+1.38*b,last+1.38*a,torn_a-a*0.125,torn_b-b*0.125,liner,IRON)
		panel(torn_a,torn_b,torn_b-b*0.125,torn_a-a*0.125,IVORY)
		var seal := EAST*(length-1.33)
		panel(seal+1.39*a,seal+1.39*b,seal+1.29*b,seal+1.29*a,STEEL)
		panel(seal+1.29*b-EAST*0.14,seal+1.29*a-EAST*0.14,seal+1.29*a,seal+1.29*b,DARK)
		for x: float in [1.54,1.74, length-1.49, length-0.91]:
			var width := 0.115
			var p := a*1.56 + EAST*x
			var q := b*1.56 + EAST*x
			panel(p,q,q+EAST*width,p+EAST*width,DARK)
			panel(p,q,q-b*0.055,p-a*0.055,DARK)
			panel(q+EAST*width,p+EAST*width,p+EAST*width-a*0.055,q+EAST*width-b*0.055,STEEL)
		if i%4 == 0:
			beam(a*1.525+EAST*1.23,a*1.525+last,0.042,0.056,STEEL,a)
			if left and i==n/4:
				continue
			var latch := a*1.63+EAST*(length-1.15)
			beam(latch-0.47*EAST,latch+0.47*EAST,0.16,0.16,GOLD,a)
			for offset: float in [-0.34,0.34]:
				var pin := latch+EAST*offset
				rod(pin+a*0.074,pin+a*0.124,0.058,DARK,6)
	# Braided conductors pulled loose from the liner, visible inside the tear.
	for i in 3:
		var axis := spoke(-0.84+0.15*i)
		var a := axis*1.36+EAST*(length-1.71)
		var b := axis*1.19+EAST*(length-0.06+0.18*i)
		cable(a,b,0.24+0.084*i,0.048,BLACK if i!=1 else RUST)
		rod(b,b+EAST*0.18-UP*0.07,0.032,GOLD,6)
	if left:
		var p := NEAR*1.545+EAST*3.41
		box(p,Vector3(1.72,0.61,0.10),SEA)
		stencil(p+NEAR*0.061,Basis.IDENTITY,"WATER",0.39,IVORY)


func service(length: float) -> void:
	cuff(-5,5.58,1.11,DARK)
	cuff(0.58,length-0.58,0.74,GOLD)
	for i in 6:
		var at := lerpf(0.74,length-0.19,i/5.0)
		cuff(at,0.15,0.804,DARK if i%3==0 else STEEL)
	fitting(&"flange",EAST*length,Basis(EAST,-0.5))
	cuff(length+0.12,0.07,0.74,RUST)
	cuff(length+0.19,0.03,0.63,BLACK)
	for i in 12:
		var p := EAST*(length+0.11)+spoke(i*TAU/12.0)*0.834
		rod(p,p+EAST*0.11,0.043,DARK,6)



func catwalk(side: float, reach: float) -> void:
	var root := Vector3(0,-2.05,side*2.58)
	var edge := root + NEAR*side*0.66
	var slump := -0.18 if side>0.0 else -0.09
	var slope := Vector3(1,slump,0)
	for i: int in [-1,1]:
		var p := root+NEAR*i*0.59
		var tip := p+slope*(reach+roll(0.08,0.56))
		beam(p-EAST,tip,0.14,0.33,RUST)
		beam(p-EAST-UP*0.15,tip-UP*0.15,0.21,0.064,DARK)
		beam(p-UP*1.89,p+slope*2.64,0.16,0.16,STEEL)
	for j in int(reach/0.24):
		if j*0.24>reach-1.24 and rng.randf()<0.38:
			continue
		var p := root+slope*(0.24*j)+UP*0.18
		var dip := roll(0.0,0.55) if j*0.24>reach-0.78 else 0.0
		beam(p-NEAR*0.72*side,p+NEAR*0.79*side-UP*dip,0.212,0.092,STEEL.darkened(roll(0.0,0.44)))
	var prev := edge
	for j in 4:
		var offset := slope*(0.3+(reach-0.50)*j/3.0)
		var foot := edge+offset
		var lean := Vector3(0.44,-0.37,side*0.46) if j==3 else Vector3.ZERO
		var top := foot+UP*1.38+lean
		rod(foot-UP*0.14,top,0.056,YELLOW,7,PAINT)
		rod(foot-UP*0.12,foot+UP*0.32,0.087,DARK)
		rod(prev if j else edge+UP*1.38,top,0.067,YELLOW,7,PAINT)
		if j>0:
			rod(prev-UP*0.5,top-UP*0.5,0.044,STEEL,7)
		prev=top
	for i in 3:
		var loc := Vector3(1.7+i*0.38,-2.84,2.21+i*0.10) if side>0 else Vector3(2.74,-3.46-i*0.31,-2.75)
		beam(loc,Vector3(loc.x,-2+loc.x*slump,loc.z),0.09,0.11,DARK)
		rod(loc-EAST*0.23,loc+EAST*0.14,0.123,STEEL,8)


func pendants(side: float) -> void:
	for i in 6:
		var p := Vector3(0.42,-3.44+i*0.19,side*3.28)
		var elbow := p+Vector3(roll(0.42,1.79),0,side*roll(-0.14,0.26))
		var fall := Vector3(roll(-0.3,0.58),-roll(3.04,8.32),roll(-0.40,0.41))
		var end := elbow+fall
		var r := roll(0.054,0.093)
		rod(p-EAST*0.63,p+EAST*0.26,r*1.58,STEEL,7)
		sweep([p,elbow,elbow+Vector3(0.3,-0.23,0),elbow+fall*0.41+EAST*0.26,end],
			[r,r,r,r,r],GOLD if i%3==1 else BLACK,7)
		rod(end+UP*0.06,end-UP*0.15,r*0.67,RUST,6)



func stone_apron(side: float) -> void:
	# Split strata above and beside the cut. Keep every stone on the vault
	# side of the break, below the top of its host plate.
	for i in 20:
		var offset := roll(-3.7, 3.7)
		var height := 3.08 + 0.075 * sin(offset * 1.6)
		var tilt := Basis(UP, roll(-0.24, 0.24)) * Basis(NEAR, roll(-0.19, -0.07))
		var tint := Color("854932").darkened(roll(0.0, 0.31))
		talus(Vector3(-1.61, height, offset), Vector3(roll(2.1, 3.6), 0.52, roll(0.74, 1.76)), tint, tilt)
	for tier in 6:
		var y := 2.68 - tier * 0.49
		for j in 3:
			var rock := Vector3(-3.48 + roll(-0.74, 0.5), y, side * (3.95 + roll(-0.31, 0.37)))
			var rot := Basis(NEAR, roll(-0.38, 0.04)) * Basis(UP, side * roll(-0.24, 0.15))
			talus(rock, Vector3(roll(3.19, 5.93), 0.86, 1.95),
				Color("864a35").darkened(roll(0.18, 0.53)), rot)


func exchanger(seat: Transform3D, left: bool) -> void:
	# Separate insulated supply and return lines. One rack is still intact,
	# the other hangs on the bottom flange and its last two support brackets.
	var side := 1.0 if left else -1.0
	for row in 2:
		for column in 2:
			var line := Vector3(0, 0.91 - 2.19 * row, (0.94 - 1.88 * column) * side)
			var angle := -0.16 - 0.34 * row + roll(-0.08, 0.06)
			var tilt := Basis(NEAR, angle) * Basis(UP, (column - 0.5) * 0.28 * side)
			transform = seat * Transform3D(tilt, line)
			var tint := Color("cf5b32") if row == 0 else Color("499192")
			var reach := roll(3.1, 6.4) + 0.56 * column
			cuff(-0.5, 1.27, 0.94, DARK)
			cuff(0.77, 0.16, 0.91, IVORY)
			cuff(0.93, reach - 0.93, 0.66, tint)
			fitting(&"radiator", EAST*1.65)
			cuff(reach-0.57, 0.15, 0.67, IVORY)
			if (column+row)%2==0:
				fitting(&"torn_wrap",EAST*(reach-1.34),Basis(EAST,column*1.32+side))
			fitting(&"flange",EAST*(reach-0.19),Basis(EAST,side*(row+column*1.41)))
			cuff(reach-0.29, 0.29, 0.72, DARK)
			cuff(reach, 0.1, 0.74, STEEL)
			cuff(reach+0.1, 0.023, 0.54, BLACK, IRON)
			# Recessed tube bundle inside each severed heat exchanger.
			for j in 7:
				var at := EAST*(reach+0.12)
				if j > 0:
					at += spoke(TAU*j/6.0)*0.324
				var bend := float((j+row*5+column)%4)
				var tip := at+EAST*(0.077+0.047*bend*bend)-UP*(0.016*bend*bend)
				rod(at,tip,0.137,RUST,8)
				rod(tip-EAST*0.007,tip+EAST*0.018,0.09,BLACK,8)
			cuff(reach-0.99, 0.062, 0.688, DARK, IRON)
			cuff(reach-0.88, 0.081, 0.693, GOLD)
			for k in 8:
				var bolt := EAST * reach + spoke(TAU * k / 8.0) * 0.65
				rod(bolt, bolt + EAST * 0.18, 0.062, GOLD, 6)
	transform = seat
	for k in 7:
		var foot := Vector3(0.51, -2.72, -1.69 + 0.53 * k)
		var tip := foot + Vector3(roll(1.43, 3.63), -roll(1.1, 3.0), roll(-0.3, 0.33))
		beam(foot - EAST, tip, 0.15, 0.37, STEEL)


func cable_vault(side: float) -> void:
	# Cable trays torn clear of the wall, with only the thicker umbilicals intact.
	for row in 3:
		var shelf := Vector3(0.64, 1.2 - row * 1.49, 0)
		fitting(&"conduit_hood", shelf)
		var arm := Vector3(roll(1.1, 2.93), -0.17 - row * 0.29, 0)
		for edge: int in [-1, 1]:
			var foot := shelf + Vector3(0.28, -0.53, 2.07 * edge)
			beam(foot, foot + arm, 0.18, 0.24, GOLD)
		for j in 7:
			var slat := shelf + arm * (j / 6.0) + Vector3(0.27, -0.59, 0)
			beam(slat - NEAR * 2.11, slat + NEAR * 2.11, 0.11, 0.14, STEEL)
		for j in 8:
			var socket := shelf + Vector3(0.33, -0.08, side * (1.72 - 0.49 * j))
			var tip := socket + arm + Vector3(roll(0.43, 1.91), -roll(0.09, 0.27), 0)
			var end := tip + Vector3(roll(-1.15, 0.79), -roll(1.1, 7.2), roll(-0.88, 0.77))
			var tint: Color = [DARK, BLACK, RED, BLACK, SEA, GOLD, DARK, BLACK][j]
			rod(socket, socket + EAST * 0.36, 0.224, STEEL, 8)
			var axis := arm.normalized()
			rod(socket+axis*0.34,socket+axis*0.55,0.186,DARK,8)
			rod(socket+axis*0.53,socket+axis*0.62,0.175,IVORY if j%3 else GOLD,8)
			rod(tip-axis*0.41,tip-axis*0.29,0.169,STEEL,8)
			sweep([socket, socket + arm, tip, tip + Vector3(0.27,-0.45,0), end],
				[0.152, 0.152, 0.141, 0.142, 0.138], tint, 8)
			rod(end + UP * 0.08, end - UP * 0.22, 0.097, RUST, 7)
			if (row+j)%3 == 0:
				# Fine copper tails come out of the sheared insulating cap.
				for wire in 3:
					var stray := end+NEAR*0.048*(wire-1)-UP*0.18
					var tip_wire := stray+Vector3(wire*0.12-0.18,-0.49-0.14*wire,side*(wire-1)*0.17)
					sweep([stray,stray-UP*0.14,tip_wire],[0.029,0.028,0.021],
							GOLD if wire==0 else RUST,5)
