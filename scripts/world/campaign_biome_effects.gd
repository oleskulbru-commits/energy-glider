extends Node

## Local effects use the one campaign clock and camera, including on a return trip.
const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
const Biome := Campaign.Biome
const Shafts := preload("res://scripts/test/canyons_sun_shafts.gd")
const Indirect := preload("res://scripts/world/canyon_indirect.gd")
const EnemyLight := preload("res://scripts/world/terrain_enemy_light.gd")
const Skimmer := preload("res://scripts/test/salt_skimmer.gd")
const Mirror := preload("res://scripts/test/brine_sky.gd")
const Fronts := preload("res://scripts/test/salt_fronts.gd")
const Whirl := preload("res://scripts/test/salt_whirl.gd")

@onready var ground: Campaign = $"../TerrainManager"
@onready var board: GliderPlayer = $"../PlayerRig/Glider"
@onready var sun: DirectionalLight3D = $"../Sun"
@onready var clock: DayNightCycle = $"../DayNightCycle"
var _shafts: Shafts
var _enemy_light: EnemyLight
var _skimmer: Skimmer
var _fronts: Fronts
var _whirl: Whirl
var _region: Campaign.Ground
var _haze := Color.TRANSPARENT


func _ready() -> void:
	# Publish the rider's haze before the clock colours the fog, then terrain
	# can sample both in the same frame, including on a fast return trip.
	process_priority = clock.process_priority - 1
	set_process(false)
	if ground.stream_chunks:
		_setup.call_deferred()


func _setup() -> void:
	var rendered := DisplayServer.get_name() != "headless"
	# Dunes are built by the campaign itself, including all-Dunes routes.
	_enemy_light = EnemyLight.new(ground, clock)
	add_child(_enemy_light)
	_enemy_light.set_active(not ground.on_home_deck(board.global_position))
	for region in ground.regions:
		if not _fronts and region is Campaign.Salt:
			_fronts = Fronts.new()
			_fronts.name = "SaltFronts"
			_fronts.follow_course = true
			_whirl = Whirl.new()
			_whirl.name = "SaltWhirl"
			_whirl._terrain = region
			for effect in [_fronts, _whirl]:
				effect.process_mode = Node.PROCESS_MODE_DISABLED
				get_parent().add_child(effect)
				effect.hide()
		if not rendered:
			continue
		if region is Campaign.Canyons and not _shafts:
			_shafts = Shafts.new()
			_shafts._terrain = region
			get_parent().add_child(_shafts)
			_shafts.hide()
		elif region is Campaign.Salt:
			var towers: Array[UpgradeTower] = []
			for tower: UpgradeTower in $"../OutpostSpawner".get_children():
				if ground.region_at_x(tower.global_position.x) == region:
					towers.append(tower)
			var mirror := Mirror.new(region, board, towers, sun)
			mirror._eye.far = 2300.0
			add_child(mirror)
			if not _skimmer:
				_skimmer = Skimmer.new()
				_skimmer._terrain = region
				_skimmer.process_mode = Node.PROCESS_MODE_DISABLED
				get_parent().add_child(_skimmer)
	set_process(true)


## The skimmer already resolved contact, wetness, speed and walkway clearance.
func brine_spray_strength() -> float:
	if not _region is Campaign.Salt or not _skimmer or _skimmer._sprays.is_empty():
		return 0.0
	var spray := _skimmer._sprays[0]
	return spray.amount_ratio if spray.emitting else 0.0


## Read the openings already resolved by the canyon fog. No additional shadow rays.
func shaft_exposure(eye: Vector3) -> float:
	if not _region is Campaign.Canyons or not _shafts or not _shafts.material:
		return 0.0
	if not _shafts._env.volumetric_fog_enabled:
		return 0.0
	return Indirect.shaft_exposure(_shafts.material, eye)


static func _shadow_weight(biome: Biome) -> float:
	match biome:
		Biome.BADLANDS, Biome.CANYONS, Biome.FRACTURED_WASTELAND:
			return 1.0
	return 0.0


func _update_shadows(x: float, region: Campaign.Ground) -> void:
	# Share the wind and surface transition in either direction. A crossing
	# between two high-relief biomes keeps all four cascades stationary.
	var edge := ground.crossing_at(x)
	if edge:
		clock.terrain_shadows.set_weight(lerpf(_shadow_weight(edge.source),
				_shadow_weight(edge.target), edge.fraction(x)))
	else:
		clock.terrain_shadows.set_weight(_shadow_weight(region.world_stretch.biome) if region else 0.0)


func _process(_delta: float) -> void:
	var x := board.global_position.x
	var region := ground.region_at_x(x)
	_update_shadows(x, region)
	var active := not ground.on_home_deck(board.global_position)
	if _enemy_light and _enemy_light.is_physics_processing() != active:
		_enemy_light.set_active(active)
	if region != _region:
		if _fronts:
			if region is Campaign.Salt:
				_fronts.band = region.campaign_band
				_whirl._terrain = region
				_whirl.follow_course(board)
				_fronts.process_mode = Node.PROCESS_MODE_INHERIT
				_whirl.process_mode = Node.PROCESS_MODE_INHERIT
			else:
				for effect in [_fronts, _whirl]:
					effect.hide()
					effect.process_mode = Node.PROCESS_MODE_DISABLED
		if _shafts:
			_shafts.visible = region is Campaign.Canyons
			if _shafts.visible:
				_shafts._terrain = region
		if _skimmer:
			if _region is Campaign.Salt:
				_skimmer.leave_basin()
				_skimmer.process_mode = Node.PROCESS_MODE_DISABLED
			if region is Campaign.Salt:
				_skimmer._terrain = region
				_skimmer.process_mode = Node.PROCESS_MODE_INHERIT
		_region = region

	var haze := Color.TRANSPARENT
	if region is Campaign.Canyons:
		var weight := region.campaign_band.influence(x - region.position.x)
		haze = Color(region.HAZE_COLOR, weight * region.HORIZON_OPACITY)
	elif region is Campaign.Fractures:
		var weight := region.campaign_band.influence(x - region.position.x)
		haze = Color(Color("a67864"), 0.38 * weight)
	if haze != _haze:
		clock.set_horizon_haze(haze)
		clock.canyon_light.haze = haze if region is Campaign.Canyons else Color.TRANSPARENT
		_haze = haze
