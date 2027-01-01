extends Node

## Rider feedback that can outlive a pickup, an enemy or a tower visit.
const Audio := preload("res://scripts/audio/player_effects_audio.gd")
const Absorption := preload("res://scripts/vfx/energy_absorption.gd")
const CollisionVfx := preload("res://scripts/vfx/glider_collision_vfx.gd")
const Surface := CollisionVfx.Surface
const FIELD := preload("res://assets/vfx/shaders/defense_field.gdshader")

@onready var _board := $"../Glider" as GliderPlayer
@onready var _audio := Audio.new()
@onready var _energy := Absorption.new()
@onready var _field := MeshInstance3D.new()
@onready var _contacts := CollisionVfx.new()
@onready var _hover := _board.get_node("HoverDust") as HoverDust
@onready var _spray := _hover.get_node("Stream") as GPUParticles3D
var _wall_left := 0.0
var _hit_cooldown := 0.0
var _ground_hit := 0.0
var _ground_slide := 0.0
var _region_at := Vector3.INF
var _region := ""
var _phantom: Tween
var _protected := false


func _ready() -> void:
	add_child(_audio)
	_board.add_child(_energy)
	_energy.position = Vector3.UP * 0.72
	_build_field()
	add_child(_contacts)
	_board.ground_contact.connect(_ground_contact)
	_board.tower_impact.connect(_impact, CONNECT_DEFERRED)
	_board.wall_contact.connect(_wall_contact, CONNECT_DEFERRED)
	_board.run_ended.connect(_reset)
	(get_parent() as PlayerRig).tower_departed.connect(_departure)
	($"../PlayerHealth" as PlayerHealth).shield_triggered.connect(_shockwave)
	call_deferred("_bind_rewards")


func _bind_rewards() -> void:
	var wallet := get_tree().get_first_node_in_group(&"vestige_wallet") as VestigeWallet
	if wallet:
		wallet.pickup_dropped.connect(_vestige_drop)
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


func _vestige_drop() -> void:
	if not _board.is_run_ended():
		# One lower chime for a burst of drops. Collection has its own cooldown.
		_audio.cue(&"vestige_drop", -9.0, 0.75, 0.18)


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


func _hull_contact(point: Vector3, normal: Vector3) -> Vector3:
	# Jolt often reports the bottom corner of the collision box. Move the
	# glint along the wall to the visible rail, leaving roof and rider hits alone.
	var offset := point - _board.global_position
	if absf(normal.y) >= 0.70 or absf(offset.y - GliderPlayer.COLLISION_SHAPE_OFFSET.y) > 0.13:
		return point
	var up := _board.get_deck_world_basis().y
	return point + up.slide(normal) * clampf(0.22 - up.dot(offset), -0.25, 0.25)


func _wall_contact(point: Vector3, normal: Vector3, speed: float, slide: Vector3, steel: bool) -> void:
	if _board.is_run_ended() or not _board.is_piloted():
		return
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	_wall_left = CollisionVfx.TRAIL_HOLD
	var surface := Surface.STEEL if steel else Surface.SANDSTONE
	var contact := _hull_contact(point, normal)
	_contacts.scrape(contact, normal, slide, surface, reduced)
	_camera_contact(normal, 0.0 if steel else speed, slide)
	# Steel has its own one-shot on tower_impact, including in the canyon.
	if steel or speed <= 0.0:
		return
	_contacts.impact(contact, normal, speed, slide, surface, _floor_y(), reduced)
	var force := clampf(speed / 40.0, 0.0, 1.0)
	CameraImpactShake.request(get_tree(), point, force * (0.36 if reduced else 0.82), 25.0)
	_audio.cue(&"rock_impact", lerpf(-11.0, 1.0, force), lerpf(1.16, 0.76, force))


func _impact(point: Vector3, normal: Vector3, speed: float) -> void:
	if _board.is_run_ended():
		return
	var force := clampf(speed / (GliderPhysics.FLAT_MAX_SPEED * 1.8), 0.0, 1.0)
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	_contacts.impact(_hull_contact(point, normal), normal, speed, _board.velocity.slide(normal),
			Surface.STEEL, _floor_y(), reduced)
	_camera_contact(normal, speed, Vector3.ZERO)
	CameraImpactShake.request(get_tree(), point, force * (0.36 if reduced else 0.82), 25.0)
	_audio.cue(&"steel_impact", lerpf(-12.0, 0.0, force), lerpf(1.15, 0.84, force))


func _camera_contact(normal: Vector3, speed: float, slide: Vector3) -> void:
	var camera := (get_parent() as PlayerRig).get_follow_camera()
	if camera:
		camera.wall_contact(normal, speed, slide)


func _floor_y() -> float:
	return _board.global_position.y - GliderPlayer.BOARD_BOTTOM_OFFSET - _board.get_smoothed_clearance()


func _ground_contact(inward: float, slip: float) -> void:
	# The signal precedes the hover sampler. Consume it once the sample is ready.
	_ground_hit = maxf(_ground_hit, inward)
	_ground_slide = maxf(_ground_slide, slip)


