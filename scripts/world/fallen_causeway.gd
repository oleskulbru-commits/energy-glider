extends "res://scripts/world/falling_pillars.gd"

# Coordinates are metres west from the first deck, then lateral displacement.
const FIRST_LEVEL := 5
const RUN_INS := [500.0,400.0,550.0]
const MAX_LENGTHS := [1250.0,1400.0,1700.0]
var boundaries: Array[float] = []
var entries: Array[float] = []
var level := 1
var entry := 0.0
const FLAT_FRACTION := 0.76
const OCEAN_HALF_WIDTH := 1100.0
const Planner := preload("res://scripts/world/causeway_plan.gd")
var plan: Planner.Plan
var forced_layout := -1
const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")
const Crossing := preload("res://scripts/world/causeway_crossing.gd")
const Bowl := preload("res://scripts/world/causeway_bowl.gd")
const Intact := preload("res://scripts/world/intact_bowl.gd")
const StoneIsland := preload("res://scripts/world/stone_island.gd")
const Pipe := preload("res://scripts/world/quarter_pipe.gd")
var pipes: Array[Pipe] = []
const TEST_SINKING_ISLAND := true
var platforms: Array[StoneIsland] = []
var islands: Array[Intact] = []
var bowls: Array[Bowl] = []
enum Break { BLOCK, LAUNCH, SINK }
const HINGE := 162.0
const SHARD_RUN := 40.0
const SHARD_LIFT := 32.0
const SHARD_TAIL := 10.0
var pocket_time := 0.0

class Span extends Pillar:
	var crossing: Crossing
	# Start, end and the two deck offsets measured along the centre shaft.
	var pieces: Array[Vector4] = []
	var break_kind := -1

	func piece_at(z: float) -> Vector4:
		for piece in pieces:
			if z>=piece.x-0.001 and z<=piece.y+0.001:
				return piece
		return Vector4.ZERO
	# Axial displacement per metre across each mitered end.
	var cuts := Vector2.ZERO
	var joined_start := false
	var joined_end := false

	func distance_on_deck(x: float,z: float) -> float:
		var a := cuts.x*x
		return (z-a)*length_m/(length_m+cuts.y*x-a)

	func fit_vertex(v: Vector3, distance: float, section_length: float, first: bool, last: bool) -> float:
		var t := distance/section_length
		var offset := lerpf(cuts.x if first else 0.0,cuts.y if last else 0.0,t)*v.x
		# Cut back into the rock on either side of the shared plane.
		# The bases touch and the chipped riding edges leave a narrow crack.
		var chip := 0.06+0.5*absf(sin(v.x*1.31+v.z*0.73))
		if first and joined_start and distance<0.01:
			offset += chip
		if last and joined_end and section_length-distance<0.01:
			offset -= chip
		return offset
	var rise := 0.0
	var sinking := -1.0
	var fall_clock := -1.0
	var wind: Tunnel
	var deck_radius: float
	var axis: Vector2
	var start: Vector2
	var end: Vector2
	var delay: float

# Future encounters can rise while the current crossing is still in play.
# Only the active course owns terrain, wind, particles and collisions.
class Reveal extends Node3D:
	var pipes: Array[Pipe] = []
	var platforms: Array[StoneIsland] = []
	var islands: Array[Intact] = []
	var bowls: Array[Bowl] = []
	var spans: Array[Span] = []
	var plan: Planner.Plan
	var top := -INF
	var elapsed := 0.0

var previews: Dictionary[int,Reveal] = {}
var spans: Array[Span] = []
class Dune:
	const STEP := 4.0
	const COLS := 33
	const ROWS := 41
	const CENTER := 16
	const CREST := 11
	var surface: MeshInstance3D
	var owner_span: Span
	var origin: Vector2
	var outward: Vector2
	var vertices := PackedVector3Array()

	# Match the two triangles in each grid cell, including the sloping shoulders.
	func height(point: Vector2) -> float:
		var d := point-origin
		var u := d.dot(outward.orthogonal())/STEP+CENTER
		var v := d.dot(outward)/STEP+CREST
		if u<0 or v<0 or u>=COLS-1 or v>=ROWS-1:
			return -INF
		var i := floori(v)*COLS+floori(u)
		u -= floorf(u)
		v -= floorf(v)
		var b := vertices[i+1].y
		var c := vertices[i+COLS].y
		if u+v<=1:
			return vertices[i].y*(1-u-v)+b*u+c*v
		return vertices[i+COLS+1].y*(u+v-1)+b*(1-v)+c*(1-u)

var dunes: Array[Dune] = []
var deck_y := -INF
var age := 0.0
var collapse := -1.0
var quiet := false
@onready var enemies := $"../EnemyStreamSpawner"

func _ready() -> void:
	if not enabled or $"../FallingPillars".enabled:
		set_physics_process(false)
		return
	for i in RUN_INS.size():
		var segment := LevelRun.segment_east_west_x(FIRST_LEVEL+i)
		boundaries.append(-segment.x)
		entries.append(-segment.x+RUN_INS[i])
	boundaries.append(-LevelRun.segment_east_west_x(FIRST_LEVEL+2).y)
	entry = entries[0]
	super()
	add_to_group("fallen_causeway")


func _reserve_sites() -> void:
	for key in sand.sites.keys():
		var relative: Vector2 = terrain.run_origin - sand.sites[key].center
		for i in entries.size():
			if relative.x>entries[i]-155 and relative.x<entries[i]+MAX_LENGTHS[i]+155 and absf(relative.y)<OCEAN_HALF_WIDTH+105:
				sand.sites.erase(key)
				break

func _clear() -> void:
	super()
	previews.clear()
	_clear_active()

