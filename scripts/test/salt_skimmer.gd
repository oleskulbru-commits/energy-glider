extends Node3D

## Keep the stock glider handling and thruster
## mix, and add contact sounds and spray only over the old lake bed.
const Basin := preload("res://scripts/test/salt_flats_terrain.gd")
const Board := preload("res://scripts/test/salt_flats_glider.gd")
const Wake := preload("res://scripts/test/salt_wake.gd")
const CRUNCH := preload("res://assets/audio/hoverboard/loops/salt_crust.wav")
const HISS := preload("res://assets/audio/hoverboard/loops/brine_spray.wav")
@onready var _board: Board = $"../PlayerRig/Glider"
var _terrain: Basin
@onready var _wind: WindField = $"../WindField"
@onready var _cycle: DayNightCycle = $"../DayNightCycle"
@onready var emitters: Array[GeometryInstance3D] = [
	_board.get_node("HoverDust/Stream"), _board.get_node("HoverDust/Wake"),
	_board.get_node("ImpactDust"), _board.get_node("LandingSandWave"),
	$"../WindStreaks/AirborneSand", $"../WindStreaks/AirborneSand/DistantSand", $"../WindStreaks/AirborneSand/WindDust",
]
var _brine_drift := Vector2.ZERO
var _last_salt := -1.0
@onready var _dust: HoverDust = _board.get_node("HoverDust")
@onready var _powder: ParticleProcessMaterial = _dust.get_node("Stream").process_material
@onready var _fines: ParticleProcessMaterial = _dust.get_node("Wake").process_material
@onready var _crust := _voice("Crust", CRUNCH)
@onready var _hiss := _voice("Spray", HISS)
var _sprays: Array[GPUParticles3D] = []
var _chips := GPUParticles3D.new()
var _track: Wake
var _last_dry := -1.0
var _last_wet := -1.0


func _ready() -> void:
	if not _terrain:
		_terrain = $"../TerrainManager"
	var sand := _terrain.sand_material as StandardMaterial3D
	_track = Wake.new(sand.albedo_texture.get_width() * sand.uv1_scale.x)
	add_child(_track)
	for sign_x in [-1.0, 1.0]:
		var spray := GPUParticles3D.new()
		SandParticleVfx.configure_glider_wake(spray)
		spray.name = "PortMist" if sign_x < 0 else "StarboardMist"
		spray.amount = 58
		spray.lifetime = 0.43
		spray.set_instance_shader_parameter(&"salt_fraction", 1.0)
		spray.set_instance_shader_parameter(&"density_scale", 2.05)
		var proc := spray.process_material as ParticleProcessMaterial
		proc.direction = Vector3(sign_x, 0.34, 0.24)
		proc.spread = 16.0
		proc.initial_velocity_min = 3.6
		proc.initial_velocity_max = 7.6
		proc.gravity = Vector3(0, -7.0, 0)
		proc.scale_min = 0.55
		proc.scale_max = 1.26
		_sprays.append(spray)
		add_child(spray)
	_setup_chips()


func _setup_chips() -> void:
	_chips.name = "SaltChips"
	_chips.emitting = false
	_chips.local_coords = false
	_chips.amount = 54
	_chips.fixed_fps = 60
	_chips.lifetime = 0.54
	_chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chips.visibility_aabb = AABB(Vector3(-28, -2, -28), Vector3(56, 6, 56))
	var flake := PrismMesh.new()
	flake.size = Vector3(0.102, 0.042, 0.074)
	var salt := StandardMaterial3D.new()
	salt.albedo_color = Color("e5d9c6")
	salt.roughness = 0.89
	flake.material = salt
	_chips.draw_pass_1 = flake
	var proc := ParticleProcessMaterial.new()
	proc.direction = Vector3(1.0, 0.52, 0.0)
	proc.spread = 23.0
	proc.initial_velocity_min = 2.4
	proc.initial_velocity_max = 6.7
	proc.gravity = Vector3(0, -13.0, 0)
	proc.scale_min = 0.46
	proc.scale_max = 1.32
	proc.angle_max = 360.0
	proc.angular_velocity_min = -780.0
	proc.angular_velocity_max = 930.0
	proc.particle_flag_rotate_y = true
	_chips.process_material = proc
	add_child(_chips)


func _voice(label: String, loop: AudioStreamWAV) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = label
	player.bus = &"Hoverboard"
	player.stream = loop
	player.volume_db = -80.0
	add_child(player)
	return player


func _mix(player: AudioStreamPlayer, gain: float, pitch: float, delta: float) -> void:
	if not player.playing:
		if gain <= 0.001:
			return
		player.play()
	var weight := 1.0 - exp(-17.0 * delta)
	player.volume_linear = lerpf(player.volume_linear, gain, weight)
	player.pitch_scale = lerpf(player.pitch_scale, pitch, weight)
	if gain <= 0.001 and player.volume_linear < 0.001:
		player.stop()
		player.volume_db = -80.0


