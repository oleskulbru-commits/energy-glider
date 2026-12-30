extends Node3D

## Switch off to restore the three archived labyrinth playtests.
@export var enabled := true
@export var rideable_enabled := false
const STONE := preload("res://shaders/pillar_stone.gdshader")
const QUAKE := preload("res://assets/audio/rifts/quake.wav")
const RUBBLE := preload("res://assets/audio/rifts/rubble.wav")
const RUMBLE_DISTANCE := 420.0
const CRASH := preload("res://assets/audio/rifts/rupture.wav")
const SOUND_SPEED := 343.0
const SINK_DELAY := 5.0
const POOL_SPREAD_SEC := 3.0
const SINK_DURATION := 15.0
const RAMP := 72.0
const LANE := 10.0
const RISE := 60.0
const RAMP_RISE := 3.2
const FALL := 5.0
const REVEAL_DISTANCE := 2700.0
const CROSSING_WEST := REVEAL_DISTANCE + 8.0
const SECOND_OFFSET := 60.0
const TIP_DISTANCE := 200.0
const CROSSING_FALL := 7.0
const RAMP_WEST := 740.0

class Pillar extends Node3D:
	var direction_z := 1.0
	var pool_index := 0
	var forward := false
	var length_m: float
	var radius: float
	var wave_radius := -1.0
	var elapsed := 0.0
	var deadline: float
	var angle := 0.0
	var fallen := false
	var sink_depth := 0.0
	var caught := false
	var launched := false
	var boarding_angle := 0.0
	var boarding_time := 0.0
	var top: float
	var rise_start: float
	var shaft := MeshInstance3D.new()
	var footing: MeshInstance3D
	var footing_bottom := 0.0
	var approach: MeshInstance3D
	var sound := AudioStreamPlayer.new()
	var rumble: AudioStreamPlayer
	var cascade: CPUParticles3D
	var base := StaticBody3D.new()
	var rubble := StaticBody3D.new()
	var dust: Array[CPUParticles3D] = []
	var sink_spray: Array[CPUParticles3D] = []
	var ramp_rows := PackedFloat32Array()

@onready var terrain: TerrainManager = $"../TerrainManager"
@onready var director: EonDirector = $"../EonDirector"
@onready var rider: GliderPlayer = $"../PlayerRig/Glider"
@onready var rig: PlayerRig = $"../PlayerRig"
@onready var sand := $"../QuicksandField"
var across: Pillar
var second: Pillar
var along: Pillar
var armed := false
var stone := ShaderMaterial.new()
var grains := StandardMaterial3D.new()


func _ready() -> void:
	if not enabled:
		set_physics_process(false)
		return
	director.attempt_started.connect(_reset)
	director.player_died.connect(_clear.unbind(1))
	stone.shader = STONE
	stone.set_shader_parameter("grain",preload("res://assets/materials/sand.tres").albedo_texture)
	grains.albedo_color = Color("e9aa68")
	grains.vertex_color_use_as_albedo = true
	grains.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_reserve_sites()
	armed = true


func _reserve_sites() -> void:
	for key in sand.sites.keys():
		var site = sand.sites[key]
		var west: float = terrain.run_origin.x-site.center.x
		if absf(west-CROSSING_WEST-SECOND_OFFSET*0.5) < 100+site.radius+SECOND_OFFSET*0.5 or (rideable_enabled and absf(west-RAMP_WEST) < 300+site.radius):
			sand.sites.erase(key)


func _clear() -> void:
	armed = false
	sand.clear_pillar_pool()
	remove_from_group("wind_tunnels")
	terrain.bastions.erase(self)
	for pillar in [across,second,along]:
		if pillar:
			pillar.sound.stop()
			remove_child(pillar)
			pillar.queue_free()
	across = null
	second = null
	along = null


func _reset() -> void:
	_clear()
	armed = not director.is_rescuing_eon()


func _physics_process(delta: float) -> void:
	if not armed or not director.startup_complete or rider.freeze or rider.is_run_ended() or not rider.is_piloted():
		return
	if director.is_rescuing_eon():
		_clear()
		return
	var west := terrain.run_origin.x-rider.global_position.x
	if rider.velocity.x < -2:
		if not across and west >= CROSSING_WEST-REVEAL_DISTANCE and west < CROSSING_WEST-TIP_DISTANCE:
			across = _spawn(false)
			second = _spawn(false,true)
		if rideable_enabled and not along and west >= RAMP_WEST-100 and west < RAMP_WEST-RAMP:
			along = _spawn(true)
			terrain.bastions.append(self)
	if across:
		_advance(across,delta)
		_advance(second,delta)
	if along:
		_advance(along,delta)


