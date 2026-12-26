extends SceneTree

const AutoRifleScript = preload("res://scripts/weapons/auto_rifle.gd")
const AutoShotgunScript = preload("res://scripts/weapons/auto_shotgun.gd")
const AutoLaserScript = preload("res://scripts/weapons/auto_laser.gd")
const AutoTeslaScript = preload("res://scripts/weapons/auto_tesla.gd")
const AutoRocketScript = preload("res://scripts/weapons/auto_rocket.gd")
const PlayerRigScript = preload("res://scripts/player/player_rig.gd")
const SwarmPillScript = preload("res://scripts/enemies/swarm_pill.gd")
const HUDScene := preload("res://scenes/ui/glider_hud.tscn")
const Bracket := preload("res://scripts/ui/aim_bracket.gd")

var _failed := false


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_verify_idle_uses_body()
	_verify_aim_uses_look()
	_verify_zero_look_falls_back()
	_verify_aim_chip_border()
	_verify_preview_primary_locks()
	_verify_aimed_fire_matches_reticle()
	_verify_aim_lock_reticles_hud()
	_verify_bracket_feedback()
	if DisplayServer.get_name() != "headless":
		await _verify_lock_pixels()
	await _verify_terrain_cover()
	if _failed:
		quit(1)
		return
	print("Weapon aim verification passed.")
	quit(0)


func _verify_idle_uses_body() -> void:
	var origin := Vector3.ZERO
	var body := Vector3(-1.0, 0.0, 0.0)
	var look := Vector3(1.0, 0.0, 0.0)
	var ahead := Vector3(-10.0, 0.0, 0.0)
	var behind := Vector3(10.0, 0.0, 0.0)
	var facing := PlayerRigScript.resolve_weapon_facing_xz(body, look, false)
	_fail_unless(facing.is_equal_approx(body), "Idle aim should follow glider yaw")
	_fail_unless(
		AutoRifleScript.is_in_front(origin, facing, ahead),
		"Idle cone should include a target in front of the nose"
	)
	_fail_unless(
		not AutoRifleScript.is_in_front(origin, facing, behind),
		"Idle cone should ignore a target behind the nose"
	)


func _verify_aim_uses_look() -> void:
	var origin := Vector3.ZERO
	var body := Vector3(-1.0, 0.0, 0.0)
	var look := Vector3(1.0, 0.0, 0.0)
	var ahead := Vector3(-10.0, 0.0, 0.0)
	var behind := Vector3(10.0, 0.0, 0.0)
	var facing := PlayerRigScript.resolve_weapon_facing_xz(body, look, true)
	_fail_unless(facing.is_equal_approx(look), "Held aim should follow camera look")
	_fail_unless(
		AutoRifleScript.is_in_front(origin, facing, behind),
		"Aimed cone looking behind should include a target behind the nose"
	)
	_fail_unless(
		not AutoRifleScript.is_in_front(origin, facing, ahead),
		"Aimed cone looking behind should ignore a target in front of the nose"
	)


func _verify_zero_look_falls_back() -> void:
	var body := Vector3(-1.0, 0.0, 0.0)
	var facing := PlayerRigScript.resolve_weapon_facing_xz(body, Vector3.ZERO, true)
	_fail_unless(facing.is_equal_approx(body), "Aim with no look vector should keep body facing")


