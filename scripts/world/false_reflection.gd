extends Node3D

signal selected(index: int)

const BURST_TIME := 1.18 # Ground travel ends at 1.0, followed by the vertical ascent.
const MirageBurst := preload("res://scripts/vfx/mirage_burst.gd")
const REACH := 100.0
const LOCK_DISTANCE := 15.0
const MIRAGE := preload("res://shaders/false_reflection.gdshader")
const HOURGLASS := preload("res://shaders/broken_hourglass.gdshader")
const EYE := preload("res://shaders/sleepless_eye.gdshader")
const PYRAMID := preload("res://shaders/fallen_pyramid.gdshader")
const CURRENT := preload("res://shaders/defiant_current.gdshader")
const SUN := preload("res://shaders/hollow_sun.gdshader")
const TRACE := preload("res://shaders/golden_trace.gdshader")
const TracePatterns := preload("res://scripts/world/trace_patterns.gd")
const TRACE_SECONDS := 5.0
const BORDER_CHANCE := 0.35
const BORDER_COUNT := 4
const SPACING := 200.0

enum Trial { FALSE_REFLECTION, BROKEN_HOURGLASS, SLEEPLESS_EYE, FALLEN_PYRAMID, DEFIANT_CURRENT, HOLLOW_SUN, GOLDEN_TRACE }
# Order matches the seal designs in fallen_pyramid.gdshader.
enum Seal { DIAMOND, ANKH, EYE_OF_RA, SUN, SCARAB, LOTUS, DJED, CRESCENT }
var trial := Trial.FALSE_REFLECTION
var center: Vector2
var gathering: Array[CPUParticles3D] = []

@onready var director := $"../../EonDirector" as EonDirector
@onready var terrain: TerrainManager = $"../../TerrainManager"
@onready var rider: GliderPlayer = $"../../PlayerRig/Glider"
var rings: Array[MeshInstance3D] = []
var odd_index: int
var blink_offset := 0.0
var selected_index := -1
var resolution_time := 0.0
var motes := CPUParticles3D.new()
var hum := AudioStreamPlayer.new()
var phase := 0.0
var elapsed := 0.0
var current_speed := 1.0