func _spawn(forward: bool, mirrored := false) -> Pillar:
	var p := Pillar.new()
	p.forward = forward
	if mirrored:
		p.direction_z = -1.0
		p.pool_index = 1
	p.length_m = 224.0 if forward else 528.0
	p.radius = 13.0 if forward else 22.0
	p.position = Vector3(terrain.run_origin.x-(RAMP_WEST if forward else CROSSING_WEST+SECOND_OFFSET*p.pool_index),0,terrain.run_origin.y-(0.0 if forward else p.direction_z*p.length_m*0.5))
	if forward:
		p.deadline = 9.0
	else:
		p.deadline = INF
	add_child(p)
	p.add_child(p.shaft)
	p.add_child(p.base)
	p.add_child(p.rubble)
	p.add_child(p.sound)
	p.sound.bus = &"SFX"
	p.sound.stream = QUAKE
	p.sound.volume_db = -9 if forward else -24
	p.sound.play()
	var axis := Vector3.LEFT if forward else Vector3.BACK*p.direction_z
	var high := -INF
	var low := INF
	for i in range(0,int(p.length_m)+1,4):
		var point := p.position+axis*i
		var h := terrain.sample_height(point.x,point.z)
		high = maxf(high,h)
		low = minf(low,h)
		if i%16 == 0:
			p.dust.append(_plume(p,axis*i+Vector3.UP*(h+0.4)))
	p.top = high+p.radius-3.0
	p.sink_depth = p.top-low+6.0
	p.shaft.mesh = _monolith(p.length_m,p.radius)
	p.shaft.material_override = stone
	if not forward:
		p.rumble = AudioStreamPlayer.new()
		p.rumble.stream = RUBBLE
		p.rumble.bus = &"SFX"
		p.rumble.pitch_scale = 0.72
		p.add_child(p.rumble)
		p.cascade = _make_cascade(p)
		# Keep a dark shape against the horizon even through the long-range haze.
		var silhouette := ShaderMaterial.new()
		silhouette.shader = preload("res://shaders/pillar_silhouette.gdshader")
		p.shaft.material_overlay = silhouette
		# The hinge clears the highest dune along the whole fall path. Bridge
		# the gap beneath it down through both streamed and horizon terrain.
		p.footing_bottom = minf(low-12.0,-100.0)
		p.footing = MeshInstance3D.new()
		p.footing.mesh = _monolith(p.top-p.radius-p.footing_bottom+1.0,p.radius)
		p.footing.material_override = stone
		p.footing.material_overlay = silhouette
		# Follow the rubble's descent, never the shaft's rotation.
		p.rubble.add_child(p.footing)
	p.rise_start = p.top-p.radius-p.length_m-45.0 if forward else terrain.sample_height(p.position.x,p.position.z)-p.length_m
	p.shaft.position.y = p.rise_start
	p.base.collision_mask = 0
	p.rubble.collision_mask = 0
	p.base.collision_layer = 16
	p.rubble.collision_layer = 0
	for body in [p.base,p.rubble]:
		body.add_to_group("tower_structure")
		body.physics_material_override = PhysicsMaterial.new()
		body.physics_material_override.friction = 0
	var width := p.radius*2-2
	_box(p.base,Vector3(0,p.top-10,0),Vector3(width-1,2*(p.top-low+12),width-1))
	var size := Vector3(p.length_m,p.top-low+6,width) if forward else Vector3(width,p.top-low+6,p.length_m)
	_box(p.rubble,axis*p.length_m*0.5+Vector3.UP*(p.top-size.y*0.5-0.35),size)
	p.dust[0].restart()
	if forward:
		_make_ramp(p)
	else:
		for side in [-1,1]:
			p.sink_spray.append(_edge_spray(p,side))
	return p


