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
class Span extends Pillar:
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
	age += delta
	# Distance also advances the reveal for fast starts and tower teleports.
	var approach := smoothstep(boundaries[level-1],entry-106,west)
	age = maxf(age,6.35*approach+7.0*smoothstep(entry-106,entry+100,west))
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
			t = clampf(p.fall_clock/5.0,0,1)
		p.shaft.rotation.x = PI*0.5*t*t*(1.5-0.5*t)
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
	return preview

func _build() -> void:
	var index := level-1
	var preview := previews[index] if previews.has(index) else _make_reveal(index)
	previews.erase(index)
	plan = preview.plan
	deck_y = preview.top
	spans.assign(preview.spans)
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


func _solidify(p: Span) -> void:
	# The span's local +Z runs from hinge to tip. Match the upper bevel
	# and extend below the dunes so low sand never opens an underpass.
	var points := PackedVector3Array()
	for z in [0.0,p.length_m]:
		var top: float = deck_y+p.rise*z/p.length_m
		for side in [-1.0,1.0]:
			points.append(Vector3(side*p.radius,-130.0,z))
			points.append(Vector3(side*p.radius,top-(p.radius-p.deck_radius),z))
			points.append(Vector3(side*p.deck_radius,top-0.15,z))
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var collider := CollisionShape3D.new()
	collider.shape = hull
	p.rubble.collision_mask = 0
	p.rubble.physics_material_override = PhysicsMaterial.new()
	p.rubble.physics_material_override.friction = 0.0
	p.rubble.add_child(collider)
	p.rubble.collision_layer = 16


func _land(p: Span, silent := false) -> void:
	p.fallen = true
	if p.rise>0:
		# Shear the shaft along its length to keep both end faces vertical.
		var basis_at_rest := p.shaft.basis
		basis_at_rest.y.y = p.rise/p.length_m
		p.shaft.basis = basis_at_rest
	_solidify(p)
	if sand.ocean_extent.x == 0:
		sand.start_ocean(_world(plan.length_m/2,0),Vector2(plan.length_m/2-23,OCEAN_HALF_WIDTH))
	var tunnel := Tunnel.new()
	p.wind = tunnel
	add_child(tunnel)
	tunnel.add_to_group("causeway_wind")
	tunnel.build(terrain,Tunnel.Route.new(p.start,p.end),deck_y,p.deck_radius,p.rise)
	var index := spans.find(p)
	if plan.lines[index].x == 0:
		_dune(p,p.start,Vector2.RIGHT,96)
	if is_equal_approx(plan.lines[index].z,plan.length_m):
		_dune(p,p.end,Vector2.LEFT,94)
	if plan.recovery.has(index):
		var middle := p.start.lerp(p.end,plan.recovery[index])
		var side: float = plan.ramp_sides[index]
		# Carry the crest over the solid edge even on diagonal spans.
		_dune(p,middle,Vector2(0,side),105,p.deck_radius/absf(p.axis.x))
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
			var sides := 1.0-smoothstep(14.0,width,shoulder)
			var toe := distance+6.0*sin(across*0.075+at.x)
			var slope := 1.0-smoothstep(3.0+lip,toe,along)
			var lee := smoothstep(-38.0,-4.0,along+drift*2.0)
			var gain := clampf((point-span.start).dot(span.axis)/span.length_m,0,1)*span.rise
			var crest := deck_y+gain+1.05+0.22*drift-0.00055*across*across
			var h := lerpf(ground-0.65,crest,sides*slope*lee)
			if recovery and along>=0:
				# A high deck above a trough needs a steady grade. Blend the
				# center into the natural terrain at the toe, not up the climb.
				var run := clampf((along-lip)/maxf(1,distance-lip),0,1)
				var grade := lerpf(run,smoothstep(0,1,run),0.32)
				var center := lerpf(crest,foot_height-0.65,grade)
				var blend := (1.0-smoothstep(10,35,absf(across)))*(1.0-smoothstep(0.8,1.0,run))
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

func height_at(x: float,z: float) -> float:
	var point := Vector2(x,z)
	for p in spans:
		if not p.fallen or p.sinking>=9:
			continue
		var d := point-p.start
		if absf(d.cross(p.axis)) <= p.deck_radius and d.dot(p.axis) >= 0 and d.dot(p.axis) <= p.length_m:
			return deck_y+p.position.y+p.rise*d.dot(p.axis)/p.length_m
	return -INF

func deck_normal(x: float,z: float) -> Vector3:
	var h := height_at(x,z)
	if h == -INF or h > rider.global_position.y+2:
		return Vector3.ZERO
	if dune_height(x,z)>h:
		return Vector3.ZERO
	if level>1:
		for p in spans:
			if p.rise<=0 or not p.fallen:
				continue
			var d := Vector2(x,z)-p.start
			if absf(d.cross(p.axis))<=p.deck_radius and d.dot(p.axis)>=0 and d.dot(p.axis)<=p.length_m:
				return Vector3(p.rise/p.length_m,1,0).normalized()
	return Vector3.UP
