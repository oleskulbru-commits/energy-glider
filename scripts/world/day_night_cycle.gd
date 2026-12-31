class_name DayNightCycle
extends Node

signal phase_elapsed(seconds: float, night: bool)
signal dawn
signal dusk
signal natural_dawn
signal skipped_to_dawn
signal time_changed(normalized: float)

const DesertHeat := preload("res://scripts/world/desert_heat.gd")

@export var sun_path: NodePath
@export var world_environment_path: NodePath
@export var heat_wind_path: NodePath
@export var day_phase_sec := 240.0
@export var night_phase_sec := 240.0
## When false, fog density/color stay at values set on the Environment resource (for editor tuning).
@export var animate_fog := true
## Seconds into the full day+night cycle when the scene loads (skips the darkest dawn).
@export var start_offset_sec := 20.0
## Peak sun elevation at solar noon (low southern arc, ~Norway latitude).
@export var sun_max_elevation_deg := 32.0

const TRANSITION_BLEND := 0.04
## Fraction of the night spent fading through blue hour at either end.
const TWILIGHT_FRACTION := 0.06
# Sky rays from the center travel one radius through night_volume.gdshader.
const NIGHT_SKY_TRANSMISSION := exp(-NightVolume.DENSITY * NightVolume.RADIUS_M)
const SUN_NIGHT_ELEVATION_DEG := -25.0

# Each half has its own clock so changes to day length preserve the lighting cues.
# 0 = sunrise, 1 = sunset, 2 = next sunrise. Colors are authored in sRGB.
enum { ZENITH, HORIZON, HAZE, CLOUD_SHADE, CLOUD_LIGHT, SUNLIGHT, ENERGY }
const SUNRISE := [Color("484a98"), Color("ffb5a3"), Color("ad8199"), Color("735984"), Color("ffab92"), Color("ff946e"), 0.15]
const MIDNIGHT := [Color("08102c"), Color("393862"), Color("202644"), Color("151932"), Color("49567e"), Color("91aeff"), 0.23]
const SKY_KEYS := [
	[0.00, SUNRISE],
	#       Zenith           Horizon          Haze             Cloud shade      Cloud light      Sunlight         Energy
	[0.07, [Color("454f9e"), Color("ffbfa1"), Color("cc8b8d"), Color("906784"), Color("ffb48a"), Color("ffa46f"), 1.35]],
	[0.14, [Color("285da4"), Color("ffdead"), Color("d5a790"), Color("877992"), Color("ffdb94"), Color("ffbf74"), 1.65]],
	[0.28, [Color("155ca6"), Color("cbe6fc"), Color("95a7bc"), Color("8199be"), Color("fff8e8"), Color("ffebcf"), 1.42]],
	[0.50, [Color("09589d"), Color("bde2ff"), Color("8d9eb3"), Color("7894b9"), Color("fffdfa"), Color("fff0d9"), 1.35]],
	[0.76, [Color("215ca5"), Color("e9e1d3"), Color("b5a8aa"), Color("8b91af"), Color("fff1cf"), Color("ffdbad"), 1.48]],
	[0.91, [Color("46498e"), Color("ffb564"), Color("da8865"), Color("88607f"), Color("ffbd65"), Color("ffa14d"), 1.85]],
	[1.00, [Color("372667"), Color("fa6263"), Color("a44663"), Color("582850"), Color("ff6841"), Color("ff5730"), 0.18]],
	[1.0 + TWILIGHT_FRACTION * 0.5, [Color("101e66"), Color("7376ce"), Color("454c8c"), Color("292955"), Color("af74a2"), Color("94a6ff"), 0.15]],
	[1.0 + TWILIGHT_FRACTION, MIDNIGHT],
	[2.0 - TWILIGHT_FRACTION, MIDNIGHT],
	[2.0 - TWILIGHT_FRACTION * 0.5, [Color("12296c"), Color("798ed9"), Color("4c598e"), Color("303467"), Color("a197cb"), Color("9dbaff"), 0.15]],
	[2.00, SUNRISE],
]

var time_normalized := 0.0

var _sun: DirectionalLight3D
var _environment: WorldEnvironment
var storm_shadow := 0.0
var storm_dust := 0.0
var storm_core := 0.0
var wrath_cover := 0.0
var _sky_material: Material
var _heat: DesertHeat
var _night_haze: NightVolume.Haze
var _wind_seconds := 0.0
var _was_night := false
var _base_day_phase_sec := -1.0
var _base_night_phase_sec := -1.0
var _day_stretch := 1.0
var _queued_daylight := 0.0