func _physics_process(delta: float) -> void:
	_wall_left = maxf(0.0, _wall_left - delta)
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	if not _board.freeze and _board.is_piloted() and not _board.is_run_ended():
		if _board.get_contact_count() > 0:
			_read_side_contacts()
		if _wall_left <= 0.0 and _board.is_grounded():
			_ground_feedback()
	_ground_hit = 0.0
	_ground_slide = 0.0


func _surface_at(point: Vector3, wall: bool) -> CollisionVfx.Surface:
	# Cache the region while grinding. No height, normal or material probes.
	if _region_at.distance_squared_to(point) > 64.0:
		var terrain := _board.get_terrain_manager()
		var location := terrain.biome_location(point - terrain.global_position) if terrain else PackedStringArray()
		_region = location[0] if not location.is_empty() else ""
		if _region == "Badlands" and location.size() > 1:
			_region = location[1]
		_region_at = point
	match _region:
		"Salt Flats":
			# Some dry approaches still carry sand across the edge of the flats.
			if not wall:
				var salt: Variant = _spray.get_instance_shader_parameter(&"salt_fraction")
				if salt != null and salt < 0.4:
					return Surface.SAND
			return Surface.SALT
		"Fractures", "Cinder Crown":
			return Surface.BASALT
	return Surface.SANDSTONE if wall and _region != "Dunes" else Surface.SAND


func _ground_feedback() -> void:
	var touching := _ground_hit >= 5.0 or _ground_slide > 3.0
	# The skimmer switches the stream off over metal walkways. Never reuse
	# a stale spray position on a deck, over brine or above a gap.
	var walkway: bool = touching and _board.has_method("over_walkway") and _board.over_walkway()
	if not walkway and (not _spray.emitting or _hover.surface_density < 0.2):
		return
	var normal := Vector3.UP if walkway else _hover.global_basis.y
	if not touching and normal.y > 0.94:
		return
	var slide := _board.velocity.slide(normal)
	var side := Vector3(-slide.z, 0.0, slide.x).normalized()
	var bank := side.dot(normal)
	if not touching and (absf(bank) < 0.32 or slide.length_squared() < 144.0):
		return
	var point := _hover.global_position - normal * HoverDust.GROUND_OFFSET
	if walkway:
		point = _board.global_position
		point.y = _floor_y()
	var surface := Surface.STEEL if walkway else _surface_at(point, false)
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	if not touching:
		# The downhill edge sheds a fine ribbon while crossing a steep bank.
		point += side.slide(normal).normalized() * signf(bank) * 0.38
	_contacts.scrape(point, normal, slide, surface, reduced, not touching)
	if _ground_hit >= 5.0 and _hit_cooldown <= 0.0:
		_contacts.impact(point, normal, _ground_hit, slide, surface, point.y, reduced)
		_hit_cooldown = 0.18


func _read_side_contacts() -> void:
	# Only Canyons emits wall_contact. Elsewhere use the strongest existing
	# Jolt manifold, without enabling monitoring or modifying the solver state.
	var state := PhysicsServer3D.body_get_direct_state(_board.get_rid())
	if not state:
		return
	var best := -1
	var closing := -0.5
	var steel := false
	for i in state.get_contact_count():
		var normal := state.get_contact_local_normal(i)
		if normal.y >= 0.70:
			continue
		var body := state.get_contact_collider_object(i) as StaticBody3D
		if not body or body.is_in_group(&"canyon_solid"):
			continue
		var tower := body.is_in_group(&"tower_structure")
		if not tower and body.name != &"TerrainCollision":
			continue
		var speed := -state.get_contact_local_velocity_at_position(i).dot(normal)
		if speed > closing:
			best = i
			closing = speed
			steel = tower
	if best < 0:
		return
	var normal := state.get_contact_local_normal(best)
	var point := _hull_contact(state.get_contact_collider_position(best), normal)
	var slide := state.get_contact_local_velocity_at_position(best).slide(normal)
	var surface := Surface.STEEL if steel else _surface_at(point, true)
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	_wall_left = CollisionVfx.TRAIL_HOLD
	_contacts.scrape(point, normal, slide, surface, reduced)
	var impact := not steel and closing >= 5.0 and _hit_cooldown <= 0.0
	_camera_contact(normal, closing if impact else 0.0, slide)
	if impact:
		_contacts.impact(point, normal, closing, slide, surface, _floor_y(), reduced)
		_hit_cooldown = 0.18


func _reset() -> void:
	_contacts.clear()
	_wall_left = 0.0
	_hit_cooldown = 0.0
	_region_at = Vector3.INF
	_ground_hit = 0.0
	_ground_slide = 0.0
	if _phantom:
		_phantom.kill()
	_protected = false
	_field.set_instance_shader_parameter(&"protocol", 0.0)
	_phase(0.0)
	_audio.reset()
	_energy.clear()
