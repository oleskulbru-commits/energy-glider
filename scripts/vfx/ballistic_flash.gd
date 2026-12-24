extends RefCounted

## Shared point of discharge and impact timing for the player's ballistic weapons.
const MUZZLE_SEC := 0.085
const HIT_SEC := 0.18
const CRIT_SEC := 0.24

static var _mesh := _make_mesh()


static func _make_mesh() -> QuadMesh:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/rifle_flash.gdshader")
	var quad := QuadMesh.new()
	quad.material = material
	return quad


static func muzzle_position(origin: Vector3, direction: Vector3, camera: Camera3D) -> Vector3:
	var side := camera.global_basis.x if camera else direction.cross(Vector3.UP)
	if side.dot(direction) <= 0.0:
		side = -side
	return origin + direction * 0.46 + side * 0.42 + Vector3.UP * 0.58


static func spawn(
	parent: Node, point: Vector3, direction: Vector3,
	muzzle: bool, critical: bool, bounced: bool, shotgun := false
) -> void:
	var flash := MeshInstance3D.new()
	flash.mesh = _mesh
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.extra_cull_margin = 2.5
	parent.add_child(flash)
	flash.global_position = point
	flash.set_instance_shader_parameter(&"direction", direction)
	flash.set_instance_shader_parameter(&"muzzle", muzzle)
	flash.set_instance_shader_parameter(&"critical", critical)
	flash.set_instance_shader_parameter(&"ricochet", bounced)
	flash.set_instance_shader_parameter(&"shotgun", shotgun)
	var duration := MUZZLE_SEC if muzzle else (CRIT_SEC if critical else HIT_SEC)
	if muzzle and shotgun:
		duration = 0.11
	var tween := flash.create_tween()
	var age_flash := func(t: float) -> void: flash.set_instance_shader_parameter(&"age", t)
	tween.tween_method(age_flash, 0.0, 1.0, duration)
	tween.tween_callback(flash.queue_free)