func extend_daylight(seconds: float) -> void:
	# Stretch only the remaining daylight. The sun and heat stay at their
	# current positions, even when several extensions arrive on the same day.
	var remaining := (get_day_fraction() - time_normalized) * get_full_cycle_sec()
	if remaining > 0.0:
		_day_stretch += seconds / remaining
	else:
		_queued_daylight += seconds


func reset_daylight_rewards() -> void:
	_day_stretch = 1.0
	_queued_daylight = 0.0


func _begin_daylight() -> void:
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	var percent: int = state.permanent_bonuses.get(KeepGoingRewards.ETERNAL_SUMMER, 0) if state != null else 0
	_day_stretch = 1.0 + percent / 100.0
	if _queued_daylight > 0.0:
		var saved := _queued_daylight
		_queued_daylight = 0.0
		extend_daylight(saved)


func _ready() -> void:
	add_to_group("day_night_cycle")
	_base_day_phase_sec = day_phase_sec
	_base_night_phase_sec = night_phase_sec
	time_normalized = _boot_time_normalized()
	_was_night = is_night()
	_ensure_visual_bindings()
	if not heat_wind_path.is_empty() and DisplayServer.get_name() != "headless":
		_heat = DesertHeat.new(get_node(heat_wind_path) as WindField)
		add_child(_heat)
	_apply_time_visuals()


func _process(delta: float) -> void:
	var cycle := get_full_cycle_sec()
	if cycle <= 0.0:
		return
	var prev := time_normalized
	_wind_seconds += delta
	# Split frames at the phase boundary so night always runs at normal speed.
	var day_end := get_day_fraction()
	while delta > 0.0:
		var start := time_normalized
		var night := start >= day_end
		var boundary := 1.0 if night else day_end
		var scale := cycle if night else cycle * _day_stretch
		var remaining := (boundary - start) * scale
		phase_elapsed.emit(minf(delta, remaining), night)
		if delta < remaining and start + delta / scale < boundary:
			time_normalized += delta / scale
			break
		delta = maxf(0.0, delta - remaining)
		time_normalized = 0.0 if boundary == 1.0 else boundary
		if time_normalized == 0.0:
			_begin_daylight()
		_emit_phase_transitions(start, time_normalized)
	_apply_time_visuals()
	if not is_equal_approx(prev, time_normalized):
		time_changed.emit(time_normalized)


func get_full_cycle_sec() -> float:
	return maxf(day_phase_sec, 0.0) + maxf(night_phase_sec, 0.0)


## Shorten day and night by `bonus` (e.g. 0.10 → 90% of authored lengths).
func apply_difficulty_bonus(bonus: float) -> void:
	if _base_day_phase_sec < 0.0:
		_base_day_phase_sec = day_phase_sec
	if _base_night_phase_sec < 0.0:
		_base_night_phase_sec = night_phase_sec
	var keep := clampf(1.0 - maxf(bonus, 0.0), 0.05, 1.0)
	day_phase_sec = maxf(_base_day_phase_sec * keep, 1.0)
	night_phase_sec = maxf(_base_night_phase_sec * keep, 1.0)


func get_day_fraction() -> float:
	var cycle := get_full_cycle_sec()
	if cycle <= 0.0:
		return 0.5
	return maxf(day_phase_sec, 0.0) / cycle


func skip_to_dawn() -> void:
	skipped_to_dawn.emit()
	_ensure_visual_bindings()
	time_normalized = _boot_time_normalized()
	_begin_daylight()
	_was_night = false
	# Always emit so night survival clears even if phase detection raced.
	dawn.emit()
	_apply_time_visuals()
	# Re-apply next idle in case another system overwrote lighting this frame.
	call_deferred("_apply_time_visuals")
	time_changed.emit(time_normalized)


func _boot_time_normalized() -> float:
	var cycle := get_full_cycle_sec()
	if cycle <= 0.0:
		return 0.0
	return clampf(start_offset_sec / cycle, 0.0, 1.0)


func _ensure_visual_bindings() -> void:
	if _sun == null and sun_path != NodePath():
		_sun = get_node_or_null(sun_path) as DirectionalLight3D
	if _environment == null and world_environment_path != NodePath():
		_environment = get_node_or_null(world_environment_path) as WorldEnvironment
	if (
		_sky_material == null
		and _environment != null
		and _environment.environment != null
		and _environment.environment.sky != null
	):
		_sky_material = _environment.environment.sky.sky_material


func get_heat_factor() -> float:
	if is_night():
		return 0.4
	# Noon sits at the midpoint of the day half.
	var noon := get_day_fraction() * 0.5
	var noon_dist := absf(time_normalized - noon)
	var daylight := 1.0 - clampf((noon_dist - 0.1) / 0.15, 0.0, 1.0)
	return lerpf(0.4, 1.0, daylight)


