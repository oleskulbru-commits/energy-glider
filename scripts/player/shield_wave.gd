extends Node3D

const SHELL := preload("res://scripts/player/shield_shell.gdshader")


static func spawn(host: Node, origin: Vector3) -> void:
	var wave := Node3D.new()
	wave.name = "ShockwaveShieldWave"
	wave.top_level = true
	host.add_child(wave)
	wave.global_position = origin + Vector3.UP * 0.8
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	var tween := wave.create_tween().set_parallel()
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	var shell := MeshInstance3D.new()
	shell.mesh = sphere
	var surface := ShaderMaterial.new()
	surface.shader = SHELL
	shell.material_override = surface
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wave.add_child(shell)
	shell.scale = Vector3.ONE * 1.4
	tween.tween_property(shell, "scale", Vector3.ONE * (2.5 if reduced else 5.0), 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var fade := func(value: float): surface.set_shader_parameter("strength", value)
	tween.tween_method(fade, 1.0, 0.0, 0.36).set_delay(0.06)
	for i in (1 if reduced else 3):
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.965 if i == 0 else 0.984
		torus.outer_radius = 1.0
		torus.rings = 96
		torus.ring_segments = 8
		ring.mesh = torus
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(0.26, 1.4, 2.2, 0.95) if i != 1 else Color(1.4, 2.0, 2.0)
		ring.material_override = mat
		wave.add_child(ring)
		ring.rotation.z = [0.0, 0.065, -0.085][i]
		var radius := 24.0 - i * 3.0
		var delay := i * 0.065
		tween.tween_property(ring, "scale", Vector3(radius, 12, radius), 0.65).set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(mat, "albedo_color:a", 0.0, 0.5).set_delay(delay + 0.15)
	tween.chain().tween_callback(wave.queue_free)
