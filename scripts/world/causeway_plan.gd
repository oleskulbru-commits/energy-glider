extends RefCounted

const NAMES := ["Diamond","Crossover","Serpent","Funnel"]
const WIDTHS := [32.0,40.0,48.0,56.0,64.0]
const MIN_LENGTH := 90.0
const MAX_LENGTH := 560.0
# Lateral control points relative to the straight jump lane. One safe
# route always meets it at the first fork, before any mandatory commitment.
const PROFILES := [
	[[-440,0,90,-165,-395],[440,310,265,340,415]],
	[[-440,0,270,120,-155],[440,270,85,-205,-400]],
	[[-440,0,175,45,-225],[440,355,440,290,110]],
	[[-440,0,130,110,330],[440,245,130,-135,-400]]
]
class Plan:
	var rises := {}
	var kind: int
	var length_m: float
	var lines: Array[Vector4] = []
	var widths := PackedFloat32Array()
	var gaps: Array[Vector2] = []
	var recovery := {}
	var ramp_sides := {}
	var safe_count := 0
	var shortcut: float
	var paths: Array[PackedVector2Array] = []

static func generate(world_seed: int, forced := -1) -> Plan:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed,"causeway-level-1"])
	var roll := rng.randi_range(0,3)
	var kind := forced if forced >= 0 else roll
	for trial in 128:
		var plan := _candidate(rng,kind)
		if valid(plan):
			return plan
	# Deterministic known-good candidate stream if a seed exhausts its budget.
	rng.seed = hash([0,"causeway-level-1"])
	rng.randi_range(0,3)
	var fallback := _candidate(rng,kind)
	while not valid(fallback):
		fallback = _candidate(rng,kind)
	return fallback

static func _candidate(rng: RandomNumberGenerator, kind: int) -> Plan:
	var p := Plan.new()
	p.kind = kind
	# Entrance spacing is independent of the westbound length.
	p.length_m = rng.randf_range(1000,1250)
	var quarter := p.length_m/4
	var mirror := -1.0 if rng.randf()<0.5 else 1.0
	var scale := rng.randf_range(0.83,1.03)*mirror
	var spread := rng.randf_range(400,500)
	var fork := quarter+rng.randf_range(-16,16)
	var join := rng.randf_range(100,155)*scale+p.shortcut
	for lane in 2:
		var points := PackedVector2Array()
		for j in 5:
			var x := quarter*j
			var z := float(PROFILES[kind][lane][j])*scale+p.shortcut
			if j==0:
				z = spread*mirror*(-1 if lane==0 else 1)
			if j>0 and j<4:
				x += rng.randf_range(-18,18)
				z += rng.randf_range(-32,32)
			if j==1:
				x = fork
				if lane==0:
					z = p.shortcut
			if kind==3 and j==2:
				x = quarter*2
				z = join
			points.append(Vector2(x,z))
		p.paths.append(points)
		for j in 4:
			var a := points[j]
			var b := points[j+1]
			var dir := a.direction_to(b)
			if j>0:
				a -= dir*14
			if j<3:
				b += dir*14
			# Keep short links flush and straight, away from the jump lane.
			var splits := p.lines.size()-(lane*4+j)
			if splits<3 and (rng.randf()<0.34 or (splits==0 and j==3)):
				var cut := rng.randf_range(MIN_LENGTH+1, minf(160,a.distance_to(b)-MIN_LENGTH-1))
				var mid := a+dir*cut
				var tip := mid+dir*2.0
				p.lines.append(Vector4(a.x,a.y,tip.x,tip.y))
				a = mid-dir*2.0
			if j in [1,2]:
				p.recovery[p.lines.size()] = 0.5
			p.lines.append(Vector4(a.x,a.y,b.x,b.y))
	p.safe_count = p.lines.size()
	# Four or five shortcut spans. The first joint is always solid.
	var count := 5 if p.length_m>1130 and rng.randf()<0.5 else 4
	var gap_count := rng.randi_range(1,count-2)
	var skip := rng.randi_range(2,count-1)
	var start := 0.0
	for j in range(1,count+1):
		var x := fork+(p.length_m-fork)*(j-1)/(count-1)
		var cut := j>1 and j<count and (gap_count==count-2 or (j==skip if gap_count==1 else j!=skip))
		var overlap := 0.0 if j==count else 12.0
		if cut:
			overlap = -rng.randf_range(5,11)
			p.gaps.append(Vector2(x,p.shortcut))
		p.lines.append(Vector4(start,p.shortcut,x+overlap,p.shortcut))
		start = x-overlap
	# Keep entrances, exits and jump landings forgiving. Narrow links
	# only occur inside continuous routes.
	var narrow_link := false
	for i in p.lines.size():
		var line := p.lines[i]
		var interior := i<p.safe_count and line.x>0 and line.z<p.length_m-0.1
		var size := rng.randi_range(0 if interior else 2,WIDTHS.size()-1)
		if interior and not narrow_link:
			size = rng.randi_range(0,1)
			narrow_link = true
		p.widths.append(WIDTHS[size])
	# Recovery slopes lead outwards from the two main routes.
	for gap in p.gaps:
		for i in range(p.safe_count,p.lines.size()):
			var line := p.lines[i]
			if line.x > gap.x:
				p.recovery[i] = 55.0/(line.z-line.x)
				break
	for i in p.recovery:
		var line := p.lines[i]
		var at := Vector2(line.x,line.y).lerp(Vector2(line.z,line.w),p.recovery[i])
		var best := -INF
		for side in [-1.0,1.0]:
			var clearance := INF
			for k in p.lines.size():
				var other := p.lines[k]
				var a := Vector2(other.x,other.y)
				var b := Vector2(other.z,other.w)
				for d in [55,85,105]:
					var v := at+Vector2(0,side*d)
					clearance = minf(clearance,v.distance_to(Geometry2D.get_closest_point_to_segment(v,a,b))-p.widths[k]*0.5)
			if clearance>best:
				best = clearance
				p.ramp_sides[i] = side
		if best<3:
			p.ramp_sides.erase(i)
	return p

