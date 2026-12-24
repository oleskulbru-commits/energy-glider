class_name EonPickup
extends Node3D

signal collected

const Transfer := preload("res://scripts/vfx/eon_transfer.gd")
const PICKUP_RADIUS_M := 7.0

var _collected := false


func _ready() -> void:
	add_to_group("eon")


func align_deposit(approach: Vector3, normal: Vector3) -> void:
	# Face the starting rider once. Only the glass follows the dune's slope.
	var direction := approach - global_position
	rotation.y = atan2(direction.x, direction.z)
	var up := global_basis.inverse() * normal
	var slope := -Vector2(up.x, up.z) / maxf(up.y, 0.1)
	for mesh: MeshInstance3D in [$Visual/Body, $Visual/FarBody]:
		mesh.set_instance_shader_parameter(&"slope", slope)


func set_integrity(percent: int) -> void:
	if _collected:
		return
	for node: MeshInstance3D in [$Visual/Body, $Visual/FarBody, $Visual/SkyBeam]:
		node.set_instance_shader_parameter(&"integrity", percent / 100.0)


func try_collect(body: Node3D) -> bool:
	if _collected or body == null:
		return false
	var offset := body.global_position - global_position
	offset.y = 0.0
	if offset.length() > PICKUP_RADIUS_M:
		return false
	# The director removes this pickup immediately. Let the rider own its wake.
	_collected = true
	var transfer := Transfer.new()
	body.add_child(transfer)
	transfer.start($Visual/Body.global_position, $Visual/Body)
	collected.emit()
	return true


func get_world_position() -> Vector3:
	return global_position
