extends Node

## A single pre-HUD pass for the campaign camera. No collision or terrain probes.
const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
const BiomeEffects := preload("res://scripts/world/campaign_biome_effects.gd")
const Biome := Campaign.Biome
const Sand := preload("res://scripts/player/glider_sand.gd")
const LensMaterial := preload("res://scripts/rendering/lens_material.gd")
const SAMPLE_SEC := 0.125
const PICKUP_SEC := 0.78
const FLASH_SEC := 0.44
const GALLERY_HEIGHT := 49.9
const GALLERY_RADIUS := 9.0
const MAST_HEIGHT := 99.8
const TOWER_RANGE := 580.0
# Fine gold, iron grit, dry salt, dark ash. Blend across the same boundaries as the terrain.
const DEPOSITS: Dictionary[int, Vector4] = {
	Biome.DUNES: Vector4(1, 0, 0, 0),
	Biome.BADLANDS: Vector4(0.22, 1.05, 0, 0),
	Biome.CANYONS: Vector4(0.56, 0.48, 0, 0),
	Biome.SALT_FLATS: Vector4(0.06, 0, 0.76, 0),
	Biome.FRACTURED_WASTELAND: Vector4(0.06, 0, 0, 0.95),
}

@onready var _rig: PlayerRig = $"../GameWorld/PlayerRig"
@onready var _board := _rig.get_glider()
@onready var _upgrades: RunUpgradeState = $"../GameWorld/RunUpgradeState"
@onready var _ground: Campaign = $"../GameWorld/TerrainManager"
@onready var _effects: BiomeEffects = $"../GameWorld/BiomeEffects"
@onready var _clock: DayNightCycle = $"../GameWorld/DayNightCycle"
@onready var _sun: DirectionalLight3D = $"../GameWorld/Sun"
@onready var _wind: WindField = $"../GameWorld/WindField"
@onready var _towers: Node3D = $"../GameWorld/OutpostSpawner"
@onready var _headlights: GliderHeadlights = _board.get_node("Visual/GliderSkin/Model/GliderRoot/GliderBoard/Glider_Headlights")
@onready var _pool := ($"../GameWorld/DebrisBudget" as DebrisBudget).explosion_lights

var _material := LensMaterial.new()
var _tower: UpgradeTower
var _travel := 0.0
var _impact := 0.0
var _pickup := 0.0
var _pickup_origin := Vector3.ZERO
var _flash := 0.0
var _flash_power := 0.0
var _flash_point := Vector3.ZERO
var _flash_color := Color.WHITE
var _soot := 0.0
var _wet := 0.0
var _shaft := 0.0
var _shaft_target := 0.0
var _film := Vector4.ZERO
var _local := DEPOSITS[Biome.DUNES]
var _elapsed := SAMPLE_SEC


func _ready() -> void:
	_board.landed.connect(_landed)
	($"../GameWorld/EonDirector" as EonDirector).eon_collected.connect(_collected)
	($"../GameWorld/UpgradeTowerMenu" as UpgradeTowerMenu).visit_confirmed.connect(_visit)


func configure() -> ShaderMaterial:
	_material.configure()
	set_process(_material.enabled)
	if not _material.enabled:
		if _pool.ignited.is_connected(_explosion):
			_pool.ignited.disconnect(_explosion)
		_pickup = 0.0
		_flash = 0.0
		_impact = 0.0
		_travel = 0.0
		return null
	if not _pool.ignited.is_connected(_explosion):
		_pool.ignited.connect(_explosion)
	return _material


func _visit(_upgrades: Array[StringName], bonus: bool, rested: bool) -> void:
	# A retry and a natural dawn can also reset the clock, but neither cleans the lens.
	if rested and not bonus:
		_film = Vector4.ZERO
		_wet = 0.0
		_soot = 0.0


func _landed(approach_speed: float) -> void:
	if not is_processing() or not _board.is_piloted() or _board.is_run_ended():
		return
	var hit := smoothstep(3.0, 13.0, approach_speed)
	_impact = maxf(_impact, hit)
	_deposit(hit * 0.073)


func _collected() -> void:
	if is_processing():
		# The pickup has already handed its heart to the transfer on the board.
		var heart := _board.get_node_or_null("EonTransfer/Body") as Node3D
		_pickup_origin = heart.global_position if heart else _board.global_position + Vector3.UP
		_pickup = PICKUP_SEC