func is_night() -> bool:
	return time_normalized >= get_day_fraction()


static func night_starts_at_fraction(day_phase: float, night_phase: float) -> float:
	var cycle := maxf(day_phase, 0.0) + maxf(night_phase, 0.0)
	if cycle <= 0.0:
		return 0.5
	return maxf(day_phase, 0.0) / cycle


func _emit_phase_transitions(prev: float, next: float) -> void:
	var day_end := get_day_fraction()
	var crossed_dusk := prev < day_end and next >= day_end
	var wrapped_to_dawn := prev > next
	var crossed_dawn := wrapped_to_dawn or (prev >= day_end and next < day_end)
	if crossed_dusk:
		_was_night = true
		dusk.emit()
	elif crossed_dawn:
		_was_night = false
		dawn.emit()
		natural_dawn.emit()


func _apply_time_visuals() -> void:
	var day_end := get_day_fraction()
	var sun_dir := sun_position_for_time(time_normalized, day_end, sun_max_elevation_deg)
	var phase := time_normalized / maxf(day_end, 0.001)
	if is_night():
		phase = 1.0 + (time_normalized - day_end) / maxf(1.0 - day_end, 0.001)
	var i := 1
	while i < SKY_KEYS.size() - 1 and phase > SKY_KEYS[i][0]:
		i += 1
	var a: Array = SKY_KEYS[i - 1][1]
	var b: Array = SKY_KEYS[i][1]
	var weight := smoothstep(SKY_KEYS[i - 1][0], SKY_KEYS[i][0], phase)
	var clock_night := smoothstep(0.0, TWILIGHT_FRACTION, minf(phase - 1.0, 2.0 - phase))
	var visible_night := _volume_night_blend()
	var local_night := visible_night
	if is_night() and clock_night < 1.0:
		# The boss hides its spheres at dusk. Keep their interiors dark through
		# twilight so a player already inside one doesn't see a bright flash.
		local_night = _volume_night_blend(true)
	var darkness := maxf(local_night, clock_night)
	if _heat != null:
		_heat.update_heat(_wind_seconds, phase, get_heat_factor(), darkness)
	var haze_opacity := darkness - visible_night
	_update_night_haze(haze_opacity)
	var sunlight := _sky_color(a, b, weight, SUNLIGHT, local_night)
	if _sun != null:
		var light_dir := Vector3(sun_dir.x, absf(sun_dir.y), sun_dir.z)
		if clock_night > 0.0:
			# Keep the cool fill above the dune crests even just after sunset.
			var elevation := lerpf(asin(light_dir.y), deg_to_rad(-SUN_NIGHT_ELEVATION_DEG), clock_night)
			light_dir = _sun_pos_from_angles(atan2(light_dir.x, light_dir.z), elevation)
		_sun.basis = Basis.looking_at(-light_dir, Vector3.UP)
		_sun.light_energy = lerpf(lerpf(a[ENERGY], b[ENERGY], weight), MIDNIGHT[ENERGY], local_night)
		_sun.light_color = sunlight
		_sun.light_energy *= 1.0 - 0.76 * storm_shadow
		_sun.light_energy *= 1.0 - 0.6 * wrath_cover
		_sun.light_color = sunlight.lerp(Color("ffdfbf"), storm_shadow)

	var top := _sky_color(a, b, weight, ZENITH, local_night)
	var horizon := _sky_color(a, b, weight, HORIZON, local_night)
	if _sky_material is ShaderMaterial:
		var sky := _sky_material as ShaderMaterial
		sky.set_shader_parameter("zenith_color", top)
		sky.set_shader_parameter("horizon_color", horizon)
		sky.set_shader_parameter("cloud_shade", _sky_color(a, b, weight, CLOUD_SHADE, local_night))
		sky.set_shader_parameter("cloud_light", _sky_color(a, b, weight, CLOUD_LIGHT, local_night))
		sky.set_shader_parameter("sun_color", sunlight)
		sky.set_shader_parameter("sun_direction", sun_dir)
		sky.set_shader_parameter("local_night", darkness)
		# Cancel only the clock haze on starlight, including its twilight fade.
		var star_gain := 1.0
		if _night_haze != null and _night_haze.visible:
			star_gain = 1.0 / lerpf(1.0, NIGHT_SKY_TRANSMISSION, minf(clock_night, haze_opacity))
		sky.set_shader_parameter("star_gain", star_gain)
		sky.set_shader_parameter("wind_seconds", _wind_seconds)
	elif _sky_material is ProceduralSkyMaterial:
		_sky_material.sky_top_color = top
		_sky_material.sky_horizon_color = horizon

	if _environment != null and _environment.environment != null and animate_fog:
		_environment.environment.fog_light_color = _sky_color(a, b, weight, HAZE, local_night)
		var daylight := smoothstep(-0.2, 0.12, sun_dir.y) * (1.0 - darkness)
		_environment.environment.fog_density = lerpf(0.0022, 0.00085, daylight)
		var env := _environment.environment
		env.fog_light_color = env.fog_light_color.lerp(Color("c59565") * lerpf(0.36, 1.0, daylight), smoothstep(0.0, 0.78, storm_dust))
		env.fog_density += 0.035 * storm_dust * storm_dust
		env.fog_light_color = env.fog_light_color.lerp(Color("946c49") * lerpf(0.36, 1.0, daylight), wrath_cover)
		env.fog_density += 0.016 * storm_dust * wrath_cover
		env.fog_light_color *= Color.WHITE.lerp(Color(0.92, 0.65, 0.46), storm_core)
		env.fog_sky_affect = smoothstep(0.0, 0.72, storm_dust)
		env.ambient_light_energy = 1.0 - 0.63 * storm_shadow
		env.ambient_light_energy *= 1.0 - 0.38 * wrath_cover


