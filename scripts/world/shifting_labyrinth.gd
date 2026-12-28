extends Node3D

var spacing := 58.0
const START_DISTANCE := 5.0
const WARNING := 0.35
const RISE_TIME := 2.2
const THICKNESS := 8.0
@export_range(1,3) var difficulty := 1
var gate_cells: Array[Vector2i] = []
var currents: Array[ShaderMaterial] = []
var last_col := 10
var gates: Array[Node3D] = []
var blind_turns: Array[Vector2i] = []
var headwinds := {}
const WIND := preload("res://shaders/wind_tunnel.gdshader")
const Wall := preload("res://scripts/world/bastion_wall.gd")
const DIRS := [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]

@onready var terrain: TerrainManager = $"../TerrainManager"
@onready var director: EonDirector = $"../EonDirector"
@onready var rig: PlayerRig = $"../PlayerRig"
@onready var rider: GliderPlayer = $"../PlayerRig/Glider"
@onready var sand := $"../QuicksandField"
var rng := RandomNumberGenerator.new()
var paths := {}
var guide: Array[Vector2i] = []
var exits: Array[Vector2i] = []
var detours: Array[Array] = []
var banks: Node3D
var entrance: Array[Node3D] = []
const MOUTH := 64.0
const REAR := 48.0
var audio := AudioStreamPlayer.new()
var grain_material := StandardMaterial3D.new()
var armed := true
var departure_x := INF
var elapsed := 0.0
var escaped := false
var origin := Vector2.ZERO


func _ready() -> void:
	grain_material.albedo_color = Color("ca8050")
	director.attempt_started.connect(_reset)
	director.player_died.connect(_clear.unbind(1))
	audio.bus = &"SFX"
	add_child(audio)
	last_col = 10 + 3*(difficulty-1)
	var center := 1500.0 if difficulty == 2 else 0.0
	var reach := 430.0 if difficulty == 2 else 700.0
	if difficulty == 3:
		var segment := LevelRun.segment_east_west_x(3)
		center = -(segment.x+segment.y)*0.5
		reach = (segment.x-segment.y)*0.5
		spacing = 54.0
	for key in sand.sites.keys():
		var site = sand.sites[key]
		if absf(terrain.run_origin.x-site.center.x-center) < reach+site.radius:
			sand.sites.erase(key)


func _clear() -> void:
	entrance.clear()
	currents.clear()
	gates.clear()
	armed = false
	audio.stop()
	remove_from_group("wind_tunnels")
	if banks:
		remove_child(banks)
		banks.queue_free()
		banks = null


func _reset() -> void:
	_clear()
	departure_x = INF
	armed = not director.is_rescuing_eon()


func _line(a: Vector2i, b: Vector2i, guided: bool) -> void:
	var step := (b-a).sign()
	while a != b:
		if not paths.has(a):
			paths[a] = []
		var next := a+step
		if not paths[a].has(next):
			paths[a].append(next)
		if guided:
			guide.append(a)
		else:
			detours.back().append(a)
		a = next


func generate() -> void:
	gate_cells.clear()
	var blind_fork := rng.randi_range(1,5) if difficulty == 3 and rng.randf() < 0.5 else -1
	blind_turns.clear()
	headwinds.clear()
	paths.clear()
	guide.clear()
	detours.clear()
	exits.clear()
	_line(Vector2i.ZERO, Vector2i(2,0), true)
	var row := 0
	for col in range(2,last_col,3):
		detours.append([])
		var short_side := 1 if rng.randf() < 0.5 else -1
		var next_row := row+short_side if rng.randf() < 0.5 else row
		for side in [short_side, -short_side]:
			var guided: bool = side == short_side
			var lane: int = row + side*(1 if guided else rng.randi_range(2,3))
			if guided and col > 2 and next_row == row and rng.randf() < 0.5:
				lane = row
			var end_col: int = col+2
			_line(Vector2i(col,row), Vector2i(col,lane), guided)
			_line(Vector2i(col,lane), Vector2i(end_col,lane), guided)
			if not guided and (difficulty == 3 or (difficulty == 2 and detours.size() in [1,3])):
				var junction := Vector2i(col+1,lane)
				gate_cells.append(junction)
				if difficulty == 2 or detours.size() == blind_fork:
					var blind := junction + Vector2i(0,side)
					paths[junction].append(blind)
					paths[blind] = []
					blind_turns.append(junction)
			if end_col == last_col:
				exits.append(Vector2i(last_col,lane))
			else:
				_line(Vector2i(end_col,lane), Vector2i(end_col,next_row), guided)
		detours.back().append(exits.back() if col+2 == last_col else Vector2i(col+2,next_row))
		if difficulty == 2 and detours.size() in [2,4]:
			var route: Array = detours.back()
			for j in route.size()-1:
				headwinds[[route[j],route[j+1]]] = true
			route.reverse()
		if col+2 < last_col:
			_line(Vector2i(col+2,next_row), Vector2i(col+3,next_row), true)
		row = next_row
	guide.append(exits[0])


