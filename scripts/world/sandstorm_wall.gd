extends MeshInstance3D

## The advancing face and wake use the same local coordinates for visuals and physics.
const SPAWN_RATE := 0.25
const SOLAR_RATE := 0.10
const PUSH_SPEED := 15.6
const GUST_SPEED := 26.0
const SKY := preload("res://assets/materials/desert_sky.tres")
const WALL := preload("res://shaders/sandstorm_wall.gdshader")
const LENGTHS_M := [900.0, 1200.0, 1600.0, 2000.0, 2500.0]
const MAX_LIFETIMES_SEC := [64.0, 64.0, 64.0, 80.0, 100.0]
const WIDTHS := [3200.0, 4000.0, 4800.0, 4800.0, 4800.0]
const WEIGHTS := [30, 30, 20, 15, 5]
const SPEED := 50.0
const FRONT_M := 239.5
var intercept: Vector3
var lead_seconds: float
var size_index := 0
var wrath := false
var _opening_age := -1.0
var _opening_z := 0.0
const PASSAGE_RADIUS := 25.0
const PASSAGE_WIND := 0.20
var _passage_material: ShaderMaterial
var _bend_sign := 1.0
const HIT_RADIUS := 1.5
var _damage_time := 0.0
var _damage_rng := RandomNumberGenerator.new()
var _lightning: MeshInstance3D
var _howl: AudioStreamPlayer
var _weather_bus := &"SFX"
var _muffle: AudioEffectLowPassFilter
var _haven: AudioStreamPlayer
var _chime: AudioStreamPlayer
var _shelter_mix := 0.0
var _was_sheltered := false
var _next_chime := 0.0
var _sound_rng := RandomNumberGenerator.new()
var _entered_at := -1.0
var _intensity := 1.0
var _half_width: float
@onready var _board: GliderPlayer = $"../PlayerRig/Glider"
var _wake_m: float

var _origin: Vector3
var _age := 0.0
var _dust := ShaderMaterial.new()
var _grains := MultiMeshInstance3D.new()
var _sand := ShaderMaterial.new()
var _rumble: AudioStreamPlayer
var _gale: AudioStreamPlayer
var _impact: AudioStreamPlayer
var _struck := false
@onready var _cycle: DayNightCycle = $"../DayNightCycle"
@onready var _streams: WindStreaks = $"../WindStreaks"


static func size_for_roll(roll: int) -> int:
	for i in WEIGHTS.size():
		roll -= WEIGHTS[i]
		if roll < 0:
			return i
	return WEIGHTS.size() - 1


func _set_size(index: int) -> void:
	size_index = index
	_half_width = WIDTHS[index] * 0.5
	# At ground level the half-exposure boundaries are x=239.5 and x=-wake-30.
	_wake_m = LENGTHS_M[index] - FRONT_M - 30.0
	var volume := BoxMesh.new()
	volume.size = Vector3(2.0 * (_wake_m + 300.0), 850.0, WIDTHS[index])
	mesh = volume
	_dust.set_shader_parameter("bounds", volume.size * 0.5)
	_dust.set_shader_parameter("wake", _wake_m)


func _ready() -> void:
	add_to_group(&"sandstorm_walls")
	process_priority = -5
	_origin = Vector3(intercept.x, 255.0, intercept.z)
	extra_cull_margin = 2000.0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_dust.shader = WALL
	_dust.set_shader_parameter("wrath", wrath)
	if wrath:
		_setup_grace_audio()
		_lightning = preload("res://scripts/world/storm_lightning.gd").new()
		add_child(_lightning)
		_lightning.discharged.connect(_on_discharge)
		_lightning.bolt_formed.connect(_on_bolt)
		_howl = _voice(preload("res://assets/audio/sandstorm/wrath_howl.wav"))
	_dust.set_shader_parameter("billows", SKY.get_shader_parameter("cloud_noise"))
	_set_size(size_index)
	_dust.render_priority = -20
	material_override = _dust
	_sand.shader = preload("res://shaders/storm_grains.gdshader")
	_sand.set_shader_parameter("wind", global_basis.x)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = QuadMesh.new()
	batch.instance_count = 6000
	batch.custom_aabb = AABB(Vector3.ONE * -17.0, Vector3.ONE * 34.0)
	_grains.multimesh = batch
	_grains.material_override = _sand
	_grains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grains)
	_grains.top_level = true
	_grains.hide()
	_rumble = _voice(preload("res://assets/audio/sandstorm/front.wav"))
	_gale = _voice(preload("res://assets/audio/sandstorm/gale.wav"))
	_impact = _voice(preload("res://assets/audio/sandstorm/impact.wav"))
	_process(0.0)


