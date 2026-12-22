extends Node

## Rider feedback that can outlive a pickup, an enemy or a tower visit.
const Audio := preload("res://scripts/audio/player_effects_audio.gd")
const Absorption := preload("res://scripts/vfx/energy_absorption.gd")
const FIELD := preload("res://assets/vfx/shaders/defense_field.gdshader")

@onready var _board := $"../Glider" as GliderPlayer
@onready var _audio := Audio.new()
@onready var _energy := Absorption.new()
@onready var _field := MeshInstance3D.new()
@onready var _sparks := CPUParticles3D.new()
var _phantom: Tween
var _protected := false


func _ready() -> void:
	add_child(_audio)
	_board.add_child(_energy)
	_energy.position = Vector3.UP * 0.72
	_build_field()
	_build_sparks()
	_board.tower_impact.connect(_impact, CONNECT_DEFERRED)
	_board.run_ended.connect(_reset)
	(get_parent() as PlayerRig).tower_departed.connect(_departure)
	($"../PlayerHealth" as PlayerHealth).shield_triggered.connect(_shockwave)
	call_deferred("_bind_rewards")


func _bind_rewards() -> void:
	var wallet := get_tree().get_first_node_in_group(&"vestige_wallet") as VestigeWallet
	if wallet:
		wallet.pickup_collected.connect(_collect)
	var state := get_tree().get_first_node_in_group(&"run_upgrade_state") as RunUpgradeState
	if state:
		state.vampirism_healed.connect(_energy.drain)
		state.combat_bonus.phantom_dodged.connect(_dodge)
		state.combat_bonus.immunity_changed.connect(_protocol)
		state.combat_bonus.chain_exploded.connect(_blast)


func _build_field() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	var mat := ShaderMaterial.new()
	mat.shader = FIELD
	sphere.material = mat
	_field.name = "DefenseField"
	_field.mesh = sphere
	_field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_field.position = Vector3.UP * 0.78
	_field.scale = Vector3(1.05, 1.45, 2.45)
	_field.hide()
	_board.get_node("Visual").add_child(_field)


func _show_field() -> void:
	_field.set_instance_shader_parameter(&"reduced", 1.0 if GameSettings.preferences.get("reduced", false) else 0.0)
	_field.show()


func _dodge() -> void:
	if _board.is_run_ended() or (_phantom and _phantom.is_running()):
		return
	_audio.cue(&"phantom", -5.5, 1.0, 0.32)
	_show_field()
	_phantom = create_tween()
	_phantom.tween_method(_phase, 0.0, 1.0, 0.055)
	_phantom.tween_method(_phase, 1.0, 0.0, 0.19)


func _phase(strength: float) -> void:
	_field.set_instance_shader_parameter(&"phantom", strength)
	_field.visible = _protected or strength > 0.0


func _protocol(active: bool) -> void:
	if _board.is_run_ended() or active == _protected:
		return
	_protected = active
	_field.set_instance_shader_parameter(&"protocol", 1.0 if active else 0.0)
	if active:
		_show_field()
		_audio.cue(&"protocol_on", -4.0)
	else:
		if not _phantom or not _phantom.is_running():
			_field.hide()
		_audio.cue(&"protocol_off", -6.0)


func _shockwave() -> void:
	_audio.cue(&"shockwave", -1.0)


func _blast(center: Vector3) -> void:
	if not _board.is_run_ended():
		_audio.add_blast(_board.global_position.distance_to(center))


func _collect() -> void:
	if not _board.is_run_ended():
		_energy.collect()
		_audio.cue(&"vestige", -5.0, 1.0, 0.075)


func _departure() -> void:
	_energy.clear()
	_audio.cue(&"departure", -2.0)
	var origin := _board.global_position + Vector3.RIGHT * 1.25
	origin.y -= GliderPhysics.BASE_HEIGHT
	SandImpactDust.spawn(get_tree(), origin, _board.get_terrain_manager(),
		SandParticleVfx.BurstPreset.HEAVY, 1.25, 0.0, 0.0, Vector3.RIGHT, SandParticleVfx.glider_landing)


func _build_sparks() -> void:
	var streak := BoxMesh.new()
	streak.size = Vector3(0.028, 0.24, 0.028)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	streak.material = mat
	_sparks.name = "SteelSparks"
	_sparks.mesh = streak
	_sparks.emitting = false
	_sparks.one_shot = true
	_sparks.explosiveness = 0.94
	_sparks.lifetime = 0.34
	_sparks.spread = 57.0
	_sparks.particle_flag_align_y = true
	_sparks.gravity = Vector3.DOWN * 15.0
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var heat := Gradient.new()
	heat.colors = PackedColorArray([Color(3.2, 2.0, 0.8), Color(1.7, 0.5, 0.08), Color(0.3, 0.05, 0.01)])
	heat.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	_sparks.color_ramp = heat
	add_child(_sparks)


func _impact(point: Vector3, normal: Vector3, speed: float) -> void:
	if _board.is_run_ended():
		return
	var force := clampf(speed / (GliderPhysics.FLAT_MAX_SPEED * 1.8), 0.0, 1.0)
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	_sparks.global_position = point + normal * 0.06
	_sparks.direction = (normal + Vector3.UP * 0.4).normalized()
	_sparks.amount = 6 + roundi(force * (10.0 if reduced else 26.0))
	_sparks.initial_velocity_min = 3.0 + force * 3.0
	_sparks.initial_velocity_max = 6.0 + force * 13.0
	_sparks.restart()
	_sparks.emitting = true
	CameraImpactShake.request(get_tree(), point, force * (0.36 if reduced else 0.82), 25.0)
	_audio.cue(&"steel_impact", lerpf(-12.0, 0.0, force), lerpf(1.15, 0.84, force))


func _reset() -> void:
	if _phantom:
		_phantom.kill()
	_protected = false
	_field.set_instance_shader_parameter(&"protocol", 0.0)
	_phase(0.0)
	_audio.reset()
	_energy.clear()
