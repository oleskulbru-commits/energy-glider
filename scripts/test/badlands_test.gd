extends Node3D

## F6 only. No campaign director, shops, unlocks or enemies.
const HUD := preload("res://scripts/ui/flight_hud_style.gd")
const CourseTerrain := preload("res://scripts/test/badlands_terrain.gd")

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
		_:
			return
	get_viewport().set_input_as_handled()


func _jump_to(point: Vector3) -> void:
	loading.show()
	glider.freeze = true
	terrain.ensure_loaded_at(point)
	glider.teleport_to(point, PlayerRig.SPAWN_YAW_WEST)
	glider.reset_for_respawn()
	rig.get_follow_camera().reset_follow_state()
	rig.get_follow_camera().snap_follow_yaw(PlayerRig.SPAWN_YAW_WEST)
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