func _box(body: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = center
	body.add_child(collider)


func _advance(p: Pillar, delta: float) -> void:
	var pos := rider.global_position
	var ahead := pos.x-p.position.x
	var lateral := (pos.z-p.position.z)*p.direction_z
	p.elapsed += delta
	if p.caught and not p.launched and absf(lateral) <= LANE and ahead < -p.length_m+16 and ahead > -p.length_m and rider.velocity.x < -2 and absf(pos.y-p.top) < 3 and not rider.is_braking():
		p.launched = true
		rider.launch_bastion()
	if p.fallen:
		if not p.forward and p.elapsed-delta < POOL_SPREAD_SEC:
			sand.grow_pillar_pool(p.pool_index,smoothstep(0.0,POOL_SPREAD_SEC,p.elapsed))
		if p.wave_radius >= 0:
			_advance_boom(p,delta)
		if not p.forward and p.elapsed > SINK_DELAY:
			var progress := (p.elapsed-SINK_DELAY)/SINK_DURATION
			if p.elapsed-delta <= SINK_DELAY and progress < 1.0:
				for spray in p.sink_spray:
					spray.emitting = true
			var offset := -p.sink_depth*smoothstep(0.0,1.0,progress)
			p.shaft.position.y = p.top-p.radius+offset
			p.rubble.position.y = offset
			if progress >= 1.0 and p.shaft.visible:
				for spray in p.sink_spray:
					spray.emitting = false
				p.rubble.collision_layer = 0
				p.shaft.hide()
				p.footing.hide()
			return
		if p.rubble.collision_layer == 0 and absf(ahead) > p.radius+1:
			p.rubble.collision_layer = 16
		if p.forward and not p.caught:
			p.approach.position.y = move_toward(p.approach.position.y,-80,delta*50)
		return
	var t := clampf((p.elapsed-(p.deadline-FALL))/FALL,0,1)
	if p.forward and not p.caught and p.elapsed < p.deadline and ahead >= RAMP-12 and ahead <= RAMP and absf(lateral) <= LANE and rider.velocity.x < -1:
		p.caught = true
		p.base.collision_layer = 0
		p.boarding_angle = p.angle
		p.boarding_time = p.elapsed
		add_to_group("wind_tunnels")
	# A fast approach can bring the stone down earlier, without snapping its angle.
	if not p.forward:
		# Latch once at the approach line. Backing away cannot stop the collapse.
		if is_inf(p.deadline) and ahead <= TIP_DISTANCE:
			p.deadline = maxf(RISE,p.elapsed-delta)+CROSSING_FALL
		var fall := clampf(1.0-(p.deadline-p.elapsed)/CROSSING_FALL,0.0,1.0)
		p.angle = PI*0.5*fall*fall*(1.5-0.5*fall)
	elif p.caught:
		# The foot settles first. The rider can board while the far end is still falling.
		var climb := maxf((RAMP-ahead)/RAMP,(p.elapsed-p.boarding_time)/3.0)
		var settle := maxf(-ahead/48.0,(p.elapsed-p.boarding_time-3.0)/1.5)
		var boarding := maxf(p.boarding_angle,deg_to_rad(85.0))
		var angle := lerpf(p.boarding_angle,boarding,smoothstep(0.0,1.0,climb))
		p.angle = maxf(p.angle,lerpf(angle,PI*0.5,smoothstep(0.0,1.0,settle)))
	else:
		p.angle = t*t*PI*0.5
	p.shaft.rotation = Vector3(0,0,p.angle) if p.forward else Vector3(p.direction_z*p.angle,0,0)
	var rise_time := RAMP_RISE if p.forward else RISE
	var rise := smoothstep(0.0,rise_time,p.elapsed)
	p.shaft.position.y = lerpf(p.rise_start,p.top-p.radius,rise)
	if not p.forward:
		p.footing.position.y = p.footing_bottom + (p.shaft.position.y - (p.top-p.radius))
	if p.forward:
		var ramp_rise := maxf(rise,1.0-smoothstep(RAMP,RAMP+50,ahead))
		p.approach.position.y = -80*(1.0-ramp_rise)
	if not p.forward:
		_update_tremor(p, ahead, lateral)
	elif p.elapsed < rise_time and absf(ahead) < 650.0:
		_rumble(0.14)
	if (not p.forward and p.elapsed < p.deadline) or (p.forward and p.angle < PI*0.5-0.0001):
		return
	p.fallen = true
	p.elapsed = 0.0
	p.base.collision_layer = 0
	# A photo finish counts as beating the sideways fall. Don't spawn a
	# collider inside the board. Restore it as soon as the rider clears it.
	if p.forward or absf(ahead) > p.radius+1:
		p.rubble.collision_layer = 16
	if p.forward:
		_boom(p)
	else:
		p.rumble.stop()
		p.cascade.emitting = false
		p.sound.stop()
		p.wave_radius = 0.0
		if p == across:
			sand.start_pillar_pool(Vector2(p.position.x,terrain.run_origin.y),p.length_m,p.radius,SECOND_OFFSET)
		_advance_boom(p,0.0)
	_rumble(0.95)
	for plume in p.dust:
		plume.restart()


func _advance_boom(p: Pillar, delta: float) -> void:
	# Sound spreads from the entire impact line, following the moving listener.
	p.wave_radius += delta*SOUND_SPEED
	var pos := rider.global_position
	var z := p.position.z+p.direction_z*clampf((pos.z-p.position.z)*p.direction_z,0.0,p.length_m)
	var impact := Vector3(p.position.x,terrain.sample_height(p.position.x,z),z)
	if pos.distance_to(impact) <= p.wave_radius:
		_boom(p)


func _boom(p: Pillar) -> void:
	p.wave_radius = -1.0
	p.sound.stream = CRASH
	p.sound.pitch_scale = 0.66
	p.sound.volume_db = -3
	p.sound.play()


func _update_tremor(p: Pillar, ahead: float, lateral: float) -> void:
	var distance := Vector2(ahead, lateral-clampf(lateral,0.0,p.length_m)).length()
	var near := 1.0-smoothstep(0.0,RUMBLE_DISTANCE,distance)
	var strength := near * (0.65+0.35*sin(p.angle))
	p.sound.volume_linear = lerpf(0.063,0.94,strength)
	if near <= 0.0:
		if p.rumble.playing:
			p.rumble.stop()
		p.cascade.emitting = false
		return
	_rumble(0.30*strength)
	p.rumble.volume_linear = 0.62*strength
	if not p.rumble.playing:
		p.rumble.play()
	if not p.cascade.emitting:
		p.cascade.emitting = true


func _make_cascade(p: Pillar) -> CPUParticles3D:
	var dust := CPUParticles3D.new()
	dust.emitting = false
	dust.local_coords = false
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.amount = 1100
	dust.lifetime = 3.4
	dust.randomness = 0.35
	dust.gravity = Vector3.DOWN * 13.0
	dust.direction = Vector3.DOWN
	dust.spread = 65.0
	dust.initial_velocity_min = 1.5
	dust.initial_velocity_max = 5.0
	# Emit from pockets on the bevels. Released sand keeps falling in world space.
	var points := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 192
	var blocks := roundi(p.length_m/(14*p.radius/13.0))
	for i in range(1,blocks+1):
		for side in [Vector3.RIGHT,Vector3.BACK,Vector3.LEFT,Vector3.FORWARD]:
			if rng.randf() < 0.28:
				continue
			var seam: Vector3 = side*(p.radius+0.6)+Vector3.UP*(p.length_m*i/blocks)
			var tangent: Vector3 = side.cross(Vector3.UP)
			var pocket := rng.randf_range(-12.0,12.0)
			for j in 8:
				points.append(seam+tangent*(pocket+rng.randf_range(-2.5,2.5)))
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	dust.emission_points = points
	var sand := terrain.sand_material as BaseMaterial3D
	if sand == null:
		sand = preload("res://assets/materials/sand.tres")
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/pillar_sand.gdshader")
	mat.set_shader_parameter("sand_texture", sand.albedo_texture)
	mat.set_shader_parameter("sand_tint", sand.albedo_color)
	mat.set_shader_parameter("puff", preload("res://assets/vfx/effect_textures/radial_smoke_puff.png"))
	var puff := QuadMesh.new()
	puff.size = Vector2(3.4,6.0)
	puff.material = mat
	dust.mesh = puff
	dust.scale_amount_min = 0.55
	dust.scale_amount_max = 2.1
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0,0.08,0.45,1.0])
	fade.colors = PackedColorArray([Color("ffffff00"),Color("ffffffcf"),Color("ffffffa0"),Color("ffffff00")])
	dust.color_ramp = fade
	p.shaft.add_child(dust)
	return dust


