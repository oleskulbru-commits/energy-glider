extends Node3D

const SAND := preload("res://assets/materials/sand.tres")
const RIDGE := preload("res://shaders/bastion_sand.gdshader")
const QUAKE := preload("res://assets/audio/rifts/quake.wav")
const IMPACT := preload("res://assets/audio/rifts/rupture.wav")
const HALF_SPAN := 356.0
const DEPTH := 6.0
const RISE_TIME := 2.1
const WARNING := 0.6
const LEVEL_ONE_SPACING := 100.0
const LIP := 10.0
const RUN := 64
const WIDTH := 20
const TRAVEL := 12.0

class SlidingGate:
	var body := AnimatableBody3D.new()
	var rest: Vector2
	var phase := 0.0
	var rate: float

var west: float
var gates: Array[Vector2] = []
var main_gate := 0
var moving := false
var sliders: Array[SlidingGate] = []
var _tier := 1
var ramp_z := INF
var ramp_frame := Transform2D.IDENTITY
var ramp_heights := PackedFloat32Array()
var material := ShaderMaterial.new()
var solid := StaticBody3D.new()
var age := 0.0
var rising := false
var raised := false
var passed := false
var struck := false
var launched := false
var _drop := 0.0
var _floor := INF
var _vertex_count := 0
var _art := SurfaceTool.new()
var _grain := BoxMesh.new()
var _dust: Array[CPUParticles3D] = []
var _warning: Array[CPUParticles3D] = []
var _audio := AudioStreamPlayer.new()
var _terrain: TerrainManager


func build(world: TerrainManager, distance: float, gate: float, ramp: float, rng: RandomNumberGenerator,
		tier := 1, sliding := false, gate_count := 5) -> void:
	_terrain = world
	_tier = tier
	moving = sliding
	west = distance
	position.x = world.run_origin.x - west
	ramp_z = ramp
	if is_finite(ramp):
		# Local X points downhill. Angle the approach in from the outside lane.
		var angle := signf(ramp-gate)*PI/4 if tier == 1 else 0.0
		var lip_x := (LEVEL_ONE_SPACING - RUN*cos(angle))*0.5 if tier == 1 else LIP
		ramp_frame = Transform2D(angle, Vector2(lip_x, ramp))
	material.shader = RIDGE
	material.set_shader_parameter("sand", SAND.albedo_texture)
	material.set_shader_parameter("tint", SAND.albedo_color)
	solid.collision_layer = 16
	solid.collision_mask = 0
	solid.add_to_group("tower_structure")
	solid.add_to_group("bastion_wall")
	var friction := PhysicsMaterial.new()
	friction.friction = 0.0
	solid.physics_material_override = friction
	_grain.size = Vector3(0.23, 0.32, 0.23)
	var finish := StandardMaterial3D.new()
	finish.albedo_color = Color("ca8050")
	_grain.material = finish
	_art.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cursor := -HALF_SPAN
	var recess := TRAVEL if moving else 0.0
	# Keep the slalom lane. On two-gate walls put the spare opening on
	# the opposite side of the course, away from the ramp.
	main_gate = gate_count / 2
	if gate_count == 2 and gate < 0.0:
		main_gate = 0
	var spacing := 110.0 if gate_count == 5 else 180.0
	for i in range(-main_gate, gate_count - main_gate):
		var center := gate + i * spacing
		if i != 0:
			var jitter := 28.0 if tier == 1 else 9.0
			center += rng.randf_range(-jitter, jitter)
		var half := rng.randf_range(12.0, 18.0) if tier == 1 else rng.randf_range(8.0, 14.0)
		gates.append(Vector2(center - half, center + half))
		_span(cursor, center - half - recess, rng)
		cursor = center + half + recess
	_span(cursor, HALF_SPAN, rng)
	if moving:
		for opening in gates:
			_build_slider(opening, rng)
	var face := MeshInstance3D.new()
	if is_finite(ramp_z):
		_build_ramp()
	_art.generate_normals()
	face.mesh = _art.commit()
	face.material_override = material
	add_child(face)
	_drop = maxf(24.0, face.mesh.get_aabb().end.y - _floor + 3.0)
	if moving:
		_drop += 10.0
	_art = null
	_audio.bus = &"SFX"
	add_child(_audio)
	position.y = -_drop
	hide()