func _point(cell: Vector2i) -> Vector2:
	return origin + Vector2(-cell.x, cell.y)*spacing


func _build() -> void:
	armed = false
	escaped = false
	elapsed = 0.0
	origin = Vector2(rider.global_position.x, rider.global_position.z)
	generate()
	banks = Node3D.new()
	add_child(banks)
	_build_entrance()
	for cell: Vector2i in paths:
		if cell.x < 2:
			continue
		for d: Vector2i in DIRS:
			var other := cell+d
			if paths[cell].has(other):
				continue
			if paths.has(other) and (paths[other].has(cell) or other < cell):
				continue
			var mid := (_point(cell)+_point(other))*0.5
			_bank(mid, Vector2.RIGHT if d.y != 0 else Vector2.DOWN, spacing)
	# Only close optional routes. The guided route stays open.
	for junction in gate_cells:
		var gate := _bank(_point(junction)+Vector2.LEFT*spacing*0.5, Vector2.DOWN, spacing)
		gate.position.y = -40
		gates.append(gate)
	_make_wind()
	banks.position.y = -40.0
	audio.stream = Wall.QUAKE
	audio.volume_db = -9
	audio.play()
	add_to_group("wind_tunnels")


func _build_entrance() -> void:
	# End exactly at the east edge of the first fork.
	for side in [-1, 1]:
		var corner := origin + Vector2(0,side*MOUTH)
		var throat := origin + Vector2(-1.5*spacing,side*spacing*0.5)
		entrance.append(_bank(corner+Vector2.RIGHT*REAR*0.5,Vector2.RIGHT,REAR))
		entrance.append(_bank((corner+throat)*0.5,corner.direction_to(throat),corner.distance_to(throat)))
	entrance.append(_bank(origin+Vector2.RIGHT*REAR,Vector2.DOWN,2*MOUTH))


func _bank(mid: Vector2, axis: Vector2, length_m: float) -> Node3D:
	var bank := Wall.new()
	banks.add_child(bank)
	bank.position = Vector3(mid.x,0,mid.y)
	bank.rotation.y = atan2(axis.x,axis.y)
	bank.west = mid.x+mid.y
	var half := (length_m+THICKNESS)*0.5
	var count := ceili(2*half/11.0)
	var step := 2*half/count
	var samples: Array[Vector3] = []
	bank.solid.collision_layer = 16
	bank.solid.collision_mask = 0
	bank.solid.add_to_group("tower_structure")
	bank.solid.physics_material_override = PhysicsMaterial.new()
	bank.solid.physics_material_override.friction = 0
	for i in count:
		var z := -half+(i+0.5)*step
		var p := mid+axis*z
		var h := terrain.sample_height(p.x,p.y)
		samples.append(Vector3(h-10,h+22,THICKNESS*0.5))
		var piece := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(THICKNESS,32,step)
		piece.shape = box
		piece.position = Vector3(0,h+6,z)
		bank.solid.add_child(piece)
	bank.add_child(bank.solid)
	bank._art.begin(Mesh.PRIMITIVE_TRIANGLES)
	bank._ridge(-half,half,samples)
	bank._art.generate_normals()
	var face := MeshInstance3D.new()
	face.mesh = bank._art.commit()
	bank._art = null
	bank.material.shader = Wall.RIDGE
	bank.material.set_shader_parameter("sand", Wall.SAND.albedo_texture)
	bank.material.set_shader_parameter("tint", Wall.SAND.albedo_color)
	face.material_override = bank.material
	bank.add_child(face)
	bank.add_child(bank._audio)
	bank._grain.size = Vector3(0.24,0.34,0.24)
	bank._grain.material = grain_material
	bank._sand(Vector3(0,samples[count/2].y,0), length_m, terrain.sample_height(mid.x,mid.y))
	bank._warning[0].global_position.z = mid.y
	bank._warning[0].rotation.y = bank.rotation.y
	bank._warning[0].emitting = true
	return bank


func _scatter() -> void:
	for bank in banks.get_children():
		if bank is Wall:
			bank._dust[0].emitting = true


func _make_wind() -> void:
	_add_stream(guide)
	for route in detours:
		currents.append(_add_stream(route))