static func valid(p: Plan) -> bool:
	if p.lines.size()<12 or p.lines.size()>16 or p.gaps.is_empty() or p.gaps.size()>3:
		return false
	if p.ramp_sides.size()!=p.recovery.size():
		return false
	for path in p.paths:
		var previous := Vector2.RIGHT
		for j in 4:
			var heading := path[j].direction_to(path[j+1])
			if absf(previous.angle_to(heading)) > deg_to_rad(75):
				return false
			previous = heading
	for line in p.lines:
		var a := Vector2(line.x,line.y)
		var b := Vector2(line.z,line.w)
		if maxf(absf(a.y),absf(b.y))>500 or a.distance_to(b)<MIN_LENGTH or a.distance_to(b)>MAX_LENGTH:
			return false
		if a.y==p.shortcut and b.y==p.shortcut:
			continue
		for gap in p.gaps:
			if gap.distance_to(Geometry2D.get_closest_point_to_segment(gap,a,b))<48:
				return false
	for i in p.recovery:
		var line := p.lines[i]
		var x := lerpf(line.x,line.z,p.recovery[i])
		for gap in p.gaps:
			if absf(x-gap.x)<32 and i<p.safe_count and absf(lerpf(line.y,line.w,0.5)-gap.y)<125:
				return false
	for i in [0,4]:
		if absf(p.paths[0][i].y-p.paths[1][i].y)<48:
			return false
	for i in range(p.safe_count+1,p.lines.size()):
		var gap := p.lines[i].x-p.lines[i-1].z
		if gap>0 and (gap<10 or gap>22):
			return false
	return true


static func playtest(world_seed: int, level: int, forced := -1) -> Plan:
	return generate(world_seed,forced) if level==1 else _advanced(world_seed,level)


static func _advanced(world_seed: int, level: int) -> Plan:
	var p := Plan.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed,"causeway",level])
	p.length_m = rng.randf_range(1200,1400) if level==2 else rng.randf_range(1400,1700)
	var stage := p.length_m/level
	var spacing := rng.randf_range(400,500)
	var lanes := [-spacing,0.0,spacing]
	var mirror := rng.randi_range(0,1)
	for j in level:
		var x := j*stage
		var turn := x+stage*0.54
		var lip := x+stage*0.78
		var gap := rng.randf_range(17,22) if level==2 else rng.randf_range(26,32)
		var swap := (j+mirror)%2
		var next := lanes.duplicate()
		next[swap] = lanes[swap+1]
		next[swap+1] = lanes[swap]
		for k in 3:
			var z: float = next[k]
			var width := float(rng.randi_range(7,10)*4) if level==2 else float(rng.randi_range(6,9)*4)
			var dir := Vector2(turn-x,z-lanes[k]).normalized()
			var a := Vector2(x,lanes[k])-dir*(8.0 if j>0 else 0.0)
			var b := Vector2(turn,z)+dir*8.0
			# Trim the junction overlap at the edge of the kilometre-wide course.
			a.y = clampf(a.y,-500,500)
			b.y = clampf(b.y,-500,500)
			p.lines.append(Vector4(a.x,a.y,b.x,b.y))
			p.widths.append(width)
			# The same lane stays continuous through the crossover on level two.
			var bypass := level==2 and k==2-mirror*2
			var end := lip+4 if bypass else lip
			var landing := lip if bypass else lip+gap
			if not bypass:
				p.gaps.append(Vector2(lip+gap*0.5,z))
				p.rises[p.lines.size()] = 7.0 if level==2 else 14.0
			p.lines.append(Vector4(turn-8,z,end,z))
			p.widths.append(width)
			if is_zero_approx(z) or (level==2 and bypass):
				p.recovery[p.lines.size()] = 0.52
				p.ramp_sides[p.lines.size()] = (1.0 if z>=0 else -1.0)
			p.lines.append(Vector4(landing,z,x+stage,z))
			p.widths.append(width+4)
		lanes = next
	return p
