extends RefCounted

const NAMES := ["Diamond","Crossover","Serpent","Funnel"]
enum Style { CROSSING, ARCHIPELAGO, RACEWAY, PLAYGROUND, SHATTERING, LABYRINTH }
const PERSONALITIES := ["The Crossing","The Archipelago","The Raceway","The Playground","The Shattering","The Labyrinth"]
const RACE_LINES := [[-440,-345,-270,-295,-380],[440,375,320,245,230]]
const LAB_BRANCH := 292.0
const WIDTHS := [32.0,40.0,48.0,56.0,64.0]
const MIN_LENGTH := 90.0
const MAX_LENGTH := 560.0
const DETOUR_HALF := 54.0
# Keep crossings inside straight runs, clear of end joints.
const PROFILES := [
	[[-440,-160,211,275,95],[440,325,380,450,285]],
	[[-440,-155,155,399,435],[440,365,330,274,-110]],
	[[-440,-135,160,270,-100],[440,305,395,390,245]],
	[[-440,-160,145,125,405],[440,400,335,285,110]]
]
class Plan:
	# Broken span index -> intact span index, ordered from entry to exit.
	var crossings := {}
	var bridges := {}
	var rises := {}
	var kind: int
	var personality := -1
	var outer_lane := -1
	var collapse_distance := INF
	var island_chain := false
	var uninterrupted := false
	var length_m: float
	var lines: Array[Vector4] = []
	var widths := PackedFloat32Array()
	var west_arch := -1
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

static func generate(world_seed: int, forced := -1, personality := -1) -> Plan:
	var rng := RandomNumberGenerator.new()
	var kind := forced
	# Explicit geometry presets retain the original asset playtest.
	if forced<0:
		if personality<0:
			personality = hash([world_seed,"causeway personality"])%Style.size()
		kind = [1,3,3,0,2,0][personality]
	else:
		personality = -1
	# A tested fallback stream keeps very rare rejection streaks bounded.
	for seed_value in [world_seed,42]:
		rng.seed = hash([seed_value,"causeway-level-1"])
		rng.randi_range(0,3)
		for attempt in 256:
			var plan := _candidate(rng,kind,personality)
			if _fit_bowl_routes(plan,world_seed) and valid(plan) and _classify(plan,world_seed,1) and requires_steering(plan):
				if personality==Style.RACEWAY:
					return plan
				if personality==Style.CROSSING and plan.crossings.size()<2:
					continue
				var connected := _connect_paths(plan)
				if kind==0 and not connected:
					continue
				return plan
	push_error("No valid route for layout %d" % kind)
	return null

# A fixed heading between any two entrance and exit decks lies inside
# the band interpolated between their widths. Include *all* lanes at
# each checkpoint so a straight shortcut across an intersection counts.
static func requires_steering(p: Plan) -> bool:
	var routes := p.lines.duplicate()
	if p.west_arch>=0:
		var span := p.lines[p.west_arch]
		routes.append(Vector4(span.z,span.w,p.lines[p.west_arch+1].x,span.w))
	var entries: Array[Vector2] = []
	var exits: Array[Vector2] = []
	for line in p.lines:
		if line.x==0:
			entries.append(Vector2(0,line.y))
		if is_equal_approx(line.z,p.length_m):
			exits.append(Vector2(p.length_m,line.w))
	for a in entries:
		for b in exits:
			var blocked := false
			for j in range(1,40):
				var at := a.lerp(b,j/40.0)
				var clear := true
				for line in routes:
					var closest := Geometry2D.get_closest_point_to_segment(at,Vector2(line.x,line.y),Vector2(line.z,line.w))
					# Two full half-widths, even across small jump gaps.
					if at.distance_squared_to(closest)<=64.0*64.0:
						clear = false
						break
				if clear:
					blocked = true
					break
			if not blocked:
				return false
	return true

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
	return not p.crossings.is_empty() or p.personality==Style.RACEWAY

# A side transfer needs clear stone on BOTH sides of the bowl. Search
# along the central shortcut, keeping jump landings and recovery toes free.
static func _connect_paths(p: Plan) -> bool:
	for i in range(p.safe_count+1,p.lines.size()):
		var road := p.lines[i]
		if road.y!=0 or road.w!=0:
			continue
		for x in range(ceili(road.x+60),int(road.z-45),10):
			for side in [-1,1]:
				for radius in [56.0,68.0,80.0,92.0]:
					var at := Vector2(x,side*(radius+p.widths[i]*0.5+12))
					if p.personality==Style.LABYRINTH and side==signf(p.paths[1][0].y) and x<LAB_BRANCH+radius+55:
						continue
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
	if p.uninterrupted:
		return true
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed,p.kind,"bowl chain"])
	var spacing := 100.0+rng.randf_range(80,94)
	if p.island_chain:
		# Allow extra jump margin on the uneven fractured takeoff.
		spacing = 164.0 if p.personality==Style.SHATTERING else 174.0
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