# Roll once per encounter. The odd eye can lead or lag the pair.
static func _roll_blink_offset(seed_value: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var roll := rng.randf()
	if roll < 0.20:
		return 1.0
	var direction := -1.0 if rng.randf() < 0.5 else 1.0
	if roll < 0.70:
		return direction * rng.randf_range(0.26, 0.43)
	return _hard_blink_offset(seed_value)


# Tightest desync: the odd eye leads or lags by only 0.10 to 0.18 seconds.
static func _hard_blink_offset(seed_value: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var direction := -1.0 if rng.randf() < 0.5 else 1.0
	return direction * rng.randf_range(0.10, 0.18)


static func _pyramid_art(seed_value: int) -> Array[Vector2i]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	# Each design is (seal, border). Change exactly one feature on the odd pyramid.
	var common := Vector2i(rng.randi_range(0, Seal.size() - 1), rng.randi_range(0, BORDER_COUNT - 1))
	var odd := common
	if rng.randf() < BORDER_CHANCE:
		odd.y = (common.y + rng.randi_range(1, BORDER_COUNT - 1)) % BORDER_COUNT
	else:
		odd.x = (common.x + rng.randi_range(1, Seal.size() - 1)) % Seal.size()
	return [common, odd]


func _ready() -> void:
	var highest := -INF
	# Lift the whole formation over ridges on the three approach lines.
	for lane in range(-1, 2):
		var z := center.y + lane * SPACING
		for step in range(0, 601, 30):
			var approach_z := lerpf(z, terrain.run_origin.y, step / 600.0)
			highest = maxf(highest, terrain.sample_height(center.x + step, approach_z))
	var lift := 21.0
	if trial == Trial.FALLEN_PYRAMID:
		lift = 26.0
	elif trial in [Trial.HOLLOW_SUN, Trial.GOLDEN_TRACE]:
		lift = 30.0
	global_position = Vector3(center.x, highest + lift, center.y)
	odd_index = posmod(hash([terrain.world_seed, center, "reflection"]), 3)
	if trial == Trial.SLEEPLESS_EYE:
		blink_offset = _roll_blink_offset(hash([terrain.world_seed, global_position, "eye_timing"]))
	var sun_speed := 1.0
	var sun_lanes := 24
	if trial == Trial.HOLLOW_SUN:
		# Vary the encounter, keeping the three suns identical except for radial flow.
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([terrain.world_seed, global_position, "solar_wind"])
		sun_speed = rng.randf_range(0.8, 1.25)
		sun_lanes = rng.randi_range(20, 30)
	var drawings: Array[PackedVector2Array]
	if trial == Trial.GOLDEN_TRACE:
		drawings = TracePatterns.pick(hash([terrain.world_seed, global_position, "trace"]))
	var art: Array[Vector2i]
	var shape: Mesh
	if trial == Trial.FALLEN_PYRAMID:
		art = _pyramid_art(hash([terrain.world_seed, global_position, "pyramid_art"]))
		shape = _pyramid_mesh()
	elif trial == Trial.DEFIANT_CURRENT:
		# One speed for all three currents in this encounter.
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([terrain.world_seed, global_position, "current_speed"])
		current_speed = rng.randf_range(0.3, 1.3)
		var column := CylinderMesh.new()
		column.top_radius = 15.0
		column.bottom_radius = 15.0
		column.height = 42.0
		column.cap_top = false
		column.cap_bottom = false
		column.radial_segments = 64
		column.rings = 64
		shape = column
	else:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * (62.0 if trial in [Trial.HOLLOW_SUN, Trial.GOLDEN_TRACE] else 52.0)
		shape = quad
	for i in 3:
		var ring := MeshInstance3D.new()
		ring.mesh = shape
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var gold := ShaderMaterial.new()
		gold.shader = [MIRAGE, HOURGLASS, EYE, PYRAMID, CURRENT, SUN, TRACE][trial]
		if trial in [Trial.FALSE_REFLECTION, Trial.BROKEN_HOURGLASS, Trial.DEFIANT_CURRENT]:
			gold.set_shader_parameter("spin", -1.0 if i == odd_index else 1.0)
		elif trial == Trial.GOLDEN_TRACE:
			gold.set_shader_parameter("points", drawings[1] if i == odd_index else drawings[0])
		elif trial == Trial.HOLLOW_SUN:
			gold.set_shader_parameter("direction", -1.0 if i == odd_index else 1.0)
			gold.set_shader_parameter("speed", sun_speed)
			gold.set_shader_parameter("lanes", float(sun_lanes))
		elif trial == Trial.FALLEN_PYRAMID:
			var design := art[1] if i == odd_index else art[0]
			gold.set_shader_parameter("motif", design.x)
			gold.set_shader_parameter("border", design.y)
		gold.set_shader_parameter("opacity", 0.0)
		ring.material_override = gold
		add_child(ring)
		ring.position.z = (i - 1) * SPACING
		ring.rotation.y = PI / 2.0
		rings.append(ring)
	hum.bus = &"SFX"
	hum.stream = _resonance()
	add_child(hum)
	_setup_motes()
	_summon()


# Three closed sections keep the underside visible from below.
static func _pyramid_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	for band: Vector2 in [Vector2(-15.0, -11.0), Vector2(-10.25, 7.0), Vector2(8.2, 15.0)]:
		var bottom := (15.0 - band.x) * 0.54
		var top := (15.0 - band.y) * 0.54
		for side in 4:
			var turn := Basis(Vector3.UP, side * PI / 2.0)
			var a := turn * Vector3(-bottom, band.x, bottom)
			var b := turn * Vector3(bottom, band.x, bottom)
			var c := turn * Vector3(-top, band.y, top)
			var d := turn * Vector3(top, band.y, top)
			for point in [a, c, b, a, b, Vector3.UP * band.x]:
				surface.add_vertex(point)
			if top > 0.0:
				for point in [b, c, d, c, Vector3.UP * band.y, d]:
					surface.add_vertex(point)
	surface.generate_normals()
	return surface.commit()


func _summon() -> void:
	var call_sound := AudioStreamPlayer.new()
	call_sound.stream = hum.stream
	call_sound.bus = hum.bus
	call_sound.volume_linear = 0.0
	call_sound.pitch_scale = 0.75
	add_child(call_sound)
	call_sound.play()
	var chime := call_sound.create_tween()
	chime.tween_property(call_sound, "volume_linear", 0.25, 0.22)
	chime.parallel().tween_property(call_sound, "pitch_scale", 1.5, 1.25)
	chime.parallel().tween_property(call_sound, "volume_linear", 0.0, 1.03).set_delay(0.22)
	chime.tween_callback(call_sound.queue_free)
	for ring in rings:
		var sparks := _dust(self, true, 100, false)
		sparks.position = ring.position
		sparks.local_coords = true
		sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
		sparks.emission_sphere_radius = 32.0
		sparks.radial_accel_min = -38.0
		sparks.radial_accel_max = -32.0
		sparks.gravity = Vector3.ZERO
		sparks.scale_amount_max = 11.0
		sparks.scale_amount_min = 5.0
		gathering.append(sparks)


func _setup_motes() -> void:
	motes.emitting = false
	motes.amount = 120
	motes.lifetime = 1.4
	motes.preprocess = 0.35
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	motes.emission_box_extents = Vector3(6, 7, 13)
	motes.direction = Vector3.UP
	motes.gravity = Vector3.ZERO
	motes.initial_velocity_min = 3.0
	motes.initial_velocity_max = 8.0
	motes.scale_amount_min = 0.35
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2(0.12, 0.28)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	motes.mesh = quad
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	ramp.colors = PackedColorArray([Color(1, 0.6, 0, 0), Color(2, 1.3, 0.3), Color(1, 0.5, 0, 0)])
	motes.color_ramp = ramp
	add_child(motes)


# A seamless, softly beating fifth, distinct from the enemy portal sound.
static func _resonance() -> AudioStreamWAV:
	var tone := AudioStreamWAV.new()
	tone.mix_rate = 22050
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.loop_mode = AudioStreamWAV.LOOP_FORWARD
	tone.loop_end = tone.mix_rate
	var pcm := PackedByteArray()
	pcm.resize(tone.loop_end * 2)
	for i in tone.loop_end:
		var t := TAU * i / tone.mix_rate
		var wave := 0.42 * sin(146 * t) + 0.2 * sin(219 * t)
		wave += 0.12 * sin(292 * t) + 0.09 * sin(293 * t) + 0.05 * sin(584 * t)
		pcm.encode_s16(i * 2, roundi(wave * 32767))
	tone.data = pcm
	return tone


func _lock(index: int) -> void:
	selected_index = index
	get_tree().create_timer(7.0, false).timeout.connect(queue_free)
	var accent := create_tween()
	var correct := index == odd_index
	accent.tween_property(hum, "pitch_scale", 1.85 if correct else 0.46, 0.32)
	accent.tween_property(hum, "volume_linear", 0.0, 1.1)
	motes.emitting = false
	# The selected ring is overhead by now. Burst at riding height immediately.
	var burst := MirageBurst.new()
	add_child(burst)
	var forward := Vector3(sin(rider.get_yaw()), 0, cos(rider.get_yaw()))
	burst.global_position = rider.global_position + forward * 14.0 + Vector3.UP * 2.0
	burst.rotation.y = rider.get_yaw()
	burst.explode(correct)
	if correct:
		var dune := TerrainManager.JumpDune.new()
		terrain.add_child(dune)
		var entrance := rings[index].global_position + Vector3.LEFT * TerrainManager.JumpDune.APPROACH
		dune.setup(terrain, rider, entrance)
		_send_energy(entrance)
	else:
		rings[odd_index].material_override.set_shader_parameter("charge", 1.0)
	accent.tween_callback(hum.stop)
	selected.emit(index)


func _dust(parent: Node3D, gold: bool, count: int, transient := true) -> CPUParticles3D:
	var dust := CPUParticles3D.new()
	dust.emitting = false
	dust.amount = count
	dust.lifetime = 1.25
	dust.local_coords = false
	dust.gravity = Vector3.DOWN * (8.0 if gold else 24.0)
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.scale_amount_min = 0.3
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.18, 0.55, 0.24) if gold else Vector3.ONE * 0.36
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(4, 2.2, 0.35) if gold else Color("20131a")
	mesh.material = material
	dust.mesh = mesh
	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0, 1))
	scale_curve.add_point(Vector2(0.55, 0.8))
	scale_curve.add_point(Vector2(1, 0))
	dust.scale_amount_curve = scale_curve
	parent.add_child(dust)
	if transient:
		dust.finished.connect(dust.queue_free)
	return dust