func _add_stream(route: Array) -> ShaderMaterial:
	var curve := Curve2D.new()
	curve.bake_interval = 3.0
	curve.add_point(_point(route[0]))
	for i in range(1,route.size()-1):
		var p := _point(route[i])
		var incoming := _point(route[i-1]).direction_to(p)
		var outgoing := p.direction_to(_point(route[i+1]))
		if incoming != outgoing:
			curve.add_point(p-incoming*21, Vector2.ZERO, incoming*12)
			curve.add_point(p+outgoing*21, -outgoing*12)
	curve.add_point(_point(route.back()))
	var stream := curve.get_baked_points()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var distance := 0.0
	for i in stream.size():
		if i > 0:
			distance += stream[i].distance_to(stream[i-1])
		var across := stream[maxi(0,i-1)].direction_to(stream[mini(i+1,stream.size()-1)]).orthogonal()
		for j in 13:
			var f := j/12.0
			var p := stream[i]+across*(f-0.5)*19.0
			surface.set_uv(Vector2(distance,f))
			surface.add_vertex(Vector3(p.x,terrain.sample_height(p.x,p.y)+0.6+5*sin(PI*f),p.y))
			if i and j:
				var n := i*13+j
				for k in [n-14,n-13,n,n-14,n,n-1]:
					surface.add_index(k)
	var breeze := MeshInstance3D.new()
	breeze.mesh = surface.commit()
	var mat := ShaderMaterial.new()
	mat.shader = WIND
	mat.set_shader_parameter("length_m",distance)
	mat.set_shader_parameter("feather",0.32)
	mat.set_shader_parameter("fronts",Vector2(1.32,0))
	breeze.material_override = mat
	breeze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	banks.add_child(breeze)
	return mat


func _reverse_current(i: int, backwards: bool) -> void:
	if currents[i].get_shader_parameter("reverse_flow") == backwards:
		return
	currents[i].set_shader_parameter("reverse_flow", backwards)
	var route := detours[i]
	for j in route.size()-1:
		var edge := [route[j],route[j+1]]
		if backwards:
			headwinds[edge] = true
		else:
			headwinds.erase(edge)


func flow_at(pos: Vector3, travel: Vector3) -> float:
	if escaped:
		return 1.0 if travel.x < 0 else 0.0
	var point := Vector2(pos.x,pos.z)
	var heading := Vector2(travel.x,travel.z).normalized()
	var adverse := false
	# At a fork either outgoing direction can catch the wind.
	for cell in paths:
		var start := _point(cell)
		for next in paths[cell]:
			var finish := _point(next)
			var alignment := heading.dot(start.direction_to(finish))
			var near := Geometry2D.get_closest_point_to_segment(point,start,finish)
			if point.distance_squared_to(near) <= 14.0*14.0:
				if headwinds.has([cell,next]):
					if alignment < -0.45:
						return 0.55
					if alignment > 0.45:
						adverse = true
				elif alignment > 0.45:
					return 0.55
	return -0.35 if adverse else 0.0


func _physics_process(delta: float) -> void:
	if not director.startup_complete or rider.freeze or not rider.is_piloted() or rider.is_run_ended():
		return
	if armed and not is_finite(departure_x):
		departure_x = rider.global_position.x
	if armed and rider.velocity.x < -2.0:
		var west := terrain.run_origin.x-rider.global_position.x
		if difficulty >= 2:
			var start := -LevelRun.segment_east_west_x(difficulty).x
			var lead := 68.0 if difficulty == 3 else 120.0
			if west >= start+lead and west < start+lead+40:
				_build()
		elif departure_x-rider.global_position.x >= START_DISTANCE:
			_build()
	if not banks:
		return
	elapsed += delta
	if escaped:
		banks.position.y = -40.0*smoothstep(0,1.6,elapsed)
		if elapsed >= 2.0:
			_clear()
		return
	var rise := (elapsed-WARNING)/RISE_TIME
	banks.position.y = -40.0*(1.0-smoothstep(0.0,1.0,rise))
	# Offset the shared parent rise so the mouth catches early turns.
	for i in entrance.size():
		var delay := 0.18 if i == entrance.size()-1 else 0.0
		entrance[i].position.y = -40.0*(1.0-smoothstep(delay,delay+0.95,elapsed))-banks.position.y
	var dust_time := WARNING + RISE_TIME*0.68
	if elapsed >= dust_time and elapsed-delta < dust_time:
		_scatter()
	if rise < 1.0:
		var camera := rig.get_follow_camera()
		if camera:
			camera.rumble_ground(0.35)
	var pos := rider.global_position
	for i in gates.size():
		var gate := gates[i]
		var phase := fposmod(elapsed + i*7.0, 14.0)
		var target := 0.0 if phase >= 6.0 and phase < 12.0 else -40.0
		if difficulty == 3:
			phase = fposmod(elapsed+i*4.65,12.0)
			target = 0.0 if phase >= 5.5 and phase < 10.5 else -40.0
			_reverse_current(i, phase >= 4.5 and phase < 11.5)
		var nearby := absf(pos.x-gate.position.x) < 18 and absf(pos.z-gate.position.z) < spacing*0.6
		var speed := 16.0 if nearby and target > gate.position.y else 32.0
		gate.position.y = move_toward(gate.position.y,target,speed*delta)
	for exit in exits:
		if pos.x <= _point(exit).x and absf(pos.z-_point(exit).y) <= spacing*0.5:
			escaped = true
			elapsed = 0
			_scatter()
			audio.stream = Wall.IMPACT
			audio.play()
			break