func _rumble(strength: float) -> void:
	var camera := rig.get_follow_camera()
	if camera:
		camera.rumble_ground(strength)


func flow_at(pos: Vector3, travel: Vector3) -> float:
	if not along or not along.caught or travel.x >= 0 or along.launched:
		return 0.0
	var height := height_at(pos.x,pos.z)
	return 0.7 if absf(pos.y-height) < 4.0 else 0.0


func height_at(x: float,z: float) -> float:
	if not along or not along.caught:
		return -INF
	var d := x-along.position.x
	if absf(z-along.position.z) > LANE or d < -along.length_m or d > RAMP:
		return -INF
	if d <= 0:
		var tilt := PI*0.5-maxf(along.angle,deg_to_rad(85.0))
		return along.top-d*tan(tilt)
	var row := mini(floori(d),int(RAMP)-1)
	return lerpf(along.ramp_rows[row],along.ramp_rows[row+1],d-row)


func _make_ramp(p: Pillar) -> void:
	p.approach = MeshInstance3D.new()
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in int(RAMP)+1:
		var h := terrain.sample_height(p.position.x+row,p.position.z)
		var y := lerpf(h-0.3,p.top,1.0-row/RAMP)
		p.ramp_rows.append(y)
		for j in 17:
			var z := float(j-8)*2
			var ground := terrain.sample_height(p.position.x+row,p.position.z+z)
			var edge := smoothstep(LANE,16,absf(z))
			mesh.add_vertex(Vector3(row,lerpf(y,ground-0.55,edge),z))
			if row and j:
				var n := row*17+j
				for k in [n-18,n-1,n-17,n-17,n-1,n]:
					mesh.add_index(k)
	mesh.generate_normals()
	p.approach.mesh = mesh.commit()
	p.approach.material_override = terrain.sand_material
	p.add_child(p.approach)