func _send_energy(entrance: Vector3) -> void:
	for lane in range(-1, 2):
		var trail := _dust(self, true, 520)
		trail.gravity = Vector3.UP * 3.0
		trail.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		trail.emission_sphere_radius = 0.8
		var ribbon := MeshInstance3D.new()
		ribbon.mesh = ImmediateMesh.new()
		ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var gold := StandardMaterial3D.new()
		gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gold.cull_mode = BaseMaterial3D.CULL_DISABLED
		gold.albedo_color = Color(3.2, 1.65, 0.18)
		ribbon.material_override = gold
		trail.add_child(ribbon)
		_move_light(0.0, trail, entrance, lane, ribbon)
		trail.emitting = true
		var race := trail.create_tween()
		race.tween_method(_move_light.bind(trail, entrance, lane, ribbon), 0.0, 1.0, 3.1 + 0.22 * lane)
		race.tween_method(_move_light.bind(trail, entrance, lane, ribbon), 1.0, BURST_TIME, 0.55)
		race.tween_callback(_firework.bind(trail, lane))
		race.tween_callback(trail.queue_free).set_delay(trail.lifetime)


func _light_point(t: float, entrance: Vector3, lane: int) -> Vector3:
	var along := minf(t, 1.0)
	var x := lerpf(global_position.x, entrance.x, along)
	var z := entrance.z + lane * (4.0 + 30.0 * along) + sin(along * TAU * 2) * 4.0
	var lift := smoothstep(1.0, BURST_TIME, t) * (58.0 if lane == 0 else 38.0)
	return Vector3(x, terrain.sample_height(x, z) + 2.5 + lift, z)


