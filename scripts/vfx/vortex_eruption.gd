extends Node3D

const PUFF := preload("res://assets/vfx/effect_textures/radial_smoke_puff.png")


func erupt(size: float, launch: Vector3) -> void:
	var power := lerpf(1.0, 1.35, size)
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	# The initial blast carries sand with the board before the plume falls behind.
	var drift := create_tween().set_parallel()
	var end := global_position + Vector3(launch.x, 0, launch.z) * 0.34
	drift.tween_property(self, "global_position:x", end.x, 0.68).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	drift.tween_property(self, "global_position:z", end.z, 0.68).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	drift.tween_property(self, "global_position:y", global_position.y + launch.y * 0.14, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# Split the plume to keep the rider's silhouette clear down the center.
	for side in [-1.0, 1.0]:
		_spray(Vector3(side, 1.2, 0.45), 18 * power, 26, 3.8, 1.3, Color("ac5025"))
		_spray(Vector3(side, 0.32, 0.2), 24 * power, 32, 2.6, 0.85, Color("f58e45"))
		if not reduced:
			_spray(Vector3(side, 1.4, 0.6), 29 * power, 150, 0.046, 1.1, Color("e58942"), true)
	var thump := AudioStreamPlayer.new()
	thump.stream = preload("res://assets/audio/hoverboard/one_shots/land_heavy_2.wav")
	thump.bus = &"Hoverboard"
	thump.pitch_scale = 0.72
	thump.volume_db = -4.0
	add_child(thump)
	thump.play()
	get_tree().create_timer(2.0, false).timeout.connect(queue_free)


func _spray(axis: Vector3, speed: float, count: int, width: float, life: float, tint: Color, grit := false) -> void:
	var particles := CPUParticles3D.new()
	particles.emitting = false
	particles.local_coords = true
	particles.one_shot = true
	particles.explosiveness = 0.94
	particles.amount = count
	particles.lifetime = life
	particles.direction = axis.normalized()
	particles.spread = 32.0 if grit else 22.0
	particles.initial_velocity_min = speed * 0.55
	particles.initial_velocity_max = speed
	particles.gravity = Vector3.DOWN * (32.0 if grit else 9.0)
	particles.scale_amount_min = 0.4
	particles.scale_amount_max = 1.3
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * width
	var mat := StandardMaterial3D.new()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	if not grit:
		mat.albedo_texture = PUFF
	quad.material = mat
	particles.mesh = quad
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.24, 1.0])
	ramp.colors = PackedColorArray([tint.lightened(0.1), Color(tint, 0.78), Color(tint, 0.0)])
	particles.color_ramp = ramp
	add_child(particles)
	particles.emitting = true