func _process(delta: float) -> void:
	_age += delta
	var distance := (_age - lead_seconds) * SPEED - FRONT_M
	global_position = _origin + global_basis.x * distance
	_dust.set_shader_parameter("age", _age)
	# First contact starts a one-way clock, even if the rider leaves and re-enters.
	if _entered_at < 0.0 and _intensity == 1.0 and exposure(_board.global_position) >= 0.5:
		_entered_at = _age
	# Also retire missed storms if the rider stays just ahead of the front.
	var start := _entered_at if _entered_at >= 0.0 else lead_seconds + 60.0
	var limit: float = MAX_LIFETIMES_SEC[size_index]
	_intensity = 1.0 - smoothstep(limit - 10.0, limit, _age - start)
	_dust.set_shader_parameter("intensity", _intensity)
	if _intensity <= 0.0:
		queue_free()
		return
	var camera := get_viewport().get_camera_3d()
	if wrath:
		_update_opening(delta)
		_mix_grace(delta)
		_tick_damage(delta)
	if camera:
		_update_weather(camera.global_position)
		if wrath:
			_lightning.advance(delta, self, camera, $"../TerrainManager", _half_width, _wake_m, _intensity)
		var p := to_local(camera.global_position)
		if p.x < -_wake_m - 1400.0 or (_age > lead_seconds + 60.0 and (absf(p.z) > 3000.0 or p.x > 1500.0)):
			queue_free()


func _update_opening(delta: float) -> void:
	if _opening_age < 0.0:
		var rider := to_local(_board.global_position)
		if rider.x > FRONT_M + 800.0:
			return
		# Sample the full front uniformly, leaving room for the 310 m fade and the opening.
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([$"../TerrainManager".world_seed, intercept, rotation.y, "grace"])
		var limit := _half_width - 350.0
		_opening_z = rng.randf_range(-limit, limit)
		_bend_sign = -1.0 if _opening_z > 0.0 else 1.0
		_build_passage()
		_dust.set_shader_parameter("opening_z", _opening_z)
		_opening_age = 0.0
		_chime.pitch_scale = 0.86
		_chime.volume_linear = 1.35
		_chime.play()
	_opening_age += delta
	_dust.set_shader_parameter("opening", minf(_opening_age / 2.5, 1.0))
	_passage_material.set_shader_parameter("age", _opening_age)
	_passage_material.set_shader_parameter("strength", _intensity * smoothstep(0.4, 2.5, _opening_age))


# Distance runs from the mouth to the wake in storm space. Ease into the
# first bend so the luminous front and the passage share a straight entrance.
func _passage_center(metres: float) -> float:
	var t := maxf(0.0, metres - 65.0)
	var bend := 38.0 * sin(t * TAU / 710.0) + 11.0 * sin(t * TAU / 470.0)
	return _opening_z + _bend_sign * smoothstep(0.0, 150.0, t) * bend


func _build_passage() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length_m: float = LENGTHS_M[size_index]
	var steps := ceili((length_m + 160.0) / 5.0)
	for side in [-1.0, 1.0]:
		for i in steps + 1:
			var metres := lerpf(-80.0, length_m + 80.0, float(i) / steps)
			var z := _passage_center(metres) + PASSAGE_RADIUS * float(side)
			var slope := (_passage_center(metres + 1.0) - _passage_center(metres - 1.0)) * 0.5
			for y in [-160.0, 240.0]:
				surface.set_uv(Vector2(metres, y))
				surface.set_uv2(Vector2(side, 0.0))
				surface.set_normal(Vector3(slope, 0.0, 1.0).normalized())
				surface.add_vertex(Vector3(FRONT_M - metres, y - 255.0, z))
			if i > 0:
				var base := 2 * (i - 1) + (2 * (steps + 1) if side > 0 else 0)
				for index in [0, 1, 2, 2, 1, 3]:
					surface.add_index(base + index)
	var curtains := MeshInstance3D.new()
	curtains.mesh = surface.commit()
	curtains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_passage_material = ShaderMaterial.new()
	_passage_material.shader = preload("res://shaders/grace_passage.gdshader")
	_passage_material.render_priority = -19
	_passage_material.set_shader_parameter("length_m", length_m)
	_passage_material.set_shader_parameter("billows", SKY.get_shader_parameter("cloud_noise"))
	curtains.material_override = _passage_material
	add_child(curtains)