func _monolith(length_m: float, radius: float, fitted := false, min_courses := 1, seat := -1.0) -> ArrayMesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(-1,-0.76),Vector2(-0.76,-1),Vector2(0.76,-1),Vector2(1,-0.76),Vector2(1,0.76),Vector2(0.76,1),Vector2(-0.76,1),Vector2(-1,0.76)]
	if fitted:
		# Extra samples along the riding face for chipped edges.
		for n in range(1,12):
			corners.insert(1+n,Vector2(lerpf(-0.76,0.76,n/12.0),-1))
	var rng := RandomNumberGenerator.new()
	rng.seed = 82
	var count := maxi(min_courses,roundi(length_m/(14*radius/13.0)))
	for i in count:
		var tint := Color.WHITE*rng.randf_range(0.72,1.0)
		tint.a = 1
		var rings: Array[PackedVector3Array] = []
		var start := length_m*i/count
		var end := length_m*(i+1)/count
		var rows := [start,start+0.75,end-0.75,end]
		if seat>start and seat<end:
			rows.append(seat)
			rows.sort()
		for y in rows:
			var ring := PackedVector3Array()
			var bevel := 0.92 if (y==start or y==end) and y!=seat else 1.0
			for corner in corners:
				var v: Vector2 = corner*radius*bevel
				ring.append(Vector3(v.x,y,v.y))
			rings.append(ring)
		for k in corners.size():
			var next := (k+1)%corners.size()
			for j in range(rings.size()-1):
				var a := rings[j][k]
				var b := rings[j][next]
				var c := rings[j+1][k]
				var d := rings[j+1][next]
				for point in [a,b,c,b,d,c]:
					mesh.set_color(tint)
					mesh.add_vertex(point)
			for point in [rings[0][next],rings[0][k],Vector3.UP*rings[0][k].y,rings[-1][k],rings[-1][next],Vector3.UP*rings[-1][k].y]:
				mesh.set_color(tint)
				mesh.add_vertex(point)
	mesh.set_smooth_group(-1)
	mesh.generate_normals()
	return mesh.commit()


func _edge_spray(p: Pillar, side: int) -> CPUParticles3D:
	# Anchor the spray to the dunes while the stone descends past it.
	var points := PackedVector3Array()
	var x := side*(p.radius+0.35)
	for z in int(p.length_m)+1:
		var h := terrain.sample_height(p.position.x+x,p.position.z+z*p.direction_z)
		points.append(Vector3(x,h+0.15,z*p.direction_z))
	var spray := _plume(p,Vector3.ZERO)
	spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	spray.emission_points = points
	spray.one_shot = false
	spray.amount = int(p.length_m*4)
	spray.lifetime = 1.15
	spray.explosiveness = 0.0
	spray.direction = Vector3(side*0.32,1,0).normalized()
	spray.spread = 28
	spray.initial_velocity_min = 5.0
	spray.initial_velocity_max = 13.0
	spray.scale_amount_min = 0.09
	spray.scale_amount_max = 0.48
	return spray


func _plume(p: Pillar, at: Vector3) -> CPUParticles3D:
	var dust := CPUParticles3D.new()
	dust.emitting = false
	dust.one_shot = true
	dust.local_coords = false
	dust.position = at
	dust.amount = 155
	dust.lifetime = 2.3
	dust.explosiveness = 0.85
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(8,1,8)
	dust.direction = Vector3.UP
	dust.spread = 60
	dust.initial_velocity_min = 6
	dust.initial_velocity_max = 23
	dust.gravity = Vector3.DOWN*18
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mesh := SphereMesh.new()
	mesh.radial_segments = 6
	mesh.rings = 3
	mesh.material = grains
	dust.mesh = mesh
	dust.scale_amount_min = 0.14
	dust.scale_amount_max = 1.4
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color("ffd698"),Color("ba714400")])
	dust.color_ramp = gradient
	p.add_child(dust)
	return dust
