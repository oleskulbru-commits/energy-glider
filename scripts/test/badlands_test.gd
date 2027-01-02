extends Node3D

## Three-tower fixture used by the terrain regression suites.
const HUD := preload("res://scripts/ui/flight_hud_style.gd")
const CourseTerrain := preload("res://scripts/test/badlands_terrain.gd")
const CliffGlider := preload("res://scripts/test/badlands_glider.gd")
const Heights := preload("res://scripts/test/badlands_height.gd")
const PLATEAU_KEYS := [KEY_7, KEY_8, KEY_9, KEY_0]
const CLIMBS := [
	Heights.LEFT_LIP + Vector3.RIGHT * (Heights.LEFT_CLIMB + 52.0),
	Heights.RIGHT_LIP + Vector3.RIGHT * (Heights.RIGHT_CLIMB + 52.0),
]

## Recreate the course with fresh terrain when a test switches seeds.
var rebuild: Callable
var _last_blend := -1.0

@onready var terrain: CourseTerrain = $TerrainManager
@onready var rig: PlayerRig = $PlayerRig
@onready var glider: GliderPlayer = $PlayerRig/Glider
@onready var towers: Array[UpgradeTower] = [$DuneTower, $BasinTower, $ReturnTower]
@onready var info: PanelContainer = $HUD/Info
@onready var title: Label = $HUD/Info/Rows/Title
@onready var loading: ColorRect = $HUD/Loading
@onready var environment: Environment = $WorldEnvironment.environment
@onready var clear_haze := environment.fog_light_color
@onready var sky: ShaderMaterial = environment.sky.sky_material
@onready var clear_horizon: Color = sky.get_shader_parameter("horizon_color")
@onready var clear_zenith: Color = sky.get_shader_parameter("zenith_color")
@onready var clear_clouds: Color = sky.get_shader_parameter("cloud_light")
@onready var clear_shade: Color = sky.get_shader_parameter("cloud_shade")


func _ready() -> void:
	# Hold the same sun angle on every approach, including after a restart.
	$DayNightCycle.set_process(false)
	if glider is CliffGlider:
		if terrain.extra_plateaus:
			$HUD/Info/Rows/Hint.text = "1–3  Towers    4/5  Ridges    6  Arch    7/8/9/0  Plateaus\nSpace  Jump    C  View    R  Restart    H  Hide"
		# Lift the sightline over the near rim so the next shelf is visible.
		var camera := rig.get_follow_camera()
		camera.distance_presets = [4.5, 6.0, 9.0, 20.0]
		camera.max_zoom_distance = 20.0
		camera.zoom_wheel_step = 1.0
		camera.default_pitch_deg = 21.0
		camera.reset_follow_state()
		camera.cycle_distance_preset()
	glider.freeze = true
	glider.set_process_unhandled_input(false) # Disable the campaign's K kill shortcut.
	info.add_theme_stylebox_override("panel", HUD.plate(HUD.GOLD))
	HUD.lettering(title, 22, HUD.GOLD)
	HUD.lettering($HUD/Info/Rows/Hint, 17, HUD.WHITE)
	HUD.lettering($HUD/Loading/Label, 28, HUD.GOLD)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.is_echo():
		return
	match event.keycode:
		KEY_H:
			info.visible = not info.visible
		KEY_R:
			_jump_to(rig.get_spawn_position())
		KEY_1, KEY_2, KEY_3:
			var tower := towers[event.keycode - KEY_1]
			_jump_to(Vector3(tower.position.x + 220.0, 0.0, 0.0))
		KEY_4, KEY_5:
			if not glider is CliffGlider:
				return
			_jump_to(terrain.route_position(CLIMBS[event.keycode - KEY_4]))
		KEY_6:
			if not glider is CliffGlider:
				return
			_jump_to(terrain.route_position(CourseTerrain.Scatter.ARCH_RUN))
		_:
			var index := PLATEAU_KEYS.find(event.keycode)
			if index < 0 or not terrain.extra_plateaus or not glider is CliffGlider:
				return
			_jump_to(terrain.route_position(Heights.plateaus[index].approach()))
	get_viewport().set_input_as_handled()


func _jump_to(point: Vector3) -> void:
	_jump_facing(point, PlayerRig.SPAWN_YAW_WEST)


func _jump_facing(point: Vector3, yaw: float) -> void:
	loading.show()
	glider.freeze = true
	terrain.ensure_loaded_at(point)
	glider.teleport_to(point, yaw)
	glider.reset_for_respawn()
	rig.get_follow_camera().reset_follow_state()
	rig.get_follow_camera().snap_follow_yaw(yaw)
	rig.snap_camera_now()


func _process(_delta: float) -> void:
	if loading.visible:
		if not terrain.course_ready():
			return
		for tower in towers:
			tower.snap_to_terrain()
		rig.snap_camera_now()
		glider.freeze = false
		loading.hide()
	var point := glider.global_position
	var blend: float = terrain.region_at(point)
	if absf(_last_blend - blend) > 0.001:
		_last_blend = blend
		environment.fog_light_color = clear_haze.lerp(Color("c79c7a"), blend)
		environment.fog_density = lerpf(0.00085, 0.00128, blend)
		sky.set_shader_parameter("horizon_color", clear_horizon.lerp(Color("f4c89d"), blend))
		sky.set_shader_parameter("zenith_color", clear_zenith.lerp(Color("696a75"), blend))
		sky.set_shader_parameter("cloud_shade", clear_shade.lerp(Color("b7a08d"), blend))
		sky.set_shader_parameter("cloud_light", clear_clouds.lerp(Color("dfc2a9"), blend))
	var region := "DUNES"
	if blend > 0.93:
		region = "BADLANDS"
	elif blend > 0.07:
		region = "FOOTHILLS"
	var target := "Route complete"
	for tower in towers:
		var west := point.x - tower.position.x
		if west >= 0.0:
			target = "Tower %d    %d m" % [tower.tower_index, ceili(west)]
			break
	title.text = "%s    /    %s    /    %d m/s" % [region, target, roundi(glider.get_horizontal_speed())]