func _explosion(point: Vector3, color: Color, energy: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var distance := point.distance_to(camera.global_position)
	var power := smoothstep(0.0, 18.0, energy) * (1.0 - smoothstep(5.0, 58.0, distance))
	# A chain reaction gets one dominant impulse, never a stack of full-screen flashes.
	if power <= _flash_power * _flash / FLASH_SEC or not camera.is_position_in_frustum(point):
		return
	_flash = FLASH_SEC
	_flash_point = point
	_flash_power = power
	_flash_color = color
	_soot = maxf(_soot, power * (1.0 - smoothstep(6.0, 29.0, distance)))


func _deposit(dose: float) -> void:
	# New material gradually covers old deposits. Keep a trace of earlier biomes.
	_film = _film.lerp(_local, clampf(dose, 0.0, 1.0))


func _deposits_at(x: float) -> Vector4:
	var edge := _ground.crossing_at(x)
	if edge:
		return DEPOSITS[edge.source].lerp(DEPOSITS[edge.target], edge.fraction(x))
	var region := _ground.region_at_x(x)
	return DEPOSITS[region.world_stretch.biome if region else Biome.DUNES]


func _sample_route(dt: float, camera: Camera3D, wind: Vector3) -> void:
	_local = _deposits_at(_board.global_position.x)
	var wet := _effects.brine_spray_strength()
	if _board.is_piloted() and not _board.is_run_ended() and not _board.freeze:
		var rate := Sand.exposure_rate(_board.velocity, wind, _board.get_smoothed_clearance())
		_deposit(dt * (rate / 145.0 + wet * 0.065))
		_wet = minf(1.0, _wet + dt * wet * 1.6)
	_shaft_target = _effects.shaft_exposure(camera.global_position)
	# Only look for a light gallery at night. Reproject the chosen tower every frame.
	_tower = null
	if not _clock.is_night():
		return
	var best := TOWER_RANGE * TOWER_RANGE
	for tower: UpgradeTower in _towers.get_children():
		var point := tower.global_position + Vector3.UP * GALLERY_HEIGHT
		var d := point.distance_squared_to(camera.global_position)
		if d < best and tower.is_visible_in_tree() and (camera.is_position_in_frustum(point)
				or camera.is_position_in_frustum(tower.global_position + Vector3.UP * MAST_HEIGHT)):
			_tower = tower
			best = d


func _light_sources(camera: Camera3D, night: float) -> void:
	var key := Vector4.ZERO
	var marker := Vector4.ZERO
	if not _clock.is_night():
		key = LensMaterial.sunlight(camera, _sun.global_basis.z, 1.0 - night)
	elif is_instance_valid(_tower):
		var focal := 0.5 / tan(deg_to_rad(camera.fov * 0.5))
		var point := _tower.global_position
		# From ground level the center of the tower projects onto the dark underside of the gallery.
		var front := (camera.global_position - point).slide(Vector3.UP).normalized()
		var windows := point + Vector3.UP * GALLERY_HEIGHT + front * GALLERY_RADIUS
		var distance := windows.distance_to(camera.global_position)
		var power := 1.0 - smoothstep(48.0, TOWER_RANGE, distance)
		key = LensMaterial.project(camera, windows, power * 0.51, focal * 1.25 / maxf(distance, 50.0))
		marker = LensMaterial.project(camera, point + Vector3.UP * MAST_HEIGHT, power * 0.62, 0.0)
	_material.set_shader_parameter(&"key_light", key)
	_material.set_shader_parameter(&"marker", marker)
	var burst := Vector4.ZERO
	if _pickup > 0.0:
		var age := PICKUP_SEC - _pickup
		var t := age / PICKUP_SEC
		var flight := smoothstep(0.0, EonPickup.Transfer.FLIGHT, age)
		var center := _pickup_origin.lerp(_board.global_position + Vector3.UP, flight)
		burst = LensMaterial.project(camera, center, 1.0 - smoothstep(0.06, 1.0, t), t)
	elif _flash > 0.0:
		var t := 1.0 - _flash / FLASH_SEC
		burst = LensMaterial.project(camera, _flash_point, _flash_power * (1.0 - t) * (1.0 - t), t)
	_material.set_shader_parameter(&"burst", burst)
	_material.set_shader_parameter(&"burst_color", Color("fff0bb") if _pickup > 0.0 else _flash_color)
	_material.set_shader_parameter(&"pickup", _pickup > 0.0)


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var wind := _wind.get_wind_at(_board.global_position)
	_elapsed += delta
	if _elapsed >= SAMPLE_SEC:
		_sample_route(minf(_elapsed, 0.25), camera, wind)
		_elapsed = 0.0
	var peak := maxf(_headlights.emission_energy, GliderHeadlights.MIN_EMISSION_ENERGY)
	var night := clampf(_headlights.get_emission_energy() / peak, 0.0, 1.0)
	_light_sources(camera, night)
	var aiming := _rig.is_weapon_aiming()
	var speed := _board.get_horizontal_speed() / GliderPhysics.cruise_speed_for(_upgrades.glider_speed_bonus)
	var cruise := smoothstep(0.25, 1.12, speed)
	var boost := 1.0 if _board.is_boost_active() else 0.0
	_travel = lerpf(_travel, cruise * (0.19 + 0.81 * boost), 1.0 - exp(-delta * 8.0))
	var motion := 1.0 if _material.allow_motion and not aiming else 0.0
	var split := smoothstep(1.12, 1.35, speed)
	_material.set_shader_parameter(&"motion", Vector4(_travel, split, _impact, motion))
	_material.set_shader_parameter(&"aiming", aiming)
	_material.set_shader_parameter(&"film", _film)
	_shaft = lerpf(_shaft, _shaft_target, 1.0 - exp(-delta * 15.0))
	_material.set_shader_parameter(&"conditions", Vector3(_local.y, _local.w, _shaft))
	_material.set_shader_parameter(&"atmosphere", Vector4(night, _wet, _soot, 1.0 if _clock.is_night() else 0.0))
	_material.advance_wind(delta, camera, wind)
	_impact = maxf(0.0, _impact - delta * 4.8)
	_wet = maxf(0.0, _wet - delta * 0.13)
	_soot = maxf(0.0, _soot - delta * 0.16)
	_pickup = maxf(0.0, _pickup - delta)
	_flash = maxf(0.0, _flash - delta)