func _update_night_haze(opacity: float) -> void:
	# At the center of the Sun Eater's sphere every direction has the same depth.
	var camera := get_viewport().get_camera_3d() if opacity > 0.0 and _environment != null else null
	if camera == null:
		if _night_haze != null:
			_night_haze.hide()
		return
	if _night_haze == null:
		_night_haze = NightVolume.Haze.new()
		_night_haze.name = "NightHaze"
		add_child(_night_haze)
	_night_haze.global_position = camera.global_position
	_night_haze.set_opacity(opacity)


func _sky_color(a: Array, b: Array, weight: float, channel: int, local_night: float) -> Color:
	var start: Color = a[channel]
	var color := start.lerp(b[channel], weight).lerp(MIDNIGHT[channel], local_night)
	return color * Color.WHITE.lerp(Color(0.44, 0.48, 0.56), wrath_cover)


func _daylight_blend() -> float:
	var day_end := get_day_fraction()
	var blend := TRANSITION_BLEND
	if time_normalized < blend:
		return lerpf(0.0, 1.0, time_normalized / maxf(blend, 0.001))
	if time_normalized < day_end - blend:
		return 1.0
	if time_normalized < day_end:
		return lerpf(1.0, 0.0, (time_normalized - (day_end - blend)) / maxf(blend, 0.001))
	return 0.0


func get_daylight_blend() -> float:
	return _daylight_blend()


## Clock night plus local night volumes (headlights / sun dim). Does not change `is_night()`.
func get_night_blend() -> float:
	return 1.0 - _visual_daylight_blend()


func _visual_daylight_blend() -> float:
	return _daylight_blend() * (1.0 - _volume_night_blend())


func _volume_night_blend(include_hidden := false) -> float:
	var tree := get_tree()
	if tree == null:
		return 0.0
	var peak := 0.0
	for node in tree.get_nodes_in_group("night_volume"):
		if node.is_queued_for_deletion():
			continue
		if include_hidden and node is NightVolume:
			peak = maxf(peak, node.camera_night_blend(true))
		elif node.has_method("camera_night_blend"):
			peak = maxf(peak, float(node.call("camera_night_blend")))
	return clampf(peak, 0.0, 1.0)


## Direction from ground toward the sun in the sky (unit vector).
static func sun_position_for_time(
	time_normalized: float,
	day_fraction: float,
	max_elevation_deg: float
) -> Vector3:
	if time_normalized >= day_fraction:
		var night_t := (time_normalized - day_fraction) / maxf(1.0 - day_fraction, 0.001)
		return _sun_pos_from_angles(
			lerpf(-PI * 0.5, -PI * 1.5, night_t),
			sin(night_t * PI) * deg_to_rad(SUN_NIGHT_ELEVATION_DEG)
		)
	var day_t := time_normalized / maxf(day_fraction, 0.001)
	var azimuth := lerpf(PI * 0.5, -PI * 0.5, day_t)
	var elevation := sin(day_t * PI) * deg_to_rad(max_elevation_deg)
	return _sun_pos_from_angles(azimuth, elevation)


static func sun_basis_for_time(
	time_normalized: float,
	day_fraction: float,
	max_elevation_deg: float
) -> Basis:
	var sun_pos := sun_position_for_time(time_normalized, day_fraction, max_elevation_deg)
	return Basis.looking_at(-sun_pos, Vector3.UP)


static func _sun_pos_from_angles(azimuth: float, elevation: float) -> Vector3:
	return Vector3(
		cos(elevation) * sin(azimuth),
		sin(elevation),
		cos(elevation) * cos(azimuth)
	).normalized()