# Cross-section from the windward foot over the crest to the lee side.
const PROFILE := [
	Vector2(1.9, 0), Vector2(1.2, 0.24), Vector2(1, 0.42), Vector2(0.96, 0.68),
	Vector2(0.84, 0.84), Vector2(0.58, 0.95), Vector2(0.16, 1), Vector2(-0.26, 0.98),
	Vector2(-0.72, 0.87), Vector2(-0.96, 0.68), Vector2(-1, 0.42),
	Vector2(-1.18, 0.24), Vector2(-1.8, 0)
]


func _ridge(low: float, high: float, sections: Array[Vector3]) -> void:
	# Interpolate the collider samples (bottom, crest, half-depth) into one bank.
	var steps := ceili((high-low)/1.5)
	var stride := PROFILE.size()
	for i in steps+1:
		var t := float(i)/steps
		var z := lerpf(low, high, t)
		var u := clampf(t*sections.size()-0.5, 0, sections.size()-1)
		var k := floori(u)
		var section := sections[k].lerp(sections[mini(k+1, sections.size()-1)], u-k)
		var edge := 1.0-smoothstep(0, 3, minf(z-low, high-z))
		var wave := sin(z*0.32 + west) + 0.4*sin(z*0.83)
		var crest := section.y + 0.6*wave - edge*1.25
		var start := _vertex_count
		for p: Vector2 in PROFILE:
			var y := lerpf(section.x, crest, p.y)
			var width := section.z*(1.0-edge*0.17) + 0.2*sin(z*0.91+y*0.35)
			var x := p.x*width + wave*p.y*p.y*0.55
			_art.add_vertex(Vector3(x,y,z))
			_vertex_count += 1
		if i > 0:
			for j in stride-1:
				var a := start+j-stride
				var b := start+j
				for index in [a,b,a+1,a+1,b,b+1]:
					_art.add_index(index)
		if i == 0 or i == steps:
			var hub := _vertex_count
			_art.add_vertex(Vector3(0, (section.x+crest)*0.5, z))
			_vertex_count += 1
			for j in stride:
				var a := start+j
				var b := start+(j+1)%stride
				_art.add_index(hub)
				_art.add_index(a if i == 0 else b)
				_art.add_index(b if i == 0 else a)


func _build_slider(opening: Vector2, rng: RandomNumberGenerator) -> void:
	# Both jambs ride one carriage. They overlap the fixed wall at either
	# extreme, leaving no seam or second gap as the opening translates.
	var slider := SlidingGate.new()
	slider.rest = opening
	slider.rate = rng.randf_range(0.36, 0.55) * (1 if sliders.size() % 2 == 0 else -1)
	var body := slider.body
	body.collision_layer = 0
	body.collision_mask = 0
	body.physics_material_override = solid.physics_material_override
	body.add_to_group("tower_structure")
	body.add_to_group("bastion_wall")
	var fixed_art := _art
	var fixed_count := _vertex_count
	_vertex_count = 0
	_art = SurfaceTool.new()
	_art.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: int in [-1, 1]:
		var edge := opening.x if side < 0 else opening.y
		var width := TRAVEL * 2.0 + 3.0
		var center := edge + side * width * 0.5
		var bottom := INF
		var top := -INF
		for k in 10:
			var z := edge + side * lerpf(-TRAVEL, width + TRAVEL, k / 9.0)
			var ground := _terrain.sample_height(position.x, z)
			bottom = minf(bottom, ground - 6.0)
			top = maxf(top, ground + 19.0)
		_floor = minf(_floor, bottom)
		var middle := Vector3(0, (top + bottom) * 0.5, center)
		var dimensions := Vector3(8.4, top - bottom, width)
		_ridge(center-width*0.5, center+width*0.5, [Vector3(bottom, top, dimensions.x*0.5)])
		var shape := BoxShape3D.new()
		shape.size = dimensions
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = middle
		body.add_child(collision)
	var face := MeshInstance3D.new()
	_art.generate_normals()
	face.mesh = _art.commit()
	face.material_override = material
	body.add_child(face)
	_art = fixed_art
	_vertex_count = fixed_count
	# Rise with the parent before enabling physics synchronisation.
	body.sync_to_physics = false
	add_child(body)
	sliders.append(slider)


