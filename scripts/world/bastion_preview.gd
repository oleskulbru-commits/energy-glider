extends Node3D

## Opening two playtest segments only. No rolls in the recovery planner.
const Wall := preload("res://scripts/world/bastion_wall.gd")
const Tunnel := preload("res://scripts/vfx/wind_tunnel.gd")

class SectionWind extends Tunnel:
	const DRIFT_SPEED := 5.5
	var east: float
	var west: float
	var direction: Vector3
	var first_wall_x := INF

	func contains_point(point: Vector3) -> bool:
		return point.x <= east and point.x > west and absf(point.z) <= Wall.HALF_SPAN

	func drift_at(point: Vector3, forward: Vector3) -> Vector3:
		if not contains_point(point):
			return Vector3.ZERO
		if direction.x < 0.0:
			# Catch even a slow or sideways rider, easing off before the first gate.
			return direction * DRIFT_SPEED * smoothstep(0.0, 40.0, point.x-first_wall_x)
		# Ease through the gates and let the normal tunnel boost take over downwind.
		var edge := minf(east-point.x, point.x-west)
		return direction * DRIFT_SPEED * smoothstep(0.0, 12.0, edge) * absf(forward.x)

	func flow_at(world_pos: Vector3, travel: Vector3) -> float:
		if not contains_point(world_pos):
			return 0.0
		var alignment := direction.dot(Vector3(travel.x, 0, travel.z).normalized())
		return signf(alignment) if absf(alignment) >= MIN_ALIGNMENT else 0.0

	# A low, broad arch follows the dunes across its width. Scaling a circular
	# tunnel would put nearly all the streaks above the rider's field of view.
	func build(terrain: TerrainManager, route: Tunnel.Route) -> void:
		sand_route = route
		var axis := route.start.direction_to(route.finish)
		var across := Vector2(-axis.y, axis.x)
		var half_width := Wall.HALF_SPAN if axis.x != 0 else (east-west)*0.5
		var length_m := route.start.distance_to(route.finish)
		var rows := ceili(length_m/6.0)
		var cols := ceili(half_width/2.0)
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for row in rows+1:
			var d := length_m*row/rows
			for col in cols+1:
				var f := float(col)/cols
				var point := route.start + axis*d + across*((2.0*f-1.0)*half_width)
				var height := terrain.sample_height(point.x, point.y) + 1.0 + 9.0*sin(PI*f)
				surface.set_uv(Vector2(d, f*half_width/25.0))
				surface.add_vertex(Vector3(point.x,height,point.y))
				if row and col:
					var n := row*(cols+1)+col
					for index in [n-cols-2,n-cols-1,n,n-cols-2,n,n-1]:
						surface.add_index(index)
		mesh = surface.commit()
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = WIND
		mat.set_shader_parameter("length_m", length_m)
		mat.set_shader_parameter("feather", FEATHER)
		mat.set_shader_parameter("fronts", _fronts)
		material_override = mat
		add_to_group("wind_tunnels")
		add_to_group("sand_tunnels")
		add_to_group("bastion_winds")


const LOOKAHEAD := 335.0
const SAFE_LEAD := 95.0
const SPACING := Wall.SPACING
const GUST_SECONDS := 2.0
@export_range(1, 2) var difficulty := 1

@onready var terrain: TerrainManager = $"../TerrainManager"
@onready var director: EonDirector = $"../EonDirector"
@onready var rig: PlayerRig = $"../PlayerRig"
@onready var rider: GliderPlayer = $"../PlayerRig/Glider"
@onready var health: PlayerHealth = $"../PlayerRig/PlayerHealth"
@onready var sand := $"../QuicksandField"
var walls: Array[Wall] = []
# Keep the playtest layout independent of the persistent terrain seed.
var _layout_rng := RandomNumberGenerator.new()
var _winds: Array[int] = []
var sections: Array[SectionWind] = []
var clean := true
var cleared := 0
var gust_left := 0.0
var _last := Vector3.INF
var _armed := true


func _ready() -> void:
	director.attempt_started.connect(_reset)
	director.player_died.connect(_remove.unbind(1))
	rider.bastion_contact.connect(_contact, CONNECT_DEFERRED)