static func _candidate(rng: RandomNumberGenerator, kind: int, personality: int) -> Plan:
	var p := Plan.new()
	p.kind = kind
	p.personality = personality
	p.island_chain = personality in [Style.ARCHIPELAGO,Style.SHATTERING]
	p.uninterrupted = personality in [Style.CROSSING,Style.RACEWAY,Style.LABYRINTH]
	var racing := personality==Style.RACEWAY
	# Entrance spacing is independent of the westbound length.
	p.length_m = rng.randf_range(1000,1250)
	var quarter := p.length_m/4
	var mirror := -1.0 if rng.randf()<0.5 else 1.0
	var scale := rng.randf_range(0.83,1.03)*mirror
	var spread := rng.randf_range(400,500)
	var fork := quarter+rng.randf_range(-16,16)
	# Reserve a parallel run for a four-island branch before the bowl link.
	if personality==Style.LABYRINTH:
		spread = rng.randf_range(415,430)
		fork = rng.randf_range(325,345)
	for lane in 2:
		var points := PackedVector2Array()
		for j in 5:
			var x := quarter*j
			var profile = RACE_LINES if racing else PROFILES[kind]
			var z := float(profile[lane][j])*scale+p.shortcut
			if j==0:
				z = spread*mirror*(-1 if lane==0 else 1)
			if j>0 and j<4:
				x += rng.randf_range(-18,18)
				z += rng.randf_range(-32,32)
			if j==1:
				x = fork
				if personality==Style.LABYRINTH and lane==1:
					z = spread*mirror
			points.append(Vector2(x,z))
		p.paths.append(points)
		for j in 4:
			var a := points[j]
			var b := points[j+1]
			var dir := a.direction_to(b)
			if j==0 and (lane==0 or personality>=0 or rng.randf()<0.5):
				if lane==1:
					p.detour = p.lines.size()
				var mid := a+dir*rng.randf_range(95,157)
				p.lines.append(Vector4(a.x,a.y,mid.x,mid.y))
				a = mid
			if j in [1,2]:
				p.recovery[p.lines.size()] = 0.5
			p.lines.append(Vector4(a.x,a.y,b.x,b.y))
	p.safe_count = p.lines.size()
	if racing:
		_race_center(p,rng,mirror)
	else:
		_shortcut(p,rng,fork,mirror)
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
		if racing:
			size = maxi(3,size)
		elif personality==Style.SHATTERING and interior:
			size = mini(1,size)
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

static func _race_center(p: Plan,rng: RandomNumberGenerator,mirror: float) -> void:
	# Straight run-in and exit meet the dunes squarely. Each apex pulls
	# the full riding surface well away from the original westbound line.
	var a := Vector2.ZERO
	var first := rng.randf_range(64,82)*mirror
	var second := -rng.randf_range(64,82)*mirror
	var points := [Vector2(0.12,0),Vector2(0.31,first),Vector2(0.5,0),
		Vector2(0.69,second),Vector2(0.88,0),Vector2(1,0)]
	for i in points.size():
		var b: Vector2 = points[i]
		b.x *= p.length_m
		if i in [2,4]:
			p.recovery[p.lines.size()] = 0.5
		p.lines.append(Vector4(a.x,a.y,b.x,b.y))
		a = b

static func _shortcut(p: Plan,rng: RandomNumberGenerator,fork: float,mirror: float) -> void:
	# Turn early enough that coasting off the edge cannot reach the exit.
	# Finish turning before any jump, with a straight takeoff and landing.
	var side := -mirror if p.kind in [0,3] else mirror
	var offset := side*rng.randf_range(130,146)
	var early := p.kind in [1,2] or p.personality==Style.ARCHIPELAGO
	var late := p.kind in [0,3]
	var first := p.length_m*rng.randf_range(0.49,0.52)
	var bend := first+112 if early else p.length_m*0.61
	var apex := p.length_m*0.745
	p.lines.append(Vector4(0,0,fork,0))
	if early:
		var gap := rng.randf_range(6,11)
		p.lines.append(Vector4(fork,0,first-gap,0))
		p.gaps.append(Vector2(first,0))
		p.lines.append(Vector4(first+gap,0,bend,0))
	else:
		p.lines.append(Vector4(fork,0,bend,0))
	p.lines.append(Vector4(bend,0,apex,offset))
	if late:
		var gap := rng.randf_range(5,10)
		var last := p.length_m*0.86
		p.lines.append(Vector4(apex,offset,last-gap,offset))
		p.gaps.append(Vector2(last,offset))
		p.lines.append(Vector4(last+gap,offset,p.length_m,offset))
	else:
		p.lines.append(Vector4(apex,offset,p.length_m,offset))