func _move_light(t: float, trail: CPUParticles3D, entrance: Vector3, lane: int, ribbon: MeshInstance3D) -> void:
	trail.global_position = _light_point(t, entrance, lane)
	var strip := ribbon.mesh as ImmediateMesh
	strip.clear_surfaces()
	if t <= 0.0 or t >= BURST_TIME:
		return
	# Draw a tapered tail along the flight path and draw it into the burst.
	var tail := maxf(0.0, t - 0.18 * (1.0 - smoothstep(BURST_TIME - 0.07, BURST_TIME, t)))
	strip.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 25:
		var u := i / 24.0
		var p := _light_point(lerpf(tail, t, u), entrance, lane) - trail.global_position
		var edge := Vector3(0, 0.48, 0.75) * u
		strip.surface_add_vertex(p - edge)
		strip.surface_add_vertex(p + edge)
	strip.surface_end()


func _firework(trail: CPUParticles3D, lane: int) -> void:
	trail.emitting = false
	for outer in [true, false]:
		var sparks := _dust(self, true, 240 if outer else 110)
		sparks.global_position = trail.global_position
		sparks.one_shot = true
		sparks.explosiveness = 0.98
		sparks.spread = 180.0
		sparks.lifetime = 2.3 if outer else 1.45
		sparks.gravity = Vector3.DOWN * 17.0
		var speed := (31.0 if outer else 16.0) * (1.25 if lane == 0 else 1.0)
		sparks.initial_velocity_min = speed * 0.87
		sparks.initial_velocity_max = speed
		sparks.scale_amount_min = 1.2
		sparks.scale_amount_max = 3.6
		sparks.emitting = true


func _resolve(delta: float) -> void:
	var correct := selected_index == odd_index
	var reveal := 0.0 if correct else 1.4
	var before := resolution_time - reveal
	resolution_time += delta
	var t := resolution_time - reveal
	for i in rings.size():
		var ring := rings[i]
		var gold := ring.material_override as ShaderMaterial
		if t < 0:
			gold.set_shader_parameter("charge", 1.0 if i == odd_index else 0.0)
			gold.set_shader_parameter("pulse", 1.0 if i == odd_index else 0.0)
			gold.set_shader_parameter("opacity", 1.0 if i == odd_index else 0.24)
			continue
		if before <= 0.0:
			var dust := _dust(self, correct, 350 if correct else 600)
			dust.global_transform = ring.global_transform
			dust.local_coords = true
			dust.one_shot = true
			dust.explosiveness = 0.92
			dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
			dust.emission_ring_axis = Vector3.BACK
			dust.emission_ring_radius = 16.0
			dust.emission_ring_inner_radius = 11.0
			dust.emission_ring_height = 1.0
			dust.spread = 180.0
			dust.initial_velocity_min = 3.0
			dust.initial_velocity_max = 21.0 if correct else 32.0
			if not correct:
				dust.mesh.material.vertex_color_use_as_albedo = true
				dust.mesh.material.albedo_color = Color.WHITE
				var colors := Gradient.new()
				colors.colors = PackedColorArray([Color(1.6, 0.16, 4.0), Color("10051b"), Color.BLACK])
				colors.offsets = PackedFloat32Array([0.0, 0.34, 1.0])
				dust.color_ramp = colors
			dust.emitting = true
		gold.set_shader_parameter("opacity", 1.0 - smoothstep(0.0, 0.4, t))
		if correct and i != selected_index:
			ring.scale = Vector3.ONE * maxf(0.01, 1.0 - smoothstep(0.0, 0.38, t))
	if t > 0.4:
		for ring in rings:
			ring.hide()
		set_process(false)


