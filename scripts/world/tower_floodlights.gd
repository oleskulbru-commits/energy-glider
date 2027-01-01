extends Node3D

const LAMP := preload("res://scenes/world/tower_floodlight.tscn")
const OBSTRUCTION_SHADER := preload("res://shaders/tower_obstruction.gdshader")
const OBSTRUCTION_LIGHTS := "Obstruction lights"
const OutpostVisual := preload("res://scripts/world/outpost_visual.gd")
const LAMP_COUNT := 4
const MOUNT_HEIGHT := 17.25
const MOUNT_RADIUS := 7.5
const SWITCH_INTERVAL := 0.22
# The night haze absorbs most of the light before it reaches the rider.
# Match the lamps by name as the three tower models have different surface orders.
const NIGHT_EMISSION := {
	"Sodium strip": 14.0,
	"Habitat light": 16.0,
	OBSTRUCTION_LIGHTS: 36.0,
}

static var _night_materials: Dictionary[StandardMaterial3D, StandardMaterial3D] = {}
static var _warning_materials: Dictionary[bool, ShaderMaterial] = {}

## Solis has the same light rig as the route but never offers upgrades.
@export var illuminate_home := false

var _lights: Array[SpotLight3D] = []
var _sequence: Tween
@onready var _beacon: MeshInstance3D = $Beacon


func _ready() -> void:
	# The spawner assigns the tower index after adding it to the tree.
	_mount.call_deferred()


func _mount() -> void:
	if not is_inside_tree():
		return
	var tower := get_parent() as UpgradeTower
	if not tower.is_upgrade_stop() and not (illuminate_home and tower.is_home):
		return
	# The title and the game can both have towers in different viewports.
	for clock: DayNightCycle in get_tree().get_nodes_in_group(&"day_night_cycle"):
		if clock.get_viewport() != get_viewport():
			continue
		_set_beacon(clock.is_night())
		for i in LAMP_COUNT:
			_mount_lamp(i, _beacon.visible)
		clock.dusk.connect(_switch_on)
		clock.dawn.connect(_switch_off)
		return


static func _warning_material(source: StandardMaterial3D, night: bool) -> ShaderMaterial:
	# All tower models use the same red lens. Share one material per light level.
	if not _warning_materials.has(night):
		var material := ShaderMaterial.new()
		material.shader = OBSTRUCTION_SHADER
		material.set_shader_parameter(&"lens_color", source.albedo_color)
		material.set_shader_parameter(&"lens_roughness", source.roughness)
		material.set_shader_parameter(&"lamp_color", source.emission)
		var peak: float = NIGHT_EMISSION[OBSTRUCTION_LIGHTS] if night else source.emission_energy_multiplier
		material.set_shader_parameter(&"peak_energy", peak)
		_warning_materials[night] = material
	return _warning_materials[night]


func _set_beacon(lit: bool) -> void:
	_beacon.visible = lit
	# Share the night finishes without modifying the daylight or menu meshes.
	var visual := get_node("../OutpostVisual")
	for path in [^"Structure", ^"Approach", ^"Horizon"]:
		var model := visual.get_node(path) as MeshInstance3D
		for i in model.mesh.get_surface_count():
			var source := model.mesh.surface_get_material(i) as StandardMaterial3D
			if source == null or not NIGHT_EMISSION.has(source.resource_name):
				continue
			if source.resource_name == OBSTRUCTION_LIGHTS:
				model.set_surface_override_material(i, _warning_material(source, lit))
				continue
			if lit and not _night_materials.has(source):
				var material := source.duplicate() as StandardMaterial3D
				material.emission_energy_multiplier = NIGHT_EMISSION[source.resource_name]
				_night_materials[source] = material
			model.set_surface_override_material(i, _night_materials[source] if lit else null)


func _mount_lamp(index: int, lit: bool) -> void:
	# Aim through the gaps between the sloping solar panels.
	var arm := LAMP.instantiate() as Node3D
	arm.rotation.y = OutpostVisual.LEG_ROTATION + (index + 0.5) * TAU / LAMP_COUNT
	arm.position = Vector3.UP * MOUNT_HEIGHT - arm.basis.z * MOUNT_RADIUS
	add_child(arm)
	var light := arm.get_node("Housing/Spot") as SpotLight3D
	light.visible = lit
	_lights.append(light)


func _switch_on() -> void:
	_set_beacon(true)
	_sequence = create_tween().set_parallel()
	for i in _lights.size():
		_sequence.tween_callback(_lights[i].show).set_delay(i * SWITCH_INTERVAL)


func _switch_off() -> void:
	_set_beacon(false)
	# Waiting until dawn can cut the switch-on sequence short.
	if _sequence != null:
		_sequence.kill()
		_sequence = null
	for light in _lights:
		light.hide()