func in_passage(point: Vector3) -> bool:
	if not wrath or _opening_age < 0.0:
		return false
	var p := to_local(point)
	var metres := FRONT_M - p.x
	# Include the softly fading ends where the storm still affects charging.
	if metres < -65.0 or metres > LENGTHS_M[size_index] + 65.0:
		return false
	var radius := PASSAGE_RADIUS * smoothstep(0.4, 2.5, _opening_age)
	return radius > 0.0 and absf(p.z - _passage_center(metres)) <= radius


func intercept_lightning(target: Vector3) -> Vector3:
	if not in_passage(target):
		return target
	var p := to_local(target)
	var metres := FRONT_M - p.x
	var centre := _passage_center(metres)
	var side := 1.0 if p.z >= centre else -1.0
	p.z = centre + side * PASSAGE_RADIUS
	var hit := to_global(p)
	hit.y = $"../TerrainManager".sample_height(hit.x, hit.z) + 12.0
	_passage_material.set_shader_parameter("strike_position", to_local(hit))
	_passage_material.set_shader_parameter("strike_side", side)
	_passage_material.set_shader_parameter("strike_time", _opening_age)
	_passage_material.set_shader_parameter("strike_gain", 0.18 if GameSettings.preferences.get("reduced", false) else 1.0)
	return hit


# Keep the storm itself active for weather, enemies and the lifetime clock.
func rider_exposure(point: Vector3) -> float:
	return 0.0 if in_passage(point) else exposure(point)


func _exposed_rider() -> bool:
	return wrath and not _board.is_run_ended() and not _board.is_underground() and rider_exposure(_board.global_position) >= 0.5


func _tick_damage(delta: float) -> void:
	if not _exposed_rider():
		_damage_time = 0.0
		return
	_damage_time += delta
	while _damage_time >= 1.0:
		_damage_time -= 1.0
		$"../PlayerRig/PlayerHealth".take_damage(1)


func _on_bolt(path: PackedVector3Array) -> void:
	if not _exposed_rider():
		return
	var rider := _board.global_position + Vector3.UP * 0.7
	for i in path.size() - 1:
		var closest := Geometry3D.get_closest_point_to_segment(rider, path[i], path[i + 1])
		if closest.distance_squared_to(rider) <= HIT_RADIUS * HIT_RADIUS:
			$"../PlayerRig/PlayerHealth".take_damage(_damage_rng.randi_range(25, 40))
			return


func _exit_tree() -> void:
	if _muffle != null:
		var index := AudioServer.get_bus_index(_weather_bus)
		if index > 0:
			AudioServer.remove_bus(index)
	if is_instance_valid(_cycle):
		_cycle.storm_shadow = 0.0
		_cycle.storm_dust = 0.0
		_cycle.storm_core = 0.0
		_cycle.wrath_cover = 0.0
	if is_instance_valid(_streams):
		_streams.storm_alignment = 0.0
		_streams.storm_boost = 0.0
		_streams.storm_surge = 0.0


static func at(body: Node3D) -> Node3D:
	if not is_instance_valid(body) or not body.is_inside_tree():
		return null
	return body.get_tree().get_first_node_in_group(&"sandstorm_walls") as Node3D


func exposure(point: Vector3) -> float:
	var p := to_local(point)
	return _span(p) * smoothstep(-65.0, 68.0, _front(p, point.y)) * smoothstep(-95.0, 35.0, p.x + _wake_m)


func _span(p: Vector3) -> float:
	return _intensity * (1.0 - smoothstep(_half_width - 310.0, _half_width, absf(p.z))) * (1.0 - smoothstep(20.0, 210.0, p.y))


func _front(p: Vector3, altitude: float) -> float:
	return 125.0 + 116.0 * (1.0 - smoothstep(20.0, 190.0, altitude)) - p.x


## Weak radio noise precedes the wall and lingers briefly behind it.
func interference(point: Vector3) -> float:
	if in_passage(point):
		return 0.0
	var p := to_local(point)
	return _span(p) * smoothstep(-520.0, 0.0, _front(p, point.y)) * smoothstep(-260.0, 0.0, p.x + _wake_m)


func _wind_strength(point: Vector3) -> float:
	return exposure(point) * (PASSAGE_WIND if in_passage(point) else 1.0)