func _verify_aim_chip_border() -> void:
	var hud: GliderHUD = HUDScene.instantiate() as GliderHUD
	root.add_child(hud)
	var chip := hud.get_node_or_null("%AimChip") as PanelContainer
	_fail_unless(chip != null, "HUD should include an Aim chip")
	var panel := chip.get_theme_stylebox("panel") as StyleBoxFlat
	_fail_unless(panel != null, "Aim chip should use a StyleBoxFlat panel")
	_fail_unless(panel.border_width_left == GliderHUD.AIM_BORDER_IDLE_PX, "Idle Aim border should be 1 px")
	_fail_unless(
		panel.border_color.is_equal_approx(GliderHUD.AIM_BORDER_IDLE),
		"Idle Aim border should stay sand"
	)
	GliderHUD._apply_aim_border_to(panel, true)
	_fail_unless(panel.border_width_left == GliderHUD.AIM_BORDER_ACTIVE_PX, "Held Aim border should thicken")
	_fail_unless(
		panel.border_color.is_equal_approx(GliderHUD.AIM_BORDER_ACTIVE),
		"Held Aim border should turn green"
	)
	var layer := hud.get_node("%AimReticleLayer") as Control
	_fail_unless(layer.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Reticles must not intercept aim input")
	_fail_unless(layer.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "Keep the lock layer pixel sharp")
	hud.queue_free()


func _verify_preview_primary_locks() -> void:
	var origin := Vector3(0.0, 1.0, 0.0)
	var facing := Vector3(-1.0, 0.0, 0.0)
	var near_front := _make_pill(Vector3(-20.0, 0.0, 0.0))
	var far_front := _make_pill(Vector3(-40.0, 0.0, 0.0))
	var behind := _make_pill(Vector3(20.0, 0.0, 0.0))
	var pills: Array = [near_front, far_front, behind]
	var rifle := AutoRifleScript.preview_primary_target(pills, origin, facing, 75.0)
	_fail_unless(rifle == near_front, "Rifle preview should pick the closest front candidate")
	var shotgun := AutoShotgunScript.preview_primary_target(pills, origin, facing, 40.0)
	_fail_unless(shotgun == near_front, "Shotgun preview should pick the closest front candidate")
	var laser := AutoLaserScript.preview_primary_target(pills, origin, facing, 45.0)
	_fail_unless(laser == near_front, "Laser preview should pick one primary, not bounce hops")
	var tesla := AutoTeslaScript.preview_primary_target(pills, origin, facing, 20.0)
	_fail_unless(tesla == near_front, "Tesla preview should pick one primary")
	var rocket := AutoRocketScript.preview_primary_target(pills, origin, facing, 75.0)
	_fail_unless(rocket != null and rocket != behind, "Rocket preview should stay on a front lock")
	_fail_unless(
		AutoRifleScript.preview_primary_target([behind], origin, facing, 75.0) == null,
		"Preview must not lock a behind-only candidate"
	)
	near_front.free()
	far_front.free()
	behind.free()


func _verify_aimed_fire_matches_reticle() -> void:
	var origin := Vector3(0.0, 1.0, 0.0)
	var facing := Vector3(-1.0, 0.0, 0.0)
	var near := _make_pill(Vector3(-12.0, 0.0, 2.0))
	var mid := _make_pill(Vector3(-24.0, 0.0, -6.0))
	var far := _make_pill(Vector3(-40.0, 0.0, 8.0))
	var pills: Array = [far, mid, near]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rifle_lock := AutoRifleScript.preview_primary_target(pills, origin, facing, 75.0)
	var shotgun_lock := AutoShotgunScript.preview_primary_target(pills, origin, facing, 40.0)
	var laser_lock := AutoLaserScript.preview_primary_target(pills, origin, facing, 45.0)
	var tesla_lock := AutoTeslaScript.preview_primary_target(pills, origin, facing, 20.0)
	_fail_unless(rifle_lock == near, "Reticle lock should be the closest front target")
	_fail_unless(shotgun_lock == near, "Shotgun reticle should mark the closest target")
	_fail_unless(laser_lock == near, "Laser reticle should mark the closest target")
	_fail_unless(tesla_lock == near, "Tesla reticle should mark the closest target in range")
	var saw_other := false
	for _i in 24:
		var rifle_shot := AutoRifleScript.pick_target(pills, origin, facing, 75.0, rng, true)
		var shotgun_shot := AutoShotgunScript.pick_target(pills, origin, facing, 40.0, rng, true)
		var laser_shot := AutoLaserScript.pick_unique_target(
			pills, origin, facing, 45.0, {near.get_instance_id(): true}, rng, true
		)
		var tesla_shots := AutoTeslaScript.pick_unique_targets(
			pills, origin, facing, 20.0, 1, rng, {near.get_instance_id(): true}, true
		)
		_fail_unless(rifle_shot == rifle_lock, "Aimed rifle should fire the reticle lock")
		_fail_unless(shotgun_shot == shotgun_lock, "Aimed shotgun should fire the reticle lock")
		_fail_unless(laser_shot == laser_lock, "Aimed laser should fire the reticle lock")
		_fail_unless(
			tesla_shots.size() == 1 and tesla_shots[0] == tesla_lock,
			"Aimed tesla should strike the reticle lock"
		)
		var idle := AutoRifleScript.pick_target(pills, origin, facing, 75.0, rng, false)
		if idle != null and idle != rifle_lock:
			saw_other = true
	_fail_unless(saw_other, "Idle fire should still spread across the cone")
	near.free()
	mid.free()
	far.free()


func _verify_aim_lock_reticles_hud() -> void:
	var hud: GliderHUD = HUDScene.instantiate() as GliderHUD
	root.add_child(hud)
	var camera := GliderCamera.new()
	root.add_child(camera)
	camera.look_at(Vector3.LEFT)
	hud._camera = camera
	hud._update_aim_lock_reticles(true, false, 0.016)
	_fail_unless(hud.visible_aim_lock_reticle_count() == 0, "Always-on reticles need an actual target")
	var near := _make_pill(Vector3.LEFT * 10)
	var far := _make_pill(Vector3.LEFT * 25)
	var preview_rig := PlayerRigScript.new()
	root.add_child(preview_rig)
	var preview_rifle := PreviewWeapon.new()
	preview_rifle.name = "AutoRifle"
	preview_rifle.lock = near
	preview_rig.add_child(preview_rifle)
	hud._rig = preview_rig
	hud._update_aim_lock_reticles(true, false, Bracket.LOCK_SEC)
	_fail_unless(hud.visible_aim_lock_reticle_count() == 0, "Idle auto fire should not show a preview")
	hud._update_aim_lock_reticles(true, true, Bracket.LOCK_SEC)
	_fail_unless(hud._aim_reticle_pool[0].target == near and hud._aim_reticle_pool[0]._weapon_mask == 1, "Held aim previews the rifle")
	hud._rig = null
	hud._update_aim_lock_reticles(true, false, Bracket.RELEASE_SEC)
	preview_rig.free()
	var missile := AutoRocketScript.RocketMissileScene.instantiate() as RocketMissile
	var bullet := AutoRifleScript.RifleBulletScene.instantiate() as RifleBullet
	root.add_child(missile)
	root.add_child(bullet)
	_fail_unless(hud._collect_fired_targets().is_empty(), "Idle weapons should not predict a target")
	missile.launch(Vector3.ZERO, far)
	bullet.launch(Vector3.ZERO, far, Vector3.LEFT)
	_fail_unless(hud._collect_fired_targets() == [far], "Mark the actual shared target only once")
	hud._update_aim_lock_reticles(true, false, Bracket.LOCK_SEC * 0.5)
	_fail_unless(hud.visible_aim_lock_reticle_count() == 1, "Shared lock draws only once")
	var original := hud._aim_reticle_pool[0]
	_fail_unless(original.get_instance_shader_parameter(&"cues") == Vector2(0.5, 0.0),
			"Always-on reticles should animate through the same acquisition as manual aim")
	hud._update_aim_lock_reticles(true, false, Bracket.LOCK_SEC * 0.5)
	_fail_unless(original.get_instance_shader_parameter(&"weapon_mask") == 9, "Shared rifle and rocket segments")
	_fail_unless(original.self_modulate == Bracket.MINT and original.get_instance_shader_parameter(&"cues") == Vector2.RIGHT,
			"Always-on preview should show the full mint lock")
	missile._target = near
	_fail_unless(hud._collect_fired_targets().size() == 2, "Follow a missile changing targets")
	hud._update_aim_lock_reticles(true, false, Bracket.LOCK_SEC)
	_fail_unless(original._weapon_mask == 1 and hud._aim_reticle_pool[1]._weapon_mask == 8, "Rocket segment follows retargeting")
	_fail_unless(hud.visible_aim_lock_reticle_count() == 2, "Both current targets need brackets")
	_fail_unless(original.target == far, "Reordering must not move a lock to another enemy")
	far.free()
	_fail_unless(hud._collect_fired_targets() == [near], "Drop freed targets")
	hud._update_aim_lock_reticles(true, false, 0.05)
	_fail_unless(original.visible and is_equal_approx(original.modulate.a, 0.5), "Halfway through lock loss")
	hud._update_aim_lock_reticles(true, false, 0.05)
	_fail_unless(not original.visible and original.target_id == 0, "Recycle a lost lock after 100 ms")
	missile.free()
	bullet.free()
	for weapon in [AutoShotgunScript.new(), AutoTeslaScript.new()]:
		root.add_child(weapon)
		var second := _make_pill(Vector3.LEFT * 18)
		weapon._recent_shots.record(near)
		weapon._recent_shots.record(second)
		_fail_unless(hud._collect_fired_targets().size() == 2, "Both Double Trouble shots need markers")
		weapon._recent_shots.advance(0.2)
		weapon._recent_shots.record(second)
		weapon._recent_shots.advance(0.2)
		_fail_unless(hud._collect_fired_targets() == [second], "Only refreshed marker should remain")
		second.free()
		weapon._recent_shots.advance(0.01)
		_fail_unless(hud._collect_fired_targets().is_empty(), "Freed marker should disappear")
		weapon.free()
	near.free()
	hud._update_aim_lock_reticles(false, false, Bracket.RELEASE_SEC)
	_fail_unless(hud.visible_aim_lock_reticle_count() == 0, "Clearing locks should hide aim reticles")
	hud.free()
	camera.free()


func _verify_bracket_feedback() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(1920, 1080)
	root.add_child(view)
	var hud := HUDScene.instantiate() as GliderHUD
	var camera := GliderCamera.new()
	view.add_child(hud)
	view.add_child(camera)
	hud._camera = camera
	var drone := CombatDrone.new()
	view.add_child(drone)
	drone.global_position = Vector3(3, 2, -60)
	var marker := hud._bracket_for(drone, true)
	_fail_unless(marker.material is ShaderMaterial and marker.material.shader == Bracket.RETICLE,
			"Draw the lock with the targeting shader")
	_fail_unless(marker.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "Lock icons use nearest sampling")
	marker.tracked = true
	hud._update_aim_lock_reticles(true, true, 0.01)
	var start := marker._half_px
	var acquiring: Vector2 = marker.get_instance_shader_parameter(&"cues")
	_fail_unless(acquiring.x > 0.0 and acquiring.x < 1.0 and not marker.has_visible_lock(),
			"The chevrons should move in before lock confirmation")
	marker.tracked = true
	hud._update_aim_lock_reticles(true, true, 0.12)
	_fail_unless(marker.self_modulate == Bracket.MINT and marker._half_px.x < start.x, "Mint lock contracts over 130 ms")
	_fail_unless(marker.position.is_equal_approx(camera.unproject_position(drone.hit_center()).round()),
			"Snap the target projection to display pixels")
	_fail_unless(marker.get_instance_shader_parameter(&"hud_scale") == 1.0,
			"Use the native HUD grid at 1080p")
	_fail_unless(marker.get_instance_shader_parameter(&"cues") == Vector2.RIGHT, "Manual lock confirms acquisition")
	var distant := CombatDrone.new()
	view.add_child(distant)
	distant.global_position = Vector3(-3, 2, -200)
	var other := Bracket.new()
	hud.get_node("%AimReticleLayer").add_child(other)
	other.acquire(distant, true)
	other.tracked = true
	other.advance(camera, Bracket.LOCK_SEC, true, false, Vector2.ONE)
	_fail_unless(marker.material == other.material
			and marker.get_instance_shader_parameter(&"half_size") != other.get_instance_shader_parameter(&"half_size"),
			"Simultaneous locks should share a shader but keep independent sizes")
	var stretch := Vector2.ONE * (2.0 / 3.0)
	other.tracked = true
	other.advance(camera, 0.016, true, false, stretch)
	_fail_unless(is_equal_approx(other.get_instance_shader_parameter(&"hud_scale"), stretch.y)
			and (other.position * stretch).is_equal_approx((camera.unproject_position(distant.hit_center()) * stretch).round()),
			"Scale the 720p icon while keeping its centre on whole pixels")
	other.release()
	other.free()
	distant.free()
	for distance in [5.0, 200.0]:
		drone.position.z = -distance
		marker.tracked = true
		hud._update_aim_lock_reticles(true, true, 0.016)
		var expected := Bracket.MAX_HALF if distance == 5.0 else Bracket.MIN_HALF
		_fail_unless(marker._half_px == expected, "Bound bracket size at %s m" % distance)
	drone.invulnerable = true
	drone.take_damage(1, Vector3.ZERO, true)
	_fail_unless(marker._hit_left == 0, "Blocked critical damage must not flash")
	drone.position.z = 10
	marker.tracked = true
	hud._update_aim_lock_reticles(true, true, 0.016)
	_fail_unless(not marker.visible, "No marker for a target behind the camera")
	drone.free()
	hud._update_aim_lock_reticles(true, false, Bracket.RELEASE_SEC)

	var tesla := AutoTeslaScript.new()
	view.add_child(tesla)
	var pill := SwarmPillScript.new()
	view.add_child(pill)
	pill.global_position = Vector3.FORWARD * 10
	tesla._recent_shots.record(pill)
	_fail_unless(marker.target == pill and hud._aim_reticle_pool.size() == 1, "Reuse the inactive slot")
	pill.take_damage(1)
	marker.tracked = true
	hud._update_aim_lock_reticles(true, false, 0.016)
	_fail_unless(marker.self_modulate == Color.WHITE and marker.get_instance_shader_parameter(&"cues") == Vector2.ONE,
			"Auto hits should flash white and kick the chevrons")
	var impact := marker._half_px
	marker.tracked = true
	hud._update_aim_lock_reticles(true, false, Bracket.HIT_SEC)
	marker.tracked = true
	hud._update_aim_lock_reticles(true, false, 0.016)
	_fail_unless(marker._half_px.x > impact.x and marker.self_modulate == Bracket.MINT, "Recover after hit twitch")
	var settled := marker._half_px
	pill.take_damage(1)
	marker.tracked = true
	marker.advance(camera, 0.016, false, true, Vector2.ONE)
	_fail_unless(marker._half_px == settled and marker.self_modulate == Color.WHITE
			and marker.get_instance_shader_parameter(&"cues") == Vector2.RIGHT,
			"Reduced motion keeps the full lock and hit color without moving the reticle")
	pill.free()
	hud._update_aim_lock_reticles(true, false, Bracket.RELEASE_SEC)

	# A new instant target can die and be freed before its first rendered frame.
	pill = SwarmPillScript.new()
	view.add_child(pill)
	pill.global_position = Vector3(3, 1, -18)
	tesla._recent_shots.record(pill)
	pill.take_damage(100, Vector3.ZERO, true)
	pill.free()
	hud._update_aim_lock_reticles(true, false, 0.016)
	_fail_unless(marker.visible and marker.self_modulate.is_equal_approx(Bracket.GOLD), "Lethal critical survives target deletion")
	var burst := marker._half_px
	hud._update_aim_lock_reticles(true, false, 0.09)
	_fail_unless(marker._half_px.x > burst.x and marker.modulate.a < 1.0, "Destroyed lock expands and fades")
	hud._update_aim_lock_reticles(true, false, 0.08)
	_fail_unless(not marker.visible and marker.target_id == 0, "Death animation releases the slot")
	view.free()


func _verify_lock_pixels() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(160, 80)
	# Keep lingering 3D shot effects out of the HUD comparison.
	view.disable_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	root.add_child(view)
	var camera := Camera3D.new()
	var target := Node3D.new()
	var marker := Bracket.new()
	view.add_child(camera)
	view.add_child(target)
	view.add_child(marker)
	target.position = Vector3.FORWARD * 100.0
	marker.acquire(target, true)
	marker.tracked = true
	marker.advance(camera, Bracket.LOCK_SEC * 0.5, true, false, Vector2.ONE)
	await RenderingServer.frame_post_draw
	var center := view.size / 2
	_fail_unless(view.get_texture().get_image().get_pixelv(center) == Color.WHITE,
			"The white centre dot should be visible while acquiring a lock")
	marker.tracked = true
	marker.advance(camera, Bracket.LOCK_SEC * 0.5, true, false, Vector2.ONE)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	# At the minimum 18 px radius, the chevrons settle 6 px beyond the tips.
	_fail_unless(image.get_pixelv(center) == Color.WHITE and image.get_pixelv(center + Vector2i(2, 0)).a == 0.0,
			"The centre dot should stay white and four pixels wide")
	_fail_unless(image.get_pixelv(center + Vector2i(9, 8)).a == 0.0, "The locked diamond should stay open")
	_fail_unless(image.get_pixelv(center + Vector2i(24, 0)).a > 0.9, "Chevrons should sit close to the tips")
	for y in range(2, 6):
		var edge := center + Vector2i(17 - y, y)
		var core := image.get_pixelv(edge).a
		_fail_unless(core > image.get_pixelv(edge + Vector2i.RIGHT).a and core > image.get_pixelv(edge + Vector2i.LEFT).a,
				"Lock should step by one HUD pixel at row %d" % y)
	marker.release()
	marker.acquire(target, false)
	marker.tracked = true
	marker.advance(camera, Bracket.LOCK_SEC, false, false, Vector2.ONE)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	_fail_unless(view.get_texture().get_image().get_data() == image.get_data(),
			"Always-on and manual locks should match pixel for pixel")
	view.free()


func _verify_terrain_cover() -> void:
	var ridge := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 6, 3)
	collider.shape = box
	ridge.add_child(collider)
	root.add_child(ridge)
	ridge.position = Vector3(-10, 0, 0)
	var hidden := _make_pill(Vector3(-20, 1, 0))
	var visible := _make_pill(Vector3(-22, 1, 6))
	hidden.set_physics_process(false)
	visible.set_physics_process(false)
	var origin := Vector3.UP
	await physics_frame
	await physics_frame
	_fail_unless(not WeaponTargeting.has_line_of_sight(origin, hidden), "Ridge should block a normal enemy")
	var hits := AutoShotgunScript.pills_in_cone(origin, Vector3.LEFT, 40.0, 0.5, [hidden, visible])
	_fail_unless(hits == [visible], "Shotgun spread should only damage exposed enemies")
	var targeting := WeaponTargeting.new()
	var scan := targeting.scan_for(self, origin, Vector3.LEFT)
	var rng := RandomNumberGenerator.new()
	for priority in [false, true]:
		if priority:
			hidden.add_to_group("laser_drone")
		for family in [&"rifle", &"shotgun", &"laser", &"tesla", &"rocket"]:
			_fail_unless(scan.pick(family, 40, false, rng) == visible, "Auto-fire through ridge: %s" % family)
			_fail_unless(scan.pick(family, 40, true) == visible, "Aimed through ridge: %s" % family)
	var high := targeting.scan_for(self, Vector3.UP * 10, Vector3.LEFT)
	_fail_unless(high.pick(&"laser", 40, false) == hidden, "New muzzle should see over the ridge")
	for weapon in [AutoRifleScript, AutoShotgunScript, AutoLaserScript, AutoTeslaScript, AutoRocketScript]:
		_fail_unless(
			weapon.preview_primary_target([hidden], origin, Vector3.LEFT, 40.0) == null,
			"Covered priority target should not trigger fire: %s" % weapon
		)
		_fail_unless(
			weapon.preview_primary_target([hidden, visible], origin, Vector3.LEFT, 40.0) == visible,
			"Prefer exposed target over covered priority target: %s" % weapon
		)
	_fail_unless(WeaponTargeting.has_line_of_sight(Vector3.UP * 10, hidden), "Clear shot above ridge")
	ridge.free()
	hidden.free()
	visible.free()


class PreviewWeapon extends Node:
	var lock: Node3D

	func preview_lock() -> Node3D:
		return lock


func _make_pill(pos: Vector3) -> SwarmPill:
	var pill: SwarmPill = SwarmPillScript.new()
	root.add_child(pill)
	pill.global_position = pos
	return pill


func _fail_unless(ok: bool, message: String) -> void:
	if ok:
		return
	push_error(message)
	_failed = true
