extends RefCounted

const NAMES := ["Diamond","Crossover","Serpent","Funnel"]
const WIDTHS := [32.0,40.0,48.0,56.0,64.0]
const MIN_LENGTH := 90.0
const MAX_LENGTH := 560.0
const DETOUR_HALF := 54.0
# Keep crossings inside straight runs, clear of end joints. The middle
# lane remains a single straight line through each optional jump.
const PROFILES := [
	[[-440,-160,150,275,95],[440,325,380,450,285]],
	[[-440,-155,155,325,435],[440,365,330,120,-150]],
	[[-440,-135,160,145,-140],[440,305,395,370,155]],
	[[-440,-160,145,125,405],[440,400,335,285,110]]
]
class Plan:
	# Broken span index -> intact span index, ordered from entry to exit.
	var crossings := {}
	var bridges := {}
	var rises := {}
	var kind: int
	var length_m: float
	var lines: Array[Vector4] = []
	var widths := PackedFloat32Array()
	var gaps: Array[Vector2] = []
	var recovery := {}
	var ramp_sides := {}
	var paired_recovery := {}
	var safe_count := 0
	var detour := -1
	var connector: Vector2
	var connector_radius: float
	var connector_target := -1
	var shortcut: float
	var paths: Array[PackedVector2Array] = []

static func generate(world_seed: int, forced := -1) -> Plan:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed,"causeway-level-1"])
	var roll := rng.randi_range(0,3)
	var kind := forced if forced >= 0 else roll
	# A tested fallback stream keeps very rare rejection streaks bounded.
	for seed_value in [world_seed,42]:
		rng.seed = hash([seed_value,"causeway-level-1"])
		rng.randi_range(0,3)
		for attempt in 256:
			var plan := _candidate(rng,kind)
			if _fit_bowl_routes(plan,world_seed) and valid(plan) and _classify(plan,world_seed,1):
				var connected := _connect_paths(plan)
				if kind==0 and not connected:
					continue
				return plan
	push_error("No valid route for layout %d" % kind)
	return null

# Reject contact between unrelated edges and crossings too close to a bend
# for the two fragments. Each broken shaft must have a single fracture.
static func _classify(p: Plan, world_seed: int, tier: int) -> bool:
	var roll := RandomNumberGenerator.new()
	roll.seed = hash([world_seed,tier,"crossing-style"])
	for i in p.lines.size():
		var l := p.lines[i]
		var a := Vector2(l.x,l.y)
		var b := Vector2(l.z,l.w)
		for k in range(i+1,p.lines.size()):
			var r := p.lines[k]
			var c := Vector2(r.x,r.y)
			var d := Vector2(r.z,r.w)
			if b.distance_to(c)<0.01 or a.distance_to(d)<0.01:
				continue
			# Collinear jump ends are separated by a deliberate air gap.
			if a.y==b.y and c.y==d.y and a.y==c.y:
				continue
			var hit = Geometry2D.segment_intersects_segment(a,b,c,d)
			if hit==null:
				var pair := Geometry2D.get_closest_points_between_segments(a,b,c,d)
				if pair[0].distance_to(pair[1])<(p.widths[i]+p.widths[k])*0.5+3:
					return false
				continue
			var broken := i if tier==1 or i%9==3 else k
			var intact := k if broken==i else i
			if p.crossings.has(broken) or p.crossings.has(intact) or broken in p.crossings.values():
				return false
			var axis := a.direction_to(b)
			var other := c.direction_to(d)
			var sine := absf(axis.cross(other))
			if sine<0.56:
				return false
			var margin := (p.widths[i]+p.widths[k])*0.5/sine+8
			if minf(a.distance_to(hit),b.distance_to(hit))<margin or minf(c.distance_to(hit),d.distance_to(hit))<margin:
				return false
			var line := p.lines[broken]
			var reach := minf(Vector2(line.x,line.y).distance_to(hit),Vector2(line.z,line.w).distance_to(hit))
			if reach<maxf(116,margin+62):
				return false
			p.crossings[broken] = intact
			p.bridges[broken] = roll.randf()<0.5
	return not p.crossings.is_empty()

# A side transfer needs clear stone on BOTH sides of the bowl. Search
# along the central shortcut, keeping jump landings and recovery toes free.
static func _connect_paths(p: Plan) -> bool:
	for i in range(p.safe_count+1,p.lines.size()):
		var road := p.lines[i]
		for x in range(ceili(road.x+60),int(road.z-45),10):
			for side in [-1,1]:
				for radius in [56.0,68.0,80.0,92.0]:
					var at := Vector2(x,side*(radius+p.widths[i]*0.5+12))
					var target := -1
					var clear := true
					for k in p.lines.size():
						var line := p.lines[k]
						var a := Vector2(line.x,line.y)
						var b := Vector2(line.z,line.w)
						var near := Geometry2D.get_closest_point_to_segment(at,a,b)
						var gap: float = near.distance_to(at)-p.widths[k]*0.5-radius
						if gap<10:
							clear = false
							break
						if p.recovery.has(k):
							var base := a.lerp(b,p.recovery[k])
							var toe := base+Vector2(0,120*p.ramp_sides[k])
							if at.distance_to(Geometry2D.get_closest_point_to_segment(at,base,toe))<radius+45:
								clear = false
								break
						if k<p.safe_count and gap<30 and not p.crossings.has(k) and absf(near.x-x)<55 and near.distance_to(a)>32 and near.distance_to(b)>32:
							target = k
					if clear and target>=0:
						p.connector = at
						p.connector_radius = radius
						p.connector_target = target
						return true
	return false