func push_velocity(point: Vector3, airborne: bool, brake: float, momentum_retention: float = 0.0) -> Vector3:
	var strength := _wind_strength(point)
	if strength <= 0.0:
		return Vector3.ZERO
	var pulse := smoothstep(0.55, 0.94, _gust(to_local(point).z))
	var steady := PUSH_SPEED * (1.0 - clampf(momentum_retention, 0.0, 1.0))
	var speed := steady + (GUST_SPEED - PUSH_SPEED) * pulse
	return global_basis.x * speed * strength * (1.25 if airborne else 1.0) * (1.0 - 0.6 * brake)


func _gust(lateral: float) -> float:
	return 0.5 + 0.29 * sin(_age * 2.7 + lateral * 0.04) + 0.21 * sin(_age * 5.1)


func crosswind(point: Vector3, nose: Vector3) -> float:
	var strength := _wind_strength(point)
	if strength <= 0.0:
		return 0.0
	# Roll the outflow sideways in irregular gusts, independent of frame rate.
	var phase := _age * 1.83 + point.z * 0.017
	var eddy := sin(phase) * 0.6 + sin(phase * 2.17 + _age * 0.37) * 0.4
	var wind := global_basis.x.rotated(Vector3.UP, eddy * 1.15)
	return strength * Vector3.UP.cross(nose).dot(wind) * (0.24 + 0.28 * absf(eddy))


static func core_tint(front: float, wake: float) -> float:
	# Distances to the two faces are equal at the center of any storm.
	return smoothstep(0.0, 0.5, minf(front, wake) / maxf(front + wake, 1.0))


func _update_weather(eye: Vector3) -> void:
	var p := to_local(eye)
	var span := _span(p)
	var front := _front(p, eye.y)
	var wake := p.x + _wake_m
	var cover := span * smoothstep(-510.0, 55.0, front) * smoothstep(-1100.0, 0.0, wake)
	var inside := exposure(eye)
	var gust := _gust(p.z)
	var grit := lerpf(cover * 0.31, 0.78 + 0.22 * gust, inside)
	if _opening_age >= 0.0:
		var metres := FRONT_M - p.x
		var lateral := absf(p.z - _passage_center(metres))
		var clear := 1.0 - smoothstep(PASSAGE_RADIUS - 8.0, PASSAGE_RADIUS + 4.0, lateral)
		clear *= smoothstep(-85.0, 0.0, metres) * smoothstep(-85.0, 0.0, LENGTHS_M[size_index] - metres)
		clear *= smoothstep(0.4, 2.5, _opening_age)
		_dust.set_shader_parameter("passage_clear", clear)
		grit *= 1.0 - 0.88 * clear
	_mix_storm(front, wake, span, inside, gust)
	_cycle.storm_shadow = cover
	if wrath:
		_cycle.wrath_cover = span * smoothstep(-2200.0, 0.0, front) * smoothstep(-1100.0, 0.0, wake)
	_cycle.storm_dust = grit
	_cycle.storm_core = core_tint(front, wake) * inside
	_dust.set_shader_parameter("core_tint", _cycle.storm_core)
	# The outflow reaches the surface well ahead of the visible dust front.
	var influence := span * smoothstep(-720.0, 0.0, wake)
	var warning := smoothstep(-1500.0, -650.0, front) * influence
	var buildup := smoothstep(-800.0, -120.0, front) * influence
	var surge := smoothstep(-300.0, 0.0, front) * influence
	var burst := smoothstep(0.55, 0.94, gust)
	var yaw := (0.035 * warning + 0.15 * surge) * sin(_age * 1.83 + gust)
	_streams.storm_direction = global_basis.x.rotated(Vector3.UP, yaw)
	_streams.storm_alignment = warning
	_streams.storm_boost = warning * (2.0 + 6.0 * burst) + buildup * 10.0 + surge * (6.0 + 9.0 * gust)
	_streams.storm_surge = buildup * (0.48 + 0.12 * burst) + surge * (0.2 + 0.2 * gust)
	_dust.set_shader_parameter("immersion", inside / _intensity)
	_grains.visible = grit > 0.001
	if _grains.visible:
		_grains.global_position = eye
		_sand.set_shader_parameter("age", _age)
		_sand.set_shader_parameter("strength", grit)


func _setup_grace_audio() -> void:
	# The sanctuary bypasses the storm filter but still follows the SFX slider.
	_haven = _voice(preload("res://assets/audio/sandstorm/haven.wav"))
	_chime = _voice(preload("res://assets/audio/sandstorm/grace.wav"))
	_weather_bus = StringName("Wrath_%s" % get_instance_id())
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, _weather_bus)
	AudioServer.set_bus_send(index, &"SFX")
	_muffle = AudioEffectLowPassFilter.new()
	_muffle.cutoff_hz = 20000.0
	_muffle.resonance = 0.5
	AudioServer.add_bus_effect(index, _muffle)