func slide(delta: float, rider: Vector3) -> void:
	for i in sliders.size():
		var slider := sliders[i]
		var lateral := absf(rider.z - (slider.rest.x + slider.rest.y) * 0.5)
		var approach := absf(rider.x - position.x)
		# Ease to a stop locally before the nose enters the opening. Holding
		# the phase also prevents a catch-up jump when the rider moves away.
		var pace := smoothstep(12.0, 25.0, maxf(approach, lateral - 38.0))
		slider.phase = wrapf(slider.phase + slider.rate * delta * pace, 0.0, TAU)
		var offset := TRAVEL * sin(slider.phase)
		gates[i] = slider.rest + Vector2.ONE * offset
		slider.body.position.z = offset


func _span(low: float, high: float, rng: RandomNumberGenerator) -> void:
	var count := maxi(1, ceili((high - low) / 12.0))
	var step := (high - low) / count
	var height := rng.randf_range(12.0, 15.0) if _tier == 1 else rng.randf_range(16.0, 20.0)
	var sections: Array[Vector3] = []
	for i in count:
		var z := low + (i + 0.5) * step
		var base := _terrain.sample_height(position.x, z)
		var left := _terrain.sample_height(position.x, z - step * 0.5)
		var right := _terrain.sample_height(position.x, z + step * 0.5)
		var bottom := minf(base, minf(left, right)) - 8.0
		_floor = minf(_floor, bottom)
		var end := not moving and (i == 0 or i == count - 1)
		var top := maxf(base, maxf(left, right)) + height + (2.5 if end else 0.0)
		var h := top - bottom
		var center := Vector3(0, (top + bottom) * 0.5, z)
		var depth := DEPTH + (1.2 if end else 0.0)
		sections.append(Vector3(bottom, top, (depth+0.8)*0.5))
		var shape := BoxShape3D.new()
		shape.size = Vector3(depth+0.8, h, step)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = center
		solid.add_child(collision)
		if absf(z) < 225.0:
			_sand(Vector3(depth*0.5+0.7, top, z), step)
			var plume := _dust.back().duplicate() as CPUParticles3D
			plume.amount = 26
			plume.lifetime = 1.1
			plume.direction = Vector3.UP
			plume.initial_velocity_min = 3.0
			plume.initial_velocity_max = 8.0
			plume.gravity = Vector3.DOWN*12.0
			add_child(plume)
			plume.top_level = true
			plume.global_position = Vector3(position.x, base+0.2, z)
			_warning.append(plume)
	_ridge(low, high, sections)


func _sand(at: Vector3, span: float) -> void:
	var dust := CPUParticles3D.new()
	dust.emitting = false
	dust.amount = 54
	dust.lifetime = 1.55
	dust.one_shot = true
	dust.local_coords = false
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(0.45, 0.3, span*0.5)
	dust.direction = Vector3(1, 0.2, 0)
	dust.initial_velocity_min = 0.7
	dust.initial_velocity_max = 3.6
	dust.gravity = Vector3.DOWN * 19.0
	dust.scale_amount_min = 0.16
	dust.scale_amount_max = 0.8
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.mesh = _grain
	add_child(dust)
	dust.position = at
	_dust.append(dust)


func ramp_reach() -> float:
	return ramp_frame.origin.x + RUN*ramp_frame.x.x + WIDTH*absf(ramp_frame.y.x)