func _clear_active() -> void:
	for child in get_children():
		if child is Reveal and child in previews.values():
			continue
		remove_child(child)
		child.queue_free()
	spans.clear()
	pipes = []
	platforms = []
	islands = []
	bowls = []
	pocket_time = 0.0
	dunes.clear()
	terrain.causeway = null
	age = 0.0
	collapse = -1.0
	deck_y = -INF
	_silence(false)

func _silence(value: bool) -> void:
	if quiet == value:
		return
	quiet = value
	if quiet:
		enemies.clear_stream()
	enemies.set_physics_process(not quiet)

func _update_reveals(west: float, delta: float) -> void:
	for i in entries.size():
		if i==level-1 and not spans.is_empty():
			continue
		var ahead := entries[i]-west
		if ahead<=RUN_INS[i] or ahead>REVEAL_DISTANCE+200:
			if previews.has(i) and (ahead>REVEAL_DISTANCE+200 or west>=boundaries[i+1]):
				previews[i].queue_free()
				previews.erase(i)
			continue
		if not previews.has(i):
			if ahead>REVEAL_DISTANCE or rider.velocity.x>=-2:
				continue
			previews[i] = _make_reveal(i)
		var preview := previews[i]
		# Maintain the minute-long rise at cruise speed. A faster rider or
		# late arrival must still see the stones upright before the fall.
		var progress: float = (REVEAL_DISTANCE-ahead)/(REVEAL_DISTANCE-RUN_INS[i])
		preview.elapsed = maxf(preview.elapsed+delta,RISE*progress)
		var rise := smoothstep(0.0,RISE,preview.elapsed)
		for ramp in preview.pipes:
			ramp.set_rise(rise)
		for platform in preview.platforms:
			platform.set_rise(rise)
		for island in preview.islands:
			island.set_rise(rise)
		for dish in preview.bowls:
			dish.set_rise(rise)
		for p in preview.spans:
			p.shaft.position.y = lerpf(p.rise_start,preview.top-p.radius,rise)
			p.footing.position.y = p.shaft.position.y-130

func _physics_process(delta: float) -> void:
	if not armed or not director.startup_complete or rider.freeze or rider.is_run_ended() or not rider.is_piloted():
		return
	if director.is_rescuing_eon():
		_clear()
		return
	var west := terrain.run_origin.x-rider.global_position.x
	_update_reveals(west,delta)
	if west<boundaries[0] or west>=boundaries[3]:
		if not spans.is_empty():
			sand.clear_pillar_pool()
			_clear_active()
		return
	var target := 1 if west<boundaries[1] else (2 if west<boundaries[2] else 3)
	if target!=level:
		sand.clear_pillar_pool()
		_clear_active()
		level = target
		entry = entries[level-1]
	_silence(true)
	if spans.is_empty():
		if rider.velocity.x >= -2:
			return
		_build()
	if not bowls.is_empty():
		_check_pocket(spans[plan.safe_count],delta)
	for platform in platforms:
		var rumble := platform.advance(rider,delta)
		if rumble>0:
			_rumble(rumble)
	age += delta
	# Distance also advances the reveal for fast starts and tower teleports.
	var approach := smoothstep(boundaries[level-1],entry-106,west)
	age = maxf(age,7.6*approach+7.0*smoothstep(entry-106,entry+100,west))
	collapse = maxf(0,age-3)
	for p in spans:
		if p.fallen:
			if level==3:
				_sink_behind(p,west,delta)
			continue
		var t := clampf((collapse-p.delay)/3.0,0,1)
		if _late(p):
			var ahead := rider.global_position.x-p.start.x
			if ahead<420:
				p.fall_clock = maxf(p.fall_clock+delta,5.0*(1.0-clampf((ahead-95)/325,0,1)))
			t = clampf((p.fall_clock-(0.75 if p.crossing else 0.0))/5.0,0,1)
			if p.crossing and ahead<=95:
				t = 1.0
		var angle := PI*0.5*t*t*(1.5-0.5*t)
		if not bowls.is_empty() and p==spans[plan.safe_count]:
			# First contact of the descending face with the near rim.
			var rim := Vector2(Bowl.DISTANCE-Bowl.RADIUS,p.radius+Bowl.BANK)
			var hit := acos(p.radius/rim.length())-rim.angle()
			if angle>=hit:
				var progress := smoothstep(hit,PI*0.5,angle)
				for dish in bowls:
					if not dish.split and not (west>entry and age<=13.35):
						_fracture_effect(p,dish)
					dish.separate(p.start.y,p.deck_radius*progress)
		if p.crossing:
			var joint := p.crossing
			var contact := PI*0.5-atan2(joint.peak,joint.center)
			if angle>=contact:
				if joint.parts.is_empty():
					p.cascade.emitting = false
					joint.fracture(self,p,false)
				if joint.settle(delta) or (rider.global_position.x-p.start.x<=110 and t>=1):
					joint.settle(Crossing.SETTLE)
					_land(p,false)
				continue
		p.shaft.rotation.x = angle
		p.cascade.emitting = t > 0 and t < 1
		if t >= 1:
			_land(p,west>entry and age<=13.35)
	if sand.ocean_extent.x>0 and sand.ocean_growth<1:
		sand.spread_ocean(clampf((collapse-3)/7.0,0.001,1.0))

func _late(p: Span) -> bool:
	return level==3 and terrain.run_origin.x-p.start.x-entry>plan.length_m/3-20

func _sink_behind(p: Span, west: float, delta: float) -> void:
	if p.sinking<0:
		if west < terrain.run_origin.x-p.end.x+85:
			return
		p.sinking = 0
		if p.crossing:
			for wind in p.crossing.winds:
				wind.fade_out()
		else:
			p.wind.fade_out()
		for dune in dunes.duplicate():
			if dune.owner_span==p:
				dunes.erase(dune)
				dune.surface.queue_free()
	if p.sinking>=9:
		return
	p.sinking += delta
	p.position.y = -p.sink_depth*smoothstep(0,9,p.sinking)
	if p.sinking>=9:
		p.rubble.collision_layer = 0
		p.hide()