func _mix_grace(delta: float) -> void:
	if _opening_age < 0.0:
		return
	var point := _board.global_position
	var sheltered := in_passage(point)
	if sheltered and not _was_sheltered and _age >= _next_chime:
		_chime.pitch_scale = 0.61
		_chime.volume_linear = 1.05 * _intensity
		_chime.play()
		_next_chime = _age + 7.5
	_was_sheltered = sheltered
	# Pull the roar away quickly on entry, then let it swell back outside.
	var target := 1.0 if sheltered else 0.0
	_shelter_mix = move_toward(_shelter_mix, target, delta / (0.38 if sheltered else 0.65))
	var calm := smoothstep(0.0, 1.0, _shelter_mix)
	_muffle.cutoff_hz = 20000.0 * pow(420.0 / 20000.0, calm)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(_weather_bus), -16.0 * calm)
	var p := to_local(point)
	var metres := FRONT_M - p.x
	var edge := absf(p.z - _passage_center(metres)) - PASSAGE_RADIUS
	var halo := (1.0 - smoothstep(0.0, 90.0, edge)) * smoothstep(-180.0, 0.0, metres)
	halo *= smoothstep(-110.0, 0.0, LENGTHS_M[size_index] - metres)
	_loop_gain(_haven, _intensity * (0.13 * halo + 0.52 * calm))


func _voice(stream: AudioStream) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.bus = _weather_bus
	voice.stream = stream
	add_child(voice)
	return voice


func _on_discharge(point: Vector3, distance: float) -> void:
	var near := 1.0 - smoothstep(32.0, 65.0, distance)
	var roll := 1.0 - smoothstep(60.0, 3800.0, distance)
	if near > 0.0:
		_report(preload("res://assets/audio/sandstorm/wrath_crack.wav"), point,
				0.62 * near, _sound_rng.randf_range(0.76, 1.08))
	if roll > 0.0:
		# Compress the delay at long range so thunder still reads with its flash.
		var delay := clampf(distance / 343.0, 0.075, 2.4)
		var pitch := _sound_rng.randf_range(0.68, 0.94) - 0.1 * (1.0 - roll)
		create_tween().tween_callback(_report.bind(
			preload("res://assets/audio/sandstorm/wrath_thunder.wav"), point,
			roll * (0.84 + 0.32 * near), pitch)).set_delay(delay)


func _report(clip: AudioStream, point: Vector3, gain: float, pitch: float) -> void:
	var voice := AudioStreamPlayer3D.new()
	voice.stream = clip
	voice.bus = _weather_bus
	voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	voice.panning_strength = 0.65
	voice.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	voice.pitch_scale = pitch
	voice.volume_db = linear_to_db(maxf(0.0001, gain * _intensity))
	voice.top_level = true
	add_child(voice)
	voice.global_position = point
	voice.finished.connect(voice.queue_free)
	voice.play()


func _mix_storm(front: float, wake: float, span: float, inside: float, gust: float) -> void:
	var approach := smoothstep(-1800.0, 0.0, front)
	var tail := smoothstep(-1100.0, 0.0, wake)
	var roar := span * approach * tail
	_rumble.pitch_scale = 0.78 + 0.14 * approach
	_loop_gain(_rumble, roar * (0.75 - 0.32 * inside))
	var wind := span * smoothstep(-450.0, 45.0, front) * smoothstep(-570.0, 0.0, wake)
	_gale.pitch_scale = 0.88 + 0.18 * gust
	var gale_gain := wind * 0.22 + inside * (0.43 + 0.32 * gust)
	if wrath:
		var pressure := span * tail * smoothstep(-2700.0, -80.0, front)
		_howl.pitch_scale = 0.72 + 0.17 * gust
		_loop_gain(_howl, pressure * (0.45 + 0.28 * gust) + 0.22 * inside)
		_impact.pitch_scale = 0.77
		gale_gain *= 0.74
	_loop_gain(_gale, gale_gain)
	# Only strike on the advancing face, never on the retreating edge.
	if not _struck and inside >= 0.5 and wake > 0.0:
		_struck = true
		if not _was_sheltered:
			_impact.play()


func _loop_gain(voice: AudioStreamPlayer, gain: float) -> void:
	voice.volume_linear = gain
	if gain > 0.001:
		if not voice.playing:
			voice.play()
	elif voice.playing:
		voice.stop()
