extends Node

## Local effects use the one campaign clock and camera, including on a return trip.
const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
const Shafts := preload("res://scripts/test/canyons_sun_shafts.gd")
const Skimmer := preload("res://scripts/test/salt_skimmer.gd")
const Mirror := preload("res://scripts/test/brine_sky.gd")
const Fronts := preload("res://scripts/test/salt_fronts.gd")
const Whirl := preload("res://scripts/test/salt_whirl.gd")

@onready var ground: Campaign = $"../TerrainManager"
@onready var board: GliderPlayer = $"../PlayerRig/Glider"
@onready var sun: DirectionalLight3D = $"../Sun"
@onready var clock: DayNightCycle = $"../DayNightCycle"
var _shafts: Shafts
var _skimmer: Skimmer
var _fronts: Fronts
var _whirl: Whirl
var _region: Campaign.Ground
var _haze := Color.TRANSPARENT


func _ready() -> void:
	set_process(false)
	if ground.stream_chunks:
		_setup.call_deferred()


func _setup() -> void:
	var rendered := DisplayServer.get_name() != "headless"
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


func _process(_delta: float) -> void:
	var x := board.global_position.x
	var region := ground.region_at_x(x)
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
		_haze = haze