func _world(w: float,z: float) -> Vector2:
	return terrain.run_origin+Vector2(-entry-w,z)

func _make_reveal(index: int) -> Reveal:
	var preview := Reveal.new()
	add_child(preview)
	var origin := terrain.run_origin-Vector2(entries[index],0)
	var layout := Planner.playtest(terrain.world_seed,index+1,forced_layout)
	preview.plan = layout
	# Launch slopes rise from the common grade at each junction.
	for i in layout.lines.size():
		var line := layout.lines[i]
		var a := origin+Vector2(-line.x,line.y)
		var b := origin+Vector2(-line.z,line.w)
		for j in 41:
			var v := a.lerp(b,j/40.0)
			var radius := layout.widths[i]*0.5
			for side in [-radius,0.0,radius]:
				preview.top = maxf(preview.top,terrain.natural_height(v.x,v.y+side)+5)
	if index==0:
		var center := origin+Vector2(-Bowl.DISTANCE,0)
		var offset := layout.widths[layout.safe_count]*0.5*FLAT_FRACTION
		for side in [1,-1]:
			for x in range(-90,91,6):
				for z in range(0,91,6):
					if x*x+z*z<=Bowl.RADIUS*Bowl.RADIUS:
						preview.top = maxf(preview.top,terrain.natural_height(center.x+x,center.y+side*(offset+z))+5-Bowl.lift(x,z))
		for side in [1,-1]:
			var dish := Bowl.new()
			preview.add_child(dish)
			preview.bowls.append(dish)
			dish.build(center,side,preview.top,stone)
	for i in layout.lines.size():
		var line: Vector4 = layout.lines[i]
		var p := Span.new()
		p.start = origin+Vector2(-line.x,line.y)
		p.end = origin+Vector2(-line.z,line.w)
		p.axis = p.start.direction_to(p.end)
		p.length_m = p.start.distance_to(p.end)
		p.sink_depth = preview.top+100
		p.rise = layout.rises.get(i,0.0)
		p.radius = layout.widths[i]*0.5
		p.deck_radius = p.radius*FLAT_FRACTION
		p.delay = 5.4*line.x/layout.length_m + 0.12*(i%3)
		p.position = Vector3(p.start.x,0,p.start.y)
		p.rotation.y = atan2(p.axis.x,p.axis.y)
		preview.add_child(p)
		preview.spans.append(p)
		p.add_child(p.sound)
		p.sound.bus = &"SFX"
		p.add_child(p.base)
		p.add_child(p.rubble)
		p.base.collision_layer = 0
		p.rubble.collision_layer = 0
		p.rise_start = terrain.natural_height(p.start.x,p.start.y)-p.length_m
		p.footing = MeshInstance3D.new()
		var haze := ShaderMaterial.new()
		haze.shader = preload("res://shaders/pillar_silhouette.gdshader")
		for part in [p.shaft,p.footing]:
			p.add_child(part)
			part.mesh = _monolith(p.length_m if part == p.shaft else 131.0,p.radius)
			part.material_override = stone
			part.material_overlay = haze
	if index==0:
		_scatter_bowls(preview,origin)
		_place_platforms(preview,origin)
	elif index==1:
		_place_pipes(preview)
	return preview

func _pipe(preview: Reveal) -> Pipe:
	var ramp := Pipe.new()
	preview.add_child(ramp)
	preview.pipes.append(ramp)
	return ramp

func _place_pipes(preview: Reveal) -> void:
	# Each stage has one uninterrupted outer lane. Keep its riding surface
	# clear and branch from its two shoulders before the recovery dune.
	var stage := preview.plan.length_m/2
	for base in [0,9]:
		var lane := preview.spans[base]
		if absf(lane.axis.y)>0.01:
			lane = preview.spans[base+6]
		var side := signf(lane.start.y-terrain.run_origin.y)
		var out := Vector2(0,side)
		var middle := preview.spans[base+4]
		if absf(middle.start.y-terrain.run_origin.y)>1:
			middle = preview.spans[base+1 if lane==preview.spans[base+6] else base+7]
		for style in [Pipe.Kind.CLASSIC,Pipe.Kind.BANKED,Pipe.Kind.TRANSFER,Pipe.Kind.BROKEN]:
			var ramp := _pipe(preview)
			var variant := 1 if base==9 else 0
			if style==Pipe.Kind.CLASSIC or style==Pipe.Kind.BROKEN:
				var broken: bool = style==Pipe.Kind.BROKEN
				var west := 197.0 if broken else 79.0
				var width := 19.0+variant*3
				var at := lane.start+Vector2.LEFT*west+out*(lane.deck_radius+width)
				ramp.configure(style,at,Vector2.LEFT,88+variant*5,width,(33 if broken else 43)+variant*3,preview.top,stone)
				ramp.target = lane.start+Vector2.LEFT*stage*(0.85 if broken else 0.575)
				ramp.target_y = preview.top
				continue
			var transfer: bool = style==Pipe.Kind.TRANSFER
			var at := lane.start+Vector2.LEFT*stage*(0.18 if transfer else 0.41)-out*lane.deck_radius
			ramp.configure(style,at,-out,94+variant*6,24+variant*2,49 if transfer else 42,preview.top,stone)
			# Catch the diagonal flight on the near side of the middle lane.
			var receive := _pipe(preview)
			var along := stage*(0.06 if transfer else 0.177)
			var foot := middle.start+Vector2.LEFT*along+out*middle.deck_radius
			var deck := preview.top+middle.rise*along/middle.length_m
			receive.configure(style,foot,out,124,31,42 if transfer else 8,deck,stone,true)
			ramp.target = foot+out*70
			ramp.target_y = receive.height(ramp.target)