func _remove() -> void:
	sand.clear_wall_sites(self)
	terrain.bastions.erase(self)
	for section in sections:
		section.remove_from_group("wind_tunnels")
		section.remove_from_group("bastion_winds")
		section.hide()
		section.queue_free()
	sections.clear()
	for wall in walls:
		wall.hide()
		wall.queue_free()
	walls.clear()
	_armed = false
	_last = Vector3.INF
	gust_left = 0.0
	remove_from_group("wind_tunnels")


func _reset() -> void:
	_remove()
	_armed = not director.is_rescuing_eon()
	clean = true
	cleared = 0


func _wall_speeds(count: int) -> Array[float]:
	var speeds: Array[float] = []
	speeds.resize(count)
	speeds.fill(0.0)
	if difficulty == 2:
		var candidates := range(count)
		var moving_count := _layout_rng.randi_range(0, 2)
		var speed := 6.0 if _layout_rng.randf() < 0.5 else -6.0
		for i in moving_count:
			var index: int = candidates.pop_at(_layout_rng.randi_range(0, candidates.size()-1))
			speeds[index] = speed
			speed = -speed
	return speeds


func _build() -> void:
	var rng := _layout_rng
	var counts := [2, 2, 3, 3]
	_winds = [0, 0, -1, 1] # The approach always blows west.
	if difficulty == 2:
		counts.append(3)
		_winds.append(rng.randi_range(-1, 1))
	var count := counts.size()
	var speeds := _wall_speeds(count)
	for i in range(count-1, 0, -1):
		var j := rng.randi_range(0, i)
		var n: int = counts[i]
		counts[i] = counts[j]
		counts[j] = n
		j = rng.randi_range(1, i)
		var wind: int = _winds[i]
		_winds[i] = _winds[j]
		_winds[j] = wind
	var start := -LevelRun.segment_east_west_x(difficulty).x
	var first := start + 275.0
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var second := 0.0
	var first_offset := rng.randf_range(22, 44)
	# Straddle the opening sinkhole and leave a slalom line on its dry side.
	for hole in sand.sites.values():
		var west: float = terrain.run_origin.x - hole.center.x
		if west < start+200 or west > start+530:
			continue
		first = clampf(west - SPACING * 0.5, start+245.0, start+396.0)
		side = 1.0 if hole.center.y < 0 else -1.0
		if absf(hole.center.y) < hole.radius + 36.0:
			var clearance: float = hole.radius - absf(hole.center.y) + 12.0
			first_offset = maxf(first_offset, clearance)
			second = side * (first_offset + rng.randf_range(24, 42))
		break
	var gate := side * first_offset
	for i in count:
		if i == 1 and second != 0.0:
			gate = second
		elif i > 0:
			# Keep the next main opening within a steerable lateral distance.
			var turn := -signf(gate) if absf(gate) > 24.0 else rng.randf_range(-1, 1)
			gate += signf(turn)*rng.randf_range(30, 58)
		var ramp := INF
		var ramp_side := signf(gate)
		if i == 0 or i == count-1:
			if _winds[i] != 0:
				ramp_side = _winds[i]
			ramp = gate - ramp_side*rng.randf_range(51, 67)
		var wall := Wall.new()
		add_child(wall)
		var speed := speeds[i]
		var distance := first+i*SPACING
		if difficulty == 2:
			for hole in sand.sites.values():
				var dx: float = terrain.run_origin.x - hole.center.x - distance
				if dx < -90-hole.radius or dx > hole.radius+12:
					continue
				var dry := -1.0 if hole.center.y >= 0 else 1.0
				gate = dry*absf(gate)
				if is_finite(ramp):
					if _winds[i] == 0:
						ramp_side = -dry
					gate = dry*maxf(2.0, absf(gate))
					ramp = gate - ramp_side*56.0
		wall.build(terrain, distance, gate, ramp, rng, difficulty, speed, counts[i])
		walls.append(wall)
	sand.add_wall_sites(self, walls, Wall.HALF_SPAN)
	terrain.bastions.append(self)


