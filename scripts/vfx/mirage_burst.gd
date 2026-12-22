extends Node3D

const SMOKE := preload("res://assets/vfx/effect_textures/radial_smoke_puff.png")
const VIOLET := Color(1.6, 0.12, 4.0)
const GOLD := Color(3.4, 1.55, 0.16)
const INK := Color("10051b")


func explode(correct: bool) -> void:
	var glow := GOLD if correct else VIOLET
	var dust := Color("efae45") if correct else Color("320b53")
	var shards := Color(1.6, 0.57, 0.045) if correct else INK
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	# Fan out across the path so the rider passes through a clear centre.
	for side in [-1.0, 1.0]:
		var axis := Vector3(side, 0.34, 0.22).normalized()
		var smoke := QuadMesh.new()
		smoke.size = Vector2.ONE * 5.0
		_spray(axis, smoke, 22, 18.0, 1.45, dust, true)
		var shard := PrismMesh.new()
		shard.size = Vector3(0.22, 0.85, 0.15)
		_spray(axis, shard, 30 if reduced else 75, 33.0, 1.2, shards)
		var spark := BoxMesh.new()
		spark.size = Vector3(0.065, 1.4, 0.065)
		_spray(axis, spark, 32 if reduced else 95, 43.0, 0.85, glow)
	if not reduced:
		_flash(glow, Color("ffbb44") if correct else Color("ab38ff"))
	var impact := AudioStreamPlayer.new()
	impact.stream = preload("res://assets/audio/hoverboard/one_shots/land_heavy_2.wav")
	impact.pitch_scale = 0.88 if correct else 0.58
	impact.volume_db = -5.0
	impact.bus = &"SFX"
	add_child(impact)
	impact.play()
	get_tree().create_timer(2.0, false).timeout.connect(queue_free)


func _flash(glow: Color, light_tint: Color) -> void:
	var light := OmniLight3D.new()
	light.light_color = light_tint
	light.omni_range = 26.0
	light.light_energy = 14.0
	add_child(light)
	var wave := MeshInstance3D.new()
	var hoop := TorusMesh.new()
	hoop.outer_radius = 1.0
	hoop.inner_radius = 0.955
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = glow
	hoop.material = mat
	wave.mesh = hoop
	wave.rotation.x = 0.12
	wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wave)
	var flash := create_tween().set_parallel()
	flash.tween_property(light, "light_energy", 0.0, 0.36)
	flash.tween_property(wave, "scale", Vector3(23, 3, 23), 0.46).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	flash.tween_property(mat, "albedo_color:a", 0.0, 0.46)


func _spray(axis: Vector3, shape: PrimitiveMesh, count: int, speed: float, life: float, tint: Color, smoke := false) -> void:
	var spray := CPUParticles3D.new()
	spray.emitting = false
	spray.local_coords = true
	spray.one_shot = true
	spray.explosiveness = 0.95
	spray.amount = count
	spray.lifetime = life
	spray.direction = axis
	spray.spread = 38.0 if smoke else 65.0
	spray.initial_velocity_min = speed * 0.46
	spray.initial_velocity_max = speed
	spray.gravity = Vector3.DOWN * (3.0 if smoke else 25.0)
	spray.scale_amount_min = 0.4
	spray.scale_amount_max = 1.35
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	if smoke:
		mat.albedo_texture = SMOKE
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
	else:
		spray.particle_flag_align_y = true
	shape.material = mat
	spray.mesh = shape
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.32, 1.0])
	gradient.colors = PackedColorArray([tint, tint.darkened(0.65) if smoke else tint, Color(tint, 0.0)])
	spray.color_ramp = gradient
	add_child(spray)
	spray.emitting = true