func _platform_clear(preview: Reveal,origin: Vector2,point: Vector2) -> bool:
	var layout := preview.plan
	var west := origin.x-point.x
	if west<105 or west>layout.length_m-105:
		return false
	if point.distance_to(origin+Vector2.LEFT*Bowl.DISTANCE)<Bowl.RADIUS+82:
		return false
	for bowl in preview.islands:
		if point.distance_to(bowl.mouth)<bowl.extent+54:
			return false
	for gap in layout.gaps:
		if point.distance_to(origin+Vector2(-gap.x,gap.y))<85:
			return false
	for i in preview.spans.size():
		var p := preview.spans[i]
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point,p.start,p.end))<p.radius+43:
			return false
		if layout.recovery.has(i):
			var at := p.start.lerp(p.end,layout.recovery[i])
			var toe := at+Vector2(0,layout.ramp_sides[i]*120)
			if point.distance_to(Geometry2D.get_closest_point_to_segment(point,at,toe))<95:
				return false
	return true

func _place_platforms(preview: Reveal,origin: Vector2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([terrain.world_seed,"stone islands"])
	# Sample both shoulders of real riding lines so every island has a takeoff.
	var candidates: Array[Vector2] = []
	var axes: Array[Vector2] = []
	for p in preview.spans:
		if p.rise>0:
			continue
		for side in [-1,1]:
			for along in range(30,int(p.length_m)-25,18):
				var point: Vector2 = p.start+p.axis*along+p.axis.orthogonal()*side*(p.radius+49)
				if _platform_clear(preview,origin,point):
					candidates.append(point)
					axes.append(p.axis)
	var kinds := [StoneIsland.Kind.FLAT,StoneIsland.Kind.TILTED,StoneIsland.Kind.FRACTURED]
	kinds = kinds+kinds
	if TEST_SINKING_ISLAND:
		kinds.append(StoneIsland.Kind.SINKING)
	for j in kinds.size():
		var target := origin+Vector2(-preview.plan.length_m*(0.2+0.1*j),320 if j%2 else -320)
		var best := -1
		var cost := INF
		for i in candidates.size():
			var score := candidates[i].distance_to(target)
			for other in preview.platforms:
				if candidates[i].distance_to(other.center)<100:
					score = INF
					break
			if score<cost:
				best = i
				cost = score
		if best<0:
			break
		var platform := StoneIsland.new()
		preview.add_child(platform)
		preview.platforms.append(platform)
		platform.configure(terrain,candidates[best],axes[best],preview.top,kinds[j],stone,rng)

func _scatter_bowls(preview: Reveal,origin: Vector2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([terrain.world_seed,"intact bowls"])
	var layout := preview.plan
	# Tilt away from the lane so both access lips stay low. The first
	# pair share a line across their banks, the other bypasses a missing span.
	for lane in 2:
		var index := 0 if lane==0 else layout.detour
		var first := preview.spans[index]
		var last := preview.spans[index+1]
		var outward := first.axis.orthogonal()
		if outward.y*(first.start.y-origin.y)<0:
			outward = -outward
		var width := maxf(first.radius,last.radius)
		for j in (2 if lane==0 else 1):
			var along := (first.length_m if j==0 else first.start.distance_to(last.start)) if lane==0 else first.length_m+Planner.DETOUR_HALF
			var size := 50.0 if lane==0 else 66.0
			var offset := size+width+10 if lane==0 else sqrt(pow(size+width+10,2)-Planner.DETOUR_HALF*Planner.DETOUR_HALF)
			var center := first.start+first.axis*along+outward*offset
			var dish := Intact.new()
			preview.add_child(dish)
			preview.islands.append(dish)
			dish.route_axis = first.axis
			dish.link = j if lane==0 else 2
			dish.configure(terrain,center,outward,size,Intact.Kind.TILTED,preview.top,stone)
	if layout.connector_target>=0:
		var link := Intact.new()
		preview.add_child(link)
		preview.islands.append(link)
		var center := origin+Vector2(-layout.connector.x,layout.connector.y)
		link.route_axis = Vector2(0,signf(layout.connector.y))
		link.link = 3
		link.configure(terrain,center,Vector2.LEFT,layout.connector_radius,Intact.Kind.TILTED,preview.top,stone)
	for side in [-1,1]:
		for slot in range(1,3):
			var kind: int = [1,2,0][slot] if side<0 else [1,0,2][slot]
			var size := rng.randf_range(50,63)
			var west := layout.length_m*(0.135+slot*0.32)+rng.randf_range(-10,10)+(55 if side>0 else 0)
			var point := origin+Vector2(-west,side*920)
			var outward := Vector2(0,side)
			# Approach from outside until the rim is a short jump from the
			# outermost lane. Leave the recovery slopes and their toes clear.
			for step in 450:
				var next := point-Vector2(0,side*2)
				var closest := INF
				var near := point
				for i in preview.spans.size():
					var span := preview.spans[i]
					var foot := Geometry2D.get_closest_point_to_segment(next,span.start,span.end)
					var clearance := next.distance_to(foot)-span.radius
					if layout.recovery.has(i):
						var at := span.start.lerp(span.end,layout.recovery[i])
						var toe := at+Vector2(0,layout.ramp_sides[i]*120)
						clearance = minf(clearance,next.distance_to(Geometry2D.get_closest_point_to_segment(next,at,toe))-50)
					if clearance<closest:
						closest = clearance
						near = foot
				for other in preview.islands:
					closest = minf(closest,next.distance_to(other.mouth)-other.extent)
				if closest<size+10:
					outward = near.direction_to(point)
					break
				point = next
			var island := Intact.new()
			preview.add_child(island)
			preview.islands.append(island)
			island.configure(terrain,point,outward,size,kind,preview.top,stone)

func _build() -> void:
	var index := level-1
	var preview := previews[index] if previews.has(index) else _make_reveal(index)
	previews.erase(index)
	plan = preview.plan
	deck_y = preview.top
	pipes = preview.pipes
	for ramp in pipes:
		ramp.activate(terrain)
	platforms = preview.platforms
	for platform in platforms:
		platform.activate()
	islands = preview.islands
	for island in islands:
		island.activate(terrain)
	bowls = preview.bowls
	for dish in bowls:
		dish.set_rise(1)
	spans.assign(preview.spans)
	for a in spans:
		for b in spans:
			if a.end.distance_squared_to(b.start)>0.0001:
				continue
			var normal := (a.axis+b.axis).normalized()
			a.joined_end = true
			b.joined_start = true
			a.cuts.y = -Vector2(a.axis.y,-a.axis.x).dot(normal)/a.axis.dot(normal)
			b.cuts.x = -Vector2(b.axis.y,-b.axis.x).dot(normal)/b.axis.dot(normal)
	for i in plan.crossings:
		var upper := spans[i]
		var lower := spans[plan.crossings[i]]
		upper.crossing = Crossing.new(upper,lower,plan.bridges[i],deck_y)
		upper.delay = maxf(upper.delay,lower.delay+0.75)
	for p in spans:
		p.shaft.position.y = deck_y-p.radius
		p.footing.position.y = p.shaft.position.y-130
		p.cascade = _make_cascade(p)
		p.cascade.amount = 280

	terrain.causeway = self

func prepare_god_start(layout := -1, difficulty := 1) -> void:
	if not spans.is_empty() or not previews.is_empty():
		_reset()
	level = difficulty
	entry = entries[level-1]
	forced_layout = layout
	_silence(true)
	if spans.is_empty():
		_build()
	age = 36.0
	collapse = 18.0
	for p in spans:
		p.shaft.position.y = deck_y-p.radius
		p.footing.position.y = p.shaft.position.y-130
		if _late(p):
			continue
		p.shaft.rotation.x = PI*0.5
		p.cascade.emitting = false
		if not p.fallen:
			_land(p, true)
	sand.spread_ocean(1.0)
	rig.teleport_westbound(_world(-125,0))


func prepare_bowl_start(detour: bool, connector := false) -> void:
	prepare_god_start(0 if connector else -1)
	var lane := spans[plan.detour if detour else 0]
	var at := lane.start+lane.axis*10
	var heading := atan2(lane.axis.x,lane.axis.y)
	if connector and plan.connector_target>=0:
		at = _world(plan.connector.x-46,0)
		heading = atan2(-0.35,signf(plan.connector.y))
	var pos := Vector3(at.x,maxf(deck_y,terrain.sample_height(at.x,at.y))+0.8,at.y)
	terrain.ensure_loaded_at(pos)
	rider.teleport_to(pos,heading)
	rider.settle_grounded()
	var camera = rig.get_follow_camera()
	camera.reset_follow_state()
	camera.snap_follow_yaw(heading)
	rig.snap_camera_now()

func prepare_pipe_start(style: int) -> void:
	prepare_god_start(-1,2)
	for ramp in pipes:
		if ramp.receiving or ramp.kind!=style:
			continue
		var at := ramp.toe+ramp.axis*4
		var heading := atan2(ramp.axis.x,ramp.axis.y)
		var pos := Vector3(at.x,ramp.grade+0.8,at.y)
		terrain.ensure_loaded_at(pos)
		rider.teleport_to(pos,heading)
		rider.settle_grounded()
		rig.get_follow_camera().snap_follow_yaw(heading)
		rig.snap_camera_now()
		return

func _check_pocket(p: Span,delta: float) -> void:
	var pos := rider.global_position
	var along := p.start.x-pos.x
	# The two stone banks seal the pit. Retry upstream after a missed jump.
	if p.fallen and along>96 and along<178 and absf(pos.z-p.start.y)<=p.deck_radius+1 and pos.y<deck_y-2 and rider.is_grounded() and sand.contains_point(pos):
		pocket_time += delta
		if pocket_time>=2.5:
			rider.teleport_to(Vector3(p.start.x-48,deck_y+0.8,p.start.y),-PI/2)
			rider.settle_grounded()
			pocket_time = 0
	else:
		pocket_time = 0

func _break_centre(p: Span) -> void:
	# Diamond and Crossover share the raised shard in the layout picker.
	if forced_layout>=0:
		p.break_kind = [Break.BLOCK,Break.BLOCK,Break.LAUNCH,Break.SINK][forced_layout]
	else:
		p.break_kind = hash([terrain.world_seed,"bowl"])%Break.size()
	var length := p.length_m
	match p.break_kind:
		Break.BLOCK:
			# The exposed end slopes back from the point where it meets the deck.
			var toe := HINGE-SHARD_RUN-SHARD_LIFT*SHARD_LIFT/SHARD_RUN
			var end := HINGE+SHARD_TAIL
			var drop := SHARD_LIFT*SHARD_TAIL/SHARD_RUN
			p.pieces.assign([Vector4(0,toe,0,0),Vector4(HINGE-SHARD_RUN,end,SHARD_LIFT,-drop),Vector4(end,length,0,0)])
		Break.LAUNCH:
			p.pieces.assign([Vector4(0,84,0,0),Vector4(84,154,-6,7),Vector4(176,length,0,0)])
		Break.SINK:
			var drop := terrain.natural_height(p.start.x-160,p.start.y)-deck_y-5
			p.pieces.assign([Vector4(0,98,0,0),Vector4(98,160,0,drop),Vector4(174,length,0,0)])
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for piece in p.pieces:
		if piece.z*piece.w<0:
			_tilted_shard(p,piece)
			continue
		var length_m := piece.y-piece.x
		var arrays := _monolith(length_m,p.radius,true).surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for i in verts.size():
			var v := verts[i]
			var t := v.y/length_m
			var chip := 0.0
			if v.y<0.1 and piece.x>0:
				chip = 0.12+absf(sin(v.x*1.12))*0.65
			elif v.y>length_m-0.1 and piece.y<length:
				chip = -0.12-absf(sin(v.x*1.12))*0.65
			mesh.set_color(colors[i].darkened(0.42 if chip!=0 else 0.0))
			mesh.add_vertex(Vector3(v.x,piece.x+v.y+chip,v.z-lerpf(piece.z,piece.w,t)))
		_solidify(p,piece)
		var tunnel := Tunnel.new()
		add_child(tunnel)
		tunnel.add_to_group("causeway_wind")
		tunnel.build(terrain,Tunnel.Route.new(p.start+p.axis*piece.x,p.start+p.axis*piece.y),deck_y+piece.z,p.deck_radius,piece.w-piece.z)
		if not p.wind:
			p.wind = tunnel
	mesh.set_smooth_group(-1)
	mesh.generate_normals()
	p.shaft.mesh = mesh.commit()

func _tilted_shard(p: Span, piece: Vector4) -> void:
	# Rotate the actual octagonal shaft about its deck-level pivot. The
	# material samples local coordinates, so the grain turns with the rock.
	var run := piece.y-piece.x
	var fall := piece.z-piece.w
	var length := Vector2(run,fall).length()
	var pivot := piece.z/fall
	var near := -length*pivot
	var fragment := MeshInstance3D.new()
	p.shaft.add_child(fragment)
	fragment.position = Vector3(0,piece.x+run*pivot,-p.radius)
	fragment.rotation.x = atan2(fall,run)
	fragment.material_override = stone
	fragment.material_overlay = p.shaft.material_overlay
	var arrays := _monolith(length,p.radius,true,2).surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0,vertices.size(),3):
		var cap := vertices[i].y==0 and vertices[i+1].y==0 and vertices[i+2].y==0
		if cap:
			# Replace the flat end cap with angular, recessed fracture planes.
			_fracture_face(surface,vertices[i],vertices[i+1],p.radius,-near)
			continue
		for j in range(i,i+3):
			var v := vertices[j]
			if v.y==0:
				v = _broken_edge(v,p.radius)
			elif v.y<1:
				v.y = 3.8
			surface.set_color(colors[j].darkened(0.32 if vertices[j].y==0 else 0.0))
			surface.add_vertex(v+Vector3(0,near,p.radius))
	surface.generate_normals()
	fragment.mesh = surface.commit()
	# Use the rotated perimeter for the physical face and the same two
	# deck endpoints for the wind and analytic ground queries.
	var points := PackedVector3Array()
	for y in [near,near+length]:
		for side in [-1,1]:
			for edge in [Vector2(p.deck_radius,0.15),Vector2(p.radius,p.radius-p.deck_radius),Vector2(p.radius,2*p.radius-p.deck_radius),Vector2(p.deck_radius,2*p.radius)]:
				var local := fragment.transform*Vector3(side*edge.x,y,edge.y)
				points.append(Vector3(local.x,deck_y-p.radius-local.z,local.y))
	_add_hull(p,points)
	var wind := Tunnel.new()
	add_child(wind)
	wind.add_to_group("causeway_wind")
	wind.build(terrain,Tunnel.Route.new(p.start+p.axis*piece.x,p.start+p.axis*piece.y),deck_y+piece.z,p.deck_radius,-fall)

func _broken_edge(v: Vector3,radius: float) -> Vector3:
	var chip := sin(v.x*1.7+v.z*0.39)*cos(v.z*1.4-v.x*0.6)
	v.y = 0.9+chip*1.8+v.x/radius
	return v

func _fracture_face(surface: SurfaceTool,a: Vector3,b: Vector3,radius: float,length: float) -> void:
	var offset := Vector3(0,-length,radius)
	var left := _broken_edge(a,radius)
	var right := _broken_edge(b,radius)
	var shade := sin(a.x*3.1+a.z*0.4)
	# Shared ridge positions keep the irregular facets watertight.
	var center := Vector3(radius*0.16,2.8,-radius*0.46)
	for ring in [0.72,0.37,0.0]:
		var u := center.lerp(a,ring)
		var v := center.lerp(b,ring)
		u.y += ring*2.7*sin(u.x+u.z*1.5)
		v.y += ring*2.7*sin(v.x+v.z*1.5)
		surface.set_color(Color(0.77,0.63,0.52)*(0.86+0.23*shade))
		for point in [left,right,u]:
			surface.add_vertex(point+offset)
		if ring>0:
			surface.set_color(Color(0.68,0.59,0.52)*(0.82-0.26*shade))
			for point in [u,right,v]:
				surface.add_vertex(point+offset)
		left = u
		right = v

func _solidify(p: Span, piece := Vector4.ZERO) -> void:
	# The span's local +Z runs from hinge to tip. Match the upper bevel
	# and extend below the dunes so low sand never opens an underpass.
	var points := PackedVector3Array()
	if piece==Vector4.ZERO:
		piece = Vector4(0,p.length_m,0,p.rise)
	for z in [piece.x,piece.y]:
		var top: float = deck_y+(piece.z if z==piece.x else piece.w)
		var cut := p.cuts.x if z==0 else (p.cuts.y if z==p.length_m else 0.0)
		for side in [-1.0,1.0]:
			points.append(Vector3(side*p.radius,-130.0,z+cut*side*p.radius))
			points.append(Vector3(side*p.radius,top-(p.radius-p.deck_radius),z+cut*side*p.radius))
			points.append(Vector3(side*p.deck_radius,top-0.15,z+cut*side*p.deck_radius))
	_add_hull(p,points)

func _add_hull(p: Span,points: PackedVector3Array) -> void:
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var collider := CollisionShape3D.new()
	collider.shape = hull
	p.rubble.collision_mask = 0
	p.rubble.physics_material_override = PhysicsMaterial.new()
	p.rubble.physics_material_override.friction = 0.0
	p.rubble.add_child(collider)
	p.rubble.collision_layer = 16


func _fit_shaft(p: Span) -> void:
	var arrays := _monolith(p.length_m,p.radius,true).surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in vertices.size():
		var v := vertices[i]
		var z := v.y+p.fit_vertex(v,v.y,p.length_m,true,true)
		var chipped := (p.joined_start and v.y<1) or (p.joined_end and v.y>p.length_m-1)
		mesh.set_color(colors[i].darkened(0.3) if chipped else colors[i])
		mesh.add_vertex(Vector3(v.x,z,v.z-p.rise*v.y/p.length_m))
	mesh.set_smooth_group(-1)
	mesh.generate_normals()
	p.shaft.mesh = mesh.commit()


func _land(p: Span, silent := false) -> void:
	p.fallen = true
	if p.joined_start:
		p.footing.hide()
	if not bowls.is_empty() and p==spans[plan.safe_count]:
		_break_centre(p)
	elif p.crossing:
		if p.crossing.parts.is_empty():
			p.crossing.fracture(self,p,silent)
		p.crossing.finish(self,p)
	else:
		if p.joined_start or p.joined_end or p.rise>0:
			_fit_shaft(p)
		_solidify(p)
		var tunnel := Tunnel.new()
		p.wind = tunnel
		add_child(tunnel)
		tunnel.add_to_group("causeway_wind")
		tunnel.build(terrain,Tunnel.Route.new(p.start,p.end),deck_y,p.deck_radius,p.rise)
	if sand.ocean_extent.x == 0:
		sand.start_ocean(_world(plan.length_m/2,0),Vector2(plan.length_m/2-23,OCEAN_HALF_WIDTH))
	var index := spans.find(p)
	if index==plan.safe_count and not bowls.is_empty():
		for dish in bowls:
			dish.separate(p.start.y,p.deck_radius)
			dish.activate(terrain)
	if plan.lines[index].x == 0:
		_dune(p,p.start,Vector2.RIGHT,96)
	if is_equal_approx(plan.lines[index].z,plan.length_m):
		_dune(p,p.end,Vector2.LEFT,94)
	if plan.recovery.has(index):
		var middle := p.start.lerp(p.end,plan.recovery[index])
		var side: float = plan.ramp_sides[index]
		# Carry the crest over the solid edge even on diagonal spans.
		if p.crossing:
			var joint := p.crossing
			var along := p.length_m*(0.18 if joint.center>p.length_m*0.5 else 0.82)
			middle = p.start+p.axis*along+joint.lateral*joint._shift(along)
			# Point the recovery dune away from the lower road and its tunnel.
			var separation := (middle-p.start-p.axis*joint.center).cross(joint.lower_axis)
			if separation*Vector2(0,side).cross(joint.lower_axis)<0:
				side = -side
		_dune(p,middle,Vector2(0,side),105,p.deck_radius/absf(p.axis.x))
		if plan.paired_recovery.has(index):
			_dune(p,middle,Vector2(0,-side),105,p.deck_radius/absf(p.axis.x))
	if silent:
		return
	for j in range(0,int(p.length_m),36):
		var point := p.start+p.axis*j
		var dust := _plume(p,Vector3(0,terrain.sample_height(point.x,point.y),j))
		dust.amount = 60
		dust.restart()
	p.sound.stream = CRASH
	p.sound.volume_db = -16.0-index*0.6
	p.sound.pitch_scale = 0.63+0.03*(index%4)
	p.sound.play()
	_rumble(0.22)

func _fracture_effect(p: Span,dish: Bowl) -> void:
	var at := Vector3(dish.mouth.x,deck_y+0.5,dish.mouth.y+dish.side*3)
	var dust := _plume(p,p.to_local(at))
	dust.emission_box_extents = Vector3(3,1,88)
	dust.amount = 220
	dust.scale_amount_max = 3.2
	dust.restart()
	var chips := _plume(p,p.to_local(at))
	chips.emission_box_extents = Vector3(2,1,88)
	chips.amount = 85
	chips.direction = Vector3(0,1,dish.side*0.6)
	chips.angular_velocity_max = 480
	chips.angular_velocity_min = -480
	chips.gravity = Vector3.DOWN*28
	var shard := PrismMesh.new()
	shard.size = Vector3(1,0.65,0.8)
	var rock := StandardMaterial3D.new()
	rock.albedo_color = Color("85685a")
	shard.material = rock
	chips.mesh = shard
	chips.restart()

func _dune(span: Span, at: Vector2, direction: Vector2, distance: int, lip := 0.0) -> void:
	var dune := Dune.new()
	dune.owner_span = span
	dune.origin = at
	dune.outward = direction
	var indices := PackedInt32Array()
	var uv := PackedVector2Array()
	var recovery := direction.y != 0
	var foot := at+direction*distance
	var foot_height := terrain.natural_height(foot.x,foot.y)
	for row in Dune.ROWS:
		var along := (row-Dune.CREST)*Dune.STEP
		for col in Dune.COLS:
			var across := (col-Dune.CENTER)*Dune.STEP
			var point := at+direction*along+direction.orthogonal()*across
			var ground := terrain.natural_height(point.x,point.y)
			# The windward slope is long. A shorter lee slope spills over the stone.
			var drift := sin(point.x*0.083+point.y*0.052)
			var shoulder := absf(across+drift*3.0)
			var width := (44.0 if recovery else 58.0)+4.0*sin(along*0.06+at.y)
			if recovery:
				width = minf(width,at.distance_to(span.start)-6.0)
			var sides := 1.0-smoothstep(14.0,width,shoulder)
			var toe := distance+6.0*sin(across*0.075+at.x)
			var slope := 1.0-smoothstep(3.0+lip,toe,along)
			var lee := smoothstep(-38.0,-4.0,along+drift*2.0)
			var gain := clampf((point-span.start).dot(span.axis)/span.length_m,0,1)*span.rise
			if span.crossing:
				gain = span.crossing._lift(clampf((point-span.start).dot(span.axis),0,span.length_m))
			var crest := deck_y+gain+1.05+0.22*drift-0.00055*across*across
			var h := lerpf(ground-0.65,crest,sides*slope*lee)
			if recovery and along>=0:
				# A high deck above a trough needs a steady grade. Blend the
				# center into the natural terrain at the toe, not up the climb.
				var run := clampf((along-lip)/maxf(1,distance-lip),0,1)
				var grade := lerpf(run,smoothstep(0,1,run),0.32)
				var center := lerpf(crest,foot_height-0.65,grade)
				var blend := (1.0-smoothstep(10,minf(width,35),absf(across)))*(1.0-smoothstep(0.8,1.0,run))
				h = lerpf(h,maxf(ground-0.65,center),blend)
			dune.vertices.append(Vector3(point.x,h,point.y))
			uv.append(point/ChunkBuilder.TEXTURE_UV_WORLD_SCALE)
			if row and col:
				var n := row*Dune.COLS+col
				for k in [n-Dune.COLS-1,n-Dune.COLS,n-1,n-Dune.COLS,n,n-1]:
					indices.append(k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = dune.vertices
	arrays[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(dune.vertices,indices)
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var surface := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	dune.surface = surface
	surface.mesh = mesh
	surface.material_override = terrain.sand_material
	surface.layers |= TerrainManager.GROUND_LIGHT_MASK
	add_child(surface)
	surface.create_trimesh_collision()
	dunes.append(dune)

func near_recovery(point: Vector2, radius: float) -> bool:
	for dune in dunes:
		if dune.outward.y==0:
			continue
		var toe := dune.origin+dune.outward*120
		var nearest := Geometry2D.get_closest_point_to_segment(point,dune.origin,toe)
		if point.distance_to(nearest)<radius+35:
			return true
	return false

func dune_height(x: float,z: float) -> float:
	var west := terrain.run_origin.x-x
	if west<entry-120 or west>entry+plan.length_m+120 or absf(z-terrain.run_origin.y)>625:
		return -INF
	var point := Vector2(x,z)
	var highest := -INF
	for dune in dunes:
		if point.distance_squared_to(dune.origin)<18000:
			highest = maxf(highest,dune.height(point))
	return highest

func height_at(x: float,z: float, sample_y := INF) -> float:
	var point := Vector2(x,z)
	var highest := -INF
	for ramp in pipes:
		highest = maxf(highest,ramp.height(point))
	for platform in platforms:
		highest = maxf(highest,platform.height(point))
	for island in islands:
		highest = maxf(highest,island.height(point))
	for dish in bowls:
		highest = maxf(highest,dish.height(point))
	for p in spans:
		if not p.fallen or p.sinking>=9:
			continue
		if p.crossing:
			highest = maxf(highest,p.crossing.height(point,sample_y-p.position.y)+p.position.y)
			continue
		var d := point-p.start
		var x_local := d.cross(p.axis)
		if absf(x_local)<=p.deck_radius:
			if not p.pieces.is_empty():
				var along := d.dot(p.axis)
				var piece := p.piece_at(along)
				if piece!=Vector4.ZERO:
					var top := deck_y+lerpf(piece.z,piece.w,inverse_lerp(piece.x,piece.y,along))
					if minf(piece.z,piece.w)>=0 or top>terrain.natural_height(x,point.y):
						highest = maxf(highest,top)
				continue
			var z_local := p.distance_on_deck(x_local,d.dot(p.axis))
			if z_local>=-0.002 and z_local<=p.length_m+0.002:
				highest = maxf(highest,deck_y+p.position.y+p.rise*z_local/p.length_m)
	return highest

func bridge_height(pos: Vector3) -> float:
	if not plan:
		return -INF
	var point := Vector2(pos.x,pos.z)
	for ramp in pipes:
		var surface := ramp.height(point)
		if absf(pos.y-surface)<2:
			return surface
	for i in plan.bridges:
		if not plan.bridges[i] or i>=spans.size():
			continue
		var p = spans[i]
		if not p.fallen or not p.crossing:
			continue
		var h: float = p.crossing.height(point,pos.y-p.position.y)+p.position.y
		if h < pos.y-2 or dune_height(point.x,point.y)>h:
			continue
		return h
	return -INF

func deck_normal(x: float,z: float) -> Vector3:
	var h := height_at(x,z,rider.global_position.y)
	if h == -INF or h > rider.global_position.y+2:
		return Vector3.ZERO
	if dune_height(x,z)>h:
		return Vector3.ZERO
	for ramp in pipes:
		if ramp.height(Vector2(x,z))==h:
			return ramp.normal(Vector2(x,z))
	for platform in platforms:
		if platform.height(Vector2(x,z))==h:
			return platform.normal(Vector2(x,z))
	for island in islands:
		if is_finite(island.height(Vector2(x,z))):
			return island.normal(Vector2(x,z))
	for dish in bowls:
		if is_finite(dish.height(Vector2(x,z))):
			return dish.normal(Vector2(x,z))
	for p in spans:
		if p.crossing and p.fallen and p.crossing.height(Vector2(x,z),rider.global_position.y-p.position.y)+p.position.y==h:
			return p.crossing.normal(Vector2(x,z))
		if not p.pieces.is_empty() and absf(z-p.start.y)<=p.deck_radius:
			var piece := p.piece_at(p.start.x-x)
			if piece!=Vector4.ZERO:
				return Vector3((piece.w-piece.z)/(piece.y-piece.x),1,0).normalized()
		if p.rise<=0 or not p.fallen:
			continue
		var d := Vector2(x,z)-p.start
		if absf(d.cross(p.axis))<=p.deck_radius and d.dot(p.axis)>=0 and d.dot(p.axis)<=p.length_m:
			return Vector3(p.rise/p.length_m,1,0).normalized()
	return Vector3.UP