static func valid(p: Plan) -> bool:
	if p.lines.size()<12 or p.lines.size()>16 or (p.gaps.is_empty() and p.personality!=Style.RACEWAY) or p.gaps.size()>3:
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
		if i>=p.safe_count:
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


static func playtest(world_seed: int, level: int, forced := -1, personality := -1) -> Plan:
	if level==1:
		return generate(world_seed,forced,personality)
	if personality<0:
		var key := "causeway II personality" if level==2 else "causeway III personality"
		personality = hash([world_seed,key])%Style.size()
	var advanced := _advanced(world_seed,level,personality)
	var ok := _classify(advanced,world_seed,level)
	assert(ok and advanced.crossings.size()==(0 if advanced.personality==Style.RACEWAY else level))
	assert(requires_steering(advanced))
	return advanced


static func _advanced(world_seed: int, level: int, personality: int) -> Plan:
	var p := Plan.new()
	p.personality = personality
	var racing := personality==Style.RACEWAY
	if level==3:
		# Distance past the end of a span before it starts to subside.
		p.collapse_distance = [85,75,48,72,42,65][personality]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed,"causeway",level])
	p.length_m = rng.randf_range(1200,1400) if level==2 else rng.randf_range(1400,1700)
	var stage := p.length_m/level
	var spacing := rng.randf_range(400,500)
	var lanes := [-spacing,0.0,spacing]
	var mirror := rng.randi_range(0,1)
	p.outer_lane = 2-mirror*2
	for j in level:
		var x := j*stage
		var turn := x+stage*0.54
		var lip := x+stage*0.78
		if racing:
			turn = x+stage*0.57
		elif personality in [Style.ARCHIPELAGO,Style.LABYRINTH]:
			turn = x+stage*0.49
		elif personality==Style.PLAYGROUND:
			turn = x+stage*0.56
		var gap := rng.randf_range(17,22) if level==2 else rng.randf_range(26,32)
		# Swap the same pair back, keeping the third route clear.
		var swap := mirror
		var next := lanes.duplicate()
		if not racing:
			next[swap] = lanes[swap+1]
			next[swap+1] = lanes[swap]
		# Sweep the through lane inward, then back out. Leave the launch,
		# landing and arch at a common lateral position in each stage.
		var inward := 104.0 if j%2==0 else 0.0
		var sign_outer := float(p.outer_lane-1)
		next[p.outer_lane] = sign_outer*(spacing-inward)
		if racing:
			next[1] = -sign_outer*inward
			next[2-p.outer_lane] = -sign_outer*(spacing-inward)
		for k in 3:
			var z: float = next[k]
			var width := float(rng.randi_range(7,10)*4) if level==2 else float(rng.randi_range(6,9)*4)
			if racing:
				width += 16
			elif personality==Style.SHATTERING:
				width = minf(width,32)
			p.lines.append(Vector4(x,lanes[k],turn,z))
			p.widths.append(width)
			# The same lane stays continuous through the crossover on level two.
			var bypass := level==2 and (k==p.outer_lane or racing or (personality==Style.ARCHIPELAGO and z==0))
			if level==3:
				# Keep the island links level. The opposite flank still launches over sand.
				var links := personality in [Style.ARCHIPELAGO,Style.SHATTERING,Style.LABYRINTH]
				bypass = racing or (links and (k==p.outer_lane or z==0))
			# The far lane changes index when the two approaches cross.
			var flank := k==(2-p.outer_lane if racing or j%2==1 else 1)
			var end := minf(lip,turn+90) if j==1 and flank else lip
			var landing := end if bypass else end+gap
			if flank and j==0:
				# Leave a level run into the arch and a short stone landing.
				p.west_arch = p.lines.size()
				end = turn+(72 if racing else 100)
				landing = x+stage-46
			elif not bypass:
				p.gaps.append(Vector2(end+gap*0.5,z))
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