func _process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	if selected_index >= 0:
		_resolve(delta)
		return
	if not TerrainManager.JumpDune.has_clearance(director, global_position.x):
		hide()
		hum.stop()
		motes.emitting = false
		return
	var local := rider.global_position - global_position
	var nearest := clampi(roundi(local.z / SPACING) + 1, 0, rings.size() - 1)
	var distance := Vector2(local.x, local.z - rings[nearest].position.z).length()
	visible = distance < 1000.0
	# Lift the distant projection over ridges, then settle at the original
	# world height and scale before the rider reaches the selection zone.
	var projection := smoothstep(140.0, 700.0, distance)
	var forming := distance <= 900.0 and distance > 635.0
	for sparks in gathering:
		if sparks.emitting != forming:
			sparks.emitting = forming
		sparks.visible = forming
		sparks.position.y = 95.0 * projection
	var active := rider.is_piloted() and not rider.is_run_ended() and not rider.freeze
	var charge := 1.0 - smoothstep(LOCK_DISTANCE, REACH, distance) if active else 0.0
	if active and distance < 30.0:
		if not motes.emitting:
			motes.position = Vector3(0.0, local.y + 6.0, rings[nearest].position.z)
			motes.restart()
			motes.emitting = true
	else:
		motes.emitting = false
	if charge > 0.0:
		hum.volume_linear = charge * 0.30
		hum.pitch_scale = lerpf(0.78, 1.24, charge)
		if not hum.playing:
			hum.play()
		if distance <= LOCK_DISTANCE:
			_lock(nearest)
			return
	elif hum.playing:
		hum.stop()
	if not visible:
		return
	# Share the reveal across all lanes, including approaches to an outer ring.
	var clarity := 1.0 - smoothstep(60.0, 205.0, distance)
	elapsed += delta
	phase = wrapf(phase + delta * lerpf(0.18, 0.78, clarity), 0.0, TAU)
	for i in rings.size():
		var ring := rings[i]
		ring.position.y = 95.0 * projection + 0.6 * sin(elapsed * 1.3 + i * 0.8)
		ring.scale = Vector3.ONE * (1.0 + 1.6 * projection)
		var gold := ring.material_override as ShaderMaterial
		var glow := charge if i == nearest else 0.0
		var pulse := 1.0 - smoothstep(LOCK_DISTANCE, 30.0, distance)
		gold.set_shader_parameter("charge", glow)
		gold.set_shader_parameter("pulse", pulse * glow)
		if trial == Trial.GOLDEN_TRACE:
			gold.set_shader_parameter("progress", fposmod(elapsed, TRACE_SECONDS) / TRACE_SECONDS)
		elif trial == Trial.FALLEN_PYRAMID:
			ring.rotation.y = 0.48 + elapsed * 0.22
		elif trial == Trial.SLEEPLESS_EYE:
			# Shared clock keeps the matching pair in sync, even after a pause.
			var beat := fposmod(elapsed + (blink_offset if i == odd_index else 0.0), 2.0)
			var shut := smoothstep(0.40, 0.57, beat) * (1.0 - smoothstep(0.74, 0.98, beat))
			gold.set_shader_parameter("blink", shut)
		elif trial == Trial.DEFIANT_CURRENT:
			gold.set_shader_parameter("flow_time", elapsed * current_speed)
		elif trial in [Trial.BROKEN_HOURGLASS, Trial.HOLLOW_SUN]:
			gold.set_shader_parameter("flow_time", elapsed)
		else:
			gold.set_shader_parameter("phase", phase)
		gold.set_shader_parameter("clarity", clarity)
		gold.set_shader_parameter("opacity", 1.0 - smoothstep(600.0, 750.0, distance))