static func _fit_bowl_routes(p: Plan,world_seed: int) -> bool:
	# Use the two existing entrance shafts. Trimming their shared ends
	# removes both stone and wind without disturbing any later crossings.
	if p.detour<0:
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed,p.kind,"bowl chain"])
	var spacing := 100.0+rng.randf_range(80,94)
	var start := p.paths[0][0]
	var end := p.paths[0][1]
	var axis := start.direction_to(end)
	var lead := minf(96,start.distance_to(end)-80-spacing)
	if lead<66:
		return false
	var launch := start+axis*lead
	var landing := launch+axis*spacing
	p.lines[0] = Vector4(start.x,start.y,launch.x,launch.y)
	p.lines[1] = Vector4(landing.x,landing.y,end.x,end.y)
	var a := p.paths[1][0]
	var b := p.paths[1][1]
	var middle := a.lerp(b,0.5)
	var offset := a.direction_to(b)*DETOUR_HALF
	p.lines[p.detour] = Vector4(a.x,a.y,middle.x-offset.x,middle.y-offset.y)
	p.lines[p.detour+1] = Vector4(middle.x+offset.x,middle.y+offset.y,b.x,b.y)
	p.widths[1] = p.widths[0]
	p.widths[p.detour] = 56
	p.widths[p.detour+1] = 56
	if not p.widths.has(32) and not p.widths.has(40):
		p.widths[3] = 40
	return true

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
			points.append(Vector2(x,z))
		p.paths.append(points)
		for j in 4:
			var a := points[j]
			var b := points[j+1]
			var dir := a.direction_to(b)
			if j==0 and (lane==0 or rng.randf()<0.5):
				if lane==1:
					p.detour = p.lines.size()
				var mid := a+dir*rng.randf_range(95,157)
				p.lines.append(Vector4(a.x,a.y,mid.x,mid.y))
				a = mid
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
		var half_gap := 0.0
		if cut:
			half_gap = rng.randf_range(5,11)
			p.gaps.append(Vector2(x,p.shortcut))
		p.lines.append(Vector4(start,p.shortcut,x-half_gap,p.shortcut))
		start = x+half_gap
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
				if k==i:
					continue
				var other := p.lines[k]
				var a := Vector2(other.x,other.y)
				var b := Vector2(other.z,other.w)
				if i>=p.safe_count:
					# Check the entire ride, including the quicksand beyond the toe.
					var pair := Geometry2D.get_closest_points_between_segments(at,at+Vector2(0,side*120),a,b)
					clearance = minf(clearance,pair[0].distance_to(pair[1])-p.widths[k]*0.5)
					continue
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
	for i in p.lines.size():
		var line := p.lines[i]
		var a := Vector2(line.x,line.y)
		var b := Vector2(line.z,line.w)
		var minimum := 60.0 if i in [0,1,p.detour,p.detour+1] else MIN_LENGTH
		if maxf(absf(a.y),absf(b.y))>500 or a.distance_to(b)<minimum or a.distance_to(b)>MAX_LENGTH:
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
	if level==1:
		return generate(world_seed,forced)
	var advanced := _advanced(world_seed,level)
	var ok := _classify(advanced,world_seed,level)
	assert(ok and advanced.crossings.size()==level)
	return advanced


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
		# Swap the same pair back, keeping the third route clear.
		var swap := mirror
		var next := lanes.duplicate()
		next[swap] = lanes[swap+1]
		next[swap+1] = lanes[swap]
		for k in 3:
			var z: float = next[k]
			var width := float(rng.randi_range(7,10)*4) if level==2 else float(rng.randi_range(6,9)*4)
			p.lines.append(Vector4(x,lanes[k],turn,z))
			p.widths.append(width)
			# The same lane stays continuous through the crossover on level two.
			var bypass := level==2 and k==2-mirror*2
			var end := lip
			var landing := lip if bypass else lip+gap
			if not bypass:
				p.gaps.append(Vector2(lip+gap*0.5,z))
				p.rises[p.lines.size()] = 7.0 if level==2 else 14.0
			p.lines.append(Vector4(turn,z,end,z))
			p.widths.append(width)
			if bypass:
				p.recovery[p.lines.size()] = 0.52
				p.ramp_sides[p.lines.size()] = (1.0 if z>=0 else -1.0)
			else:
				# Both sides of every jump landing, beyond the jump's far lip.
				p.recovery[p.lines.size()] = 0.5
				p.ramp_sides[p.lines.size()] = 1.0
				p.paired_recovery[p.lines.size()] = true
			p.lines.append(Vector4(landing,z,x+stage,z))
			p.widths.append(width+4)
		lanes = next
	return p