func reset() -> void:
	_track.clear()
	for emitter in _sprays + [_chips]:
		emitter.restart()
		emitter.emitting = false
	for voice in [_crust, _hiss]:
		voice.stop()
		voice.volume_db = -80.0


func _set_powder(dry: float, wet: float) -> void:
	# The existing world-space particles retain the launch conditions from
	# their side of the shoreline. Only change the local process materials.
	if absf(dry - _last_dry) < 0.005 and absf(wet - _last_wet) < 0.005:
		return
	_last_dry = dry
	_last_wet = wet
	_dust.surface_density = (1.0 - 0.21 * dry) * (1.0 - 0.95 * wet)
	_powder.scale_max = lerpf(0.44, 0.34, dry)
	_powder.gravity = Vector3.DOWN * (1.2 + 3.7 * dry)
	_fines.initial_velocity_min = 0.85 - 0.42 * dry
	_fines.initial_velocity_max = 1.65 - 0.79 * dry
	_fines.color = Color(1.0, 1.0, 1.0, 1.0 - 0.92 * wet - 0.15 * dry)


func leave_basin() -> void:
	reset()
	_set_powder(0.0, 0.0)
	_last_salt = 0.0
	for emitter in emitters:
		emitter.set_instance_shader_parameter(&"salt_fraction", 0.0)
	if _cycle._heat:
		_cycle._heat.set_instance_shader_parameter(&"shimmer_scale", 1.0)
	_terrain._surface.set_shader_parameter(&"board", Vector4.ZERO)


func _process(delta: float) -> void:
	if _board.freeze:
		return
	# Both courses freeze the sun for comparisons. Keep the weather moving.
	if not _terrain.campaign_band:
		_cycle._wind_seconds += delta
		_cycle._apply_time_visuals()
	_brine_drift += _wind.get_wind_direction() * _wind.wind_strength * 0.054 * delta
	var gust := smoothstep(0.0, 9.0, _wind.wind_strength)
	_terrain._surface.set_shader_parameter(&"brine_wind", Vector3(_brine_drift.x, _brine_drift.y, gust))
	var point := _board.global_position - _terrain.global_position
	if _cycle._heat != null:
		_cycle._heat.set_instance_shader_parameter(&"shimmer_scale", 1.0 + 0.36 * _terrain.region_at(point))
	var fraction := _terrain.powder_at(point)
	if absf(fraction - _last_salt) >= 0.005:
		_last_salt = fraction
		for emitter in emitters:
			emitter.set_instance_shader_parameter(&"salt_fraction", fraction)


func _physics_process(delta: float) -> void:
	var p := _board.global_position
	var local := p - _terrain.global_position
	var salt := _terrain.powder_at(local)
	var surface := _terrain.surface_at(local)
	var wet := smoothstep(0.32, 0.68, surface.x) * salt
	var dry := salt - wet
	_set_powder(dry, wet)
	var contact := _board.is_grounded() and _board.is_piloted() and not _board.freeze and not _board.is_run_ended()
	if _board.over_walkway():
		contact = false
		_dust._stop_emission()
	var speed := _board.get_horizontal_speed()
	var low := 1.0 - smoothstep(GliderPhysics.GLIDE_ENTER_HEIGHT, GliderPhysics.HOVER_ZONE, _board.get_clearance())
	var skim := smoothstep(1.5, 24.0, speed) * low if contact else 0.0
	var turn := _board.get_yaw_velocity()
	var carve := smoothstep(0.32, 0.74, absf(turn))
	var brittle := smoothstep(0.04, 0.21, absf(surface.y - 0.5))
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	var spray := skim * wet * (0.5 if reduced else 1.0)
	var chip := skim * carve * brittle * dry if not reduced else 0.0
	var heading := MathUtil.yaw_forward(_board.get_yaw())
	var side := heading.cross(Vector3.UP)
	var point := _dust.global_position
	var hull := heading * low if contact else Vector3.ZERO
	_terrain._surface.set_shader_parameter(&"board", Vector4(p.x, p.z, hull.x, hull.z))
	for i in _sprays.size():
		var mist := _sprays[i]
		mist.emitting = spray > 0.03
		if mist.emitting:
			mist.global_transform = Transform3D(Basis(side, Vector3.UP, -heading),
				point + side * (-0.31 if i == 0 else 0.31) - heading * 0.5)
			mist.amount_ratio = spray
	_chips.emitting = chip > 0.045
	if _chips.emitting:
		var outward := side * signf(turn)
		_chips.global_transform = Transform3D(Basis(outward, Vector3.UP, outward.cross(Vector3.UP)),
			point + outward * 0.44)
		_chips.amount_ratio = chip
	var boost := _board.is_boost_active()
	var mark := dry * skim if boost else 0.0
	_track.update_track(delta, point - Vector3.UP * HoverDust.GROUND_OFFSET, spray, mark)
	var pitch := 0.76 + 0.38 * minf(speed / 31.0, 1.15)
	_mix(_crust, dry * skim * (0.042 + 0.05 * brittle + 0.069 * carve), pitch, delta)
	_mix(_hiss, wet * skim * (0.18 if boost else 0.13), pitch, delta)