func _build_ramp() -> void:
	# The deck and the glider's ground probes share the same triangle grid.
	var lip := -INF
	for z in range(-WIDTH, WIDTH+1, 2):
		lip = maxf(lip, _terrain.sample_height(position.x, ramp_z+z) + 16.0)
	for child in solid.get_children():
		if absf(child.position.z - ramp_z) < 20.0:
			lip = maxf(lip, child.position.y + child.shape.size.y*0.5 + 1.2)
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in RUN+1:
		var downhill := RUN - row
		var t := float(row) / RUN
		for col in WIDTH+1:
			var lateral := col*2 - WIDTH
			var point := ramp_frame * Vector2(downhill, lateral)
			var base := ramp_frame * Vector2(RUN, lateral)
			var x := point.x
			var z := point.y
			var ground := _terrain.sample_height(position.x + x, z)
			var foot := _terrain.sample_height(position.x + base.x, base.y)
			var slope := lerpf(foot, lip, t)
			var edge := smoothstep(11.0, WIDTH, absf(lateral))
			var y := lerpf(maxf(ground, slope), ground-0.4, edge)
			y = lerpf(ground-0.35, y, smoothstep(0.0, 0.12, t))
			ramp_heights.append(y)
			# Close the lip in the visual mesh only, following the exact deck edge.
			if row == RUN:
				var n := _vertex_count
				_art.add_vertex(Vector3(x,ground-4.0,z))
				_vertex_count += 1
				_art.add_vertex(Vector3(x,y,z))
				_vertex_count += 1
				if col > 0:
					for index in [n-2,n-1,n,n,n-1,n+1]:
						_art.add_index(index)
			mesh.add_vertex(Vector3(x,y,z))
			if row > 0 and col > 0:
				var i := row*(WIDTH+1)+col
				for index in [i-WIDTH-2, i-WIDTH-1, i-1, i-WIDTH-1, i, i-1]:
					mesh.add_index(index)
	mesh.generate_normals()
	var deck := MeshInstance3D.new()
	deck.mesh = mesh.commit()
	deck.material_override = material
	add_child(deck)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = deck.mesh.create_trimesh_shape()
	body.add_child(shape)
	solid.add_child(body)


func height_at(x: float, z: float) -> float:
	if not raised or ramp_heights.is_empty():
		return -INF
	var deck := ramp_frame.affine_inverse() * Vector2(x-position.x, z)
	var u := (deck.y+WIDTH)*0.5
	var v := RUN-deck.x
	if u < 0 or u >= WIDTH or v < 0 or v > RUN:
		return -INF
	var col := floori(u)
	var row := mini(floori(v), RUN-1)
	var i := row*(WIDTH+1)+col
	u -= col
	v -= row
	var a := ramp_heights[i]
	var b := ramp_heights[i+1]
	var c := ramp_heights[i+WIDTH+1]
	var d := ramp_heights[i+WIDTH+2]
	if u+v <= 1.0:
		return a*(1.0-u-v)+b*u+c*v
	return d*(u+v-1.0)+b*(1.0-v)+c*(1.0-u)


func advance(delta: float, camera: GliderCamera) -> void:
	if raised:
		return
	if not rising:
		rising = true
		show()
		for plume in _warning:
			plume.emitting = true
		_warning.clear()
		_audio.stream = QUAKE
		_audio.volume_db = -10.0
		_audio.play()
	age += delta
	var t := clampf((age-WARNING)/RISE_TIME, 0.0, 1.0)
	position.y = -_drop * (1.0-smoothstep(0.0,1.0,t))
	if camera != null:
		camera.rumble_ground(0.18 + 0.2 * t)
	if t >= 0.72 and not _dust.is_empty():
		for dust in _dust:
			dust.emitting = true
		_dust.clear()
	if t >= 1.0:
		raised = true
		add_child(solid)
		for slider in sliders:
			slider.body.collision_layer = 16
			slider.body.sync_to_physics = true
		_audio.stream = IMPACT
		_audio.pitch_scale = 0.75
		_audio.volume_db = -12.0
		_audio.play()
		if camera != null:
			camera.rumble_ground(0.85)


func _exit_tree() -> void:
	if solid.get_parent() == null:
		solid.free()
