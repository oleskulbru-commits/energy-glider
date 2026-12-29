extends Node3D

const LAMP := preload("res://scenes/world/tower_floodlight.tscn")
const OutpostVisual := preload("res://scripts/world/outpost_visual.gd")
const LAMP_COUNT := 4
const MOUNT_HEIGHT := 17.25
const MOUNT_RADIUS := 7.5
const SWITCH_INTERVAL := 0.22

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
		_beacon.visible = clock.is_night()
		for i in LAMP_COUNT:
			_mount_lamp(i, _beacon.visible)
		clock.dusk.connect(_switch_on)
		clock.dawn.connect(_switch_off)
		return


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
	_beacon.show()
	_sequence = create_tween().set_parallel()
	for i in _lights.size():
		_sequence.tween_callback(_lights[i].show).set_delay(i * SWITCH_INTERVAL)


func _switch_off() -> void:
	_beacon.hide()
	# Waiting until dawn can cut the switch-on sequence short.
	if _sequence != null:
		_sequence.kill()
		_sequence = null
	for light in _lights:
		light.hide()