func _start_section(i: int) -> void:
	var section := SectionWind.new()
	section.west = walls[i].position.x
	if i == 0:
		section.first_wall_x = section.west
		section.east = section.west + LOOKAHEAD
	else:
		section.east = walls[i-1].position.x
	var middle := (section.east + section.west)*0.5
	var start := Vector2(section.east, 0)
	var finish := Vector2(section.west, 0)
	var side: int = _winds[i]
	if side != 0:
		start = Vector2(middle, -Wall.HALF_SPAN*side)
		finish = Vector2(middle, Wall.HALF_SPAN*side)
	var heading := start.direction_to(finish)
	section.direction = Vector3(heading.x, 0, heading.y)
	add_child(section)
	var route := Tunnel.Route.new(start, finish)
	route.size_multiplier = (Wall.HALF_SPAN if side == 0 else SPACING*0.5)/5.0
	section.build(terrain, route)
	sections.append(section)


func height_at(x: float, z: float) -> float:
	return maxf(walls.front().height_at(x,z), walls.back().height_at(x,z))


func _physics_process(delta: float) -> void:
	if not _armed or not director.startup_complete or rider.is_run_ended() or not rider.is_piloted():
		return
	if gust_left > 0.0:
		gust_left = maxf(0.0, gust_left-delta)
		if gust_left == 0.0:
			remove_from_group("wind_tunnels")
	if rider.freeze:
		_last = Vector3.INF
		return
	var pos := rider.global_position
	var west := terrain.run_origin.x - pos.x
	if walls.is_empty():
		if rider.velocity.x > -2.0:
			return
		var segment := LevelRun.segment_east_west_x(difficulty)
		if west < -segment.x or west > -segment.y - 50.0:
			return
		_build()
	var continuous := _last != Vector3.INF and _last.distance_squared_to(pos) < 100.0
	for wall in walls:
		var ahead := pos.x - wall.position.x
		if not wall.raised:
			if not wall.rising and (ahead < SAFE_LEAD or ahead > LOOKAHEAD):
				continue
			# A teleport into the footprint must never erect a solid through the rider.
			if ahead < (wall.ramp_reach() if is_finite(wall.ramp_z) else 8.0):
				wall.hide()
				clean = false
				continue
			wall.show()
			wall.advance(delta, rig.get_follow_camera())
			if wall == walls[0] and sections.is_empty():
				_start_section(0)
			continue
		if wall.moving and absf(ahead) < 450.0:
			wall.slide(delta)
		var deck := wall.ramp_frame.affine_inverse() * Vector2(ahead, pos.z)
		if is_finite(wall.ramp_z) and not wall.launched and absf(deck.y) <= 11.0 and not rider.is_braking():
			var height := wall.height_at(pos.x, pos.z)
			if absf(pos.y-height) <= 4.0 and rider.velocity.x < -1.0:
				if deck.x <= 4.0:
					wall.launched = true
					rider.launch_bastion()
				elif rider.is_grounded() and rider.is_forward_held():
					rider.assist_jump_climb()
		if not wall.passed and continuous and _last.x >= wall.position.x-5.0 and ahead < -5.0:
			wall.passed = true
			cleared += 1
			if absf(pos.z) > Wall.HALF_SPAN or rider.is_underground():
				clean = false
			if cleared == walls.size() and clean:
				gust_left = GUST_SECONDS
				add_to_group("wind_tunnels")
	if not sections.is_empty():
		while sections.size() < walls.size():
			var i := sections.size()
			if not walls[i-1].raised or not walls[i].raised:
				break
			_start_section(i)
	_last = pos


func _contact(body: StaticBody3D, speed: float) -> void:
	if not is_instance_valid(body) or rider.is_run_ended():
		return
	var wall := body.get_parent() as Wall
	if wall == null or wall not in walls or wall.passed:
		return
	clean = false
	if wall.struck:
		return
	wall.struck = true
	if speed >= 12.0:
		health.take_damage(8)


func flow_at(_pos: Vector3, travel: Vector3) -> float:
	return 1.0 if gust_left > 0.0 and travel.x < 0.0 else 0.0
