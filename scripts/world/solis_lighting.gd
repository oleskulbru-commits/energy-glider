extends Node3D

## Relight the Solis bake, doorway and airborne dust from this viewport's sky.
const OutpostVisual := preload("res://scripts/world/outpost_visual.gd")
@export var base_contact: Texture2D
@onready var _shell: MeshInstance3D = $ServiceWorks
@onready var _quarters: MeshInstance3D = $Quarters
@onready var _gate: SpotLight3D = $ThresholdLight
@onready var _haze: MeshInstance3D = $GateHaze


func _ready() -> void:
	# One footprint for the fixed foundation, ramp and all four angled feet.
	var contact := OutpostVisual.ground_contact(Vector3.ZERO, base_contact)
	contact.name = "GroundContact"
	add_child(contact)
	for clock: DayNightCycle in get_tree().get_nodes_in_group(&"tower_lighting"):
		if clock.get_viewport() == get_viewport():
			# Hull and shell stay on the shared clock beyond the gate's range.
			clock.tower_light.bind(self, true)
			clock.time_changed.connect(_update_spill)
			_update_spill(clock.time_normalized)
			break


func fit_to_terrain(terrain: TerrainManager) -> void:
	var ground := terrain.sample_tower_ground(global_position)
	for path in [^"Structure", ^"Approach", ^"Horizon", ^"Relay", ^"ServiceWorks"]:
		get_node(path).set_instance_shader_parameter(&"tower_ground", ground)


func _update_spill(_time: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_squared_to(global_position) > 128.0 * 128.0:
		return
	var environment := get_world_3d().environment
	if environment == null or environment.sky == null:
		return
	var sky := environment.sky.sky_material as ShaderMaterial
	if sky == null:
		return
	var sun: Vector3 = sky.get_shader_parameter(&"sun_direction")
	var darkness: float = sky.get_shader_parameter(&"local_night")
	var horizon: Color = sky.get_shader_parameter(&"horizon_color")
	var sunlight: Color = sky.get_shader_parameter(&"sun_color")
	# The west gate sees mostly sky at dawn. Low afternoon sunlight also
	# warms the apron and reaches the surfaces facing down into the bay.
	var day := smoothstep(-0.10, 0.14, sun.y) * (1.0 - darkness)
	var west := smoothstep(0.24, 0.98, -sun.x)
	# Broad light from the opening. Let direct sunlight take over at sunset.
	var low_sun := 1.0 - smoothstep(0.22, 0.75, sun.y)
	var spill := Color("e1edff").lerp(Color("ffae67"), low_sun)
	_gate.light_color = horizon.lerp(sunlight, 0.26).lerp(spill, 0.56)
	_gate.light_energy = day * lerpf(77.0, 5.0, west)
	_gate.visible = _gate.light_energy > 0.01
	_haze.visible = _gate.visible
	var mist := _gate.light_color.srgb_to_linear() * day * (0.068 + 0.09 * low_sun)
	_haze.set_instance_shader_parameter(&"daylight", Vector3(mist.r, mist.g, mist.b))
	var sky_tint := Color("d2e6ff").lerp(horizon, 0.33 + 0.32 * west).srgb_to_linear()
	var sand_tint := Color("efb28b").lerp(sunlight, 0.55).srgb_to_linear()
	var sky_light := Vector3(sky_tint.r, sky_tint.g, sky_tint.b) * day * (1.55 + 0.7 * west)
	var sand_light := Vector3(sand_tint.r, sand_tint.g, sand_tint.b) * day * (0.6 + 1.2 * west)
	for mesh in [_shell, _quarters]:
		mesh.set_instance_shader_parameter(&"gate_sky", sky_light)
		mesh.set_instance_shader_parameter(&"gate_ground", sand_light)
