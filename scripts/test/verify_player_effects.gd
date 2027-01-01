extends SceneTree

## Run with --headless --max-fps 60. Use the real rider, Jolt contacts and reward events.
const Effects := preload("res://scripts/player/player_effects.gd")
const RigScene := preload("res://scenes/player/player_rig.tscn")
const TowerScene := preload("res://scenes/world/upgrade_tower.tscn")
const CounterScene := preload("res://scenes/ui/vestige_corner.tscn")

var _world := Node3D.new()
var _state := RunUpgradeState.new()
var _wallet := VestigeWallet.new()
var _budget := DebrisBudget.new()
var _rig := RigScene.instantiate() as PlayerRig
var _counter := CounterScene.instantiate()
var _health: PlayerHealth
var _board: GliderPlayer
var _effects: Effects
var _heard: Array[StringName] = []
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _run() -> void:
	GameSettings.preferences["shake"] = true
	GameSettings.preferences["reduced"] = false
	root.add_child(_world)
	current_scene = _world
	for child in _rig.get_children():
		if child.name not in [&"Glider", &"PlayerHealth", &"PlayerEffects", &"GliderHUD", &"EnemyAudio"]:
			child.free()
	_rig.get_node("Glider/HoverboardAudio").free()
	for node in [_budget, _state, _wallet, _counter, _rig]:
		_world.add_child(node)
	_health = _rig.get_node("PlayerHealth")
	_rig.get_node("GliderHUD").set_process(false)
	_health.set_process(false)
	_board = _rig.get_glider()
	_effects = _rig.get_node("PlayerEffects")
	_effects._audio.cue_started.connect(func(key: StringName): _heard.append(key))
	await process_frame
	await process_frame
	_check(_effects._audio.bus == &"SFX", "Rider cues should respect SFX volume")
	await _verify_towers()
	await _verify_wall_feedback()
	await _verify_collect()
	await _verify_defense()
	await _verify_healing()
	await _verify_chain()
	await _verify_tesla()
	await _verify_scarabs()
	for key in _effects._audio.CLIPS:
		_check(key in _heard, "Cue never played: " + key)
		var clip := _effects._audio.CLIPS[key] as AudioStreamWAV
		_check(clip.get_length() > 0.2 and clip.loop_mode == AudioStreamWAV.LOOP_DISABLED,
			"Empty or looping clip: " + key)
	_state.combat_bonus.immunity = 1.0
	_board.end_run("verify")
	_check(not _effects._field.visible and not _effects._audio.playing, "Feedback survived run end")
	current_scene = null
	_world.free()
	# Allow the audio thread to retire stopped voices before exiting.
	await create_timer(0.12).timeout
	if not _failed:
		print("Player effects verification passed")
	quit(int(_failed))


func _verify_wall_feedback() -> void:
	var steel := _heard.count(&"steel_impact")
	var at := _board.global_position
	_board.wall_contact.emit(at, Vector3.RIGHT, 0.0, Vector3.FORWARD * 20.0, false)
	await process_frame
	_check(_effects._contacts.grind != null and _effects._contacts.grind.emitting and not _heard.has(&"rock_impact"),
			"Scrapes should throw sparks without a crash cue")
	_board.wall_contact.emit(at, Vector3.RIGHT, 30.0, Vector3.ZERO, false)
	await process_frame
	_check(_effects._contacts.chips != null and _effects._contacts.chips.emitting and _heard.count(&"rock_impact") == 1,
			"Heavy stone impact should scatter chips and sound once")
	_board.wall_contact.emit(at, Vector3.RIGHT, 30.0, Vector3.ZERO, true)
	await process_frame
	_check(_heard.count(&"steel_impact") == steel and _heard.count(&"rock_impact") == 1,
			"Tower contacts should leave the impact cue to tower_impact")


func _verify_towers() -> void:
	var tower := TowerScene.instantiate() as UpgradeTower
	_world.add_child(tower)
	var impacts: Array[float] = []
	_board.tower_impact.connect(func(_point, _normal, speed): impacts.append(speed))
	var counts: Array[int] = []
	for speed in [12.0, 55.0]:
		_board.teleport_to(Vector3(10, 0.75, 0), PlayerRig.SPAWN_YAW_WEST)
		_board.linear_velocity = Vector3.LEFT * speed
		for i in ceili(3.0 / speed * Engine.physics_ticks_per_second) + 3:
			await physics_frame
		counts.append(_effects._contacts.sparks.amount)
		_check(_effects._contacts.sparks.direction.x > 0.5, "Steel sparks should travel out of the surface")
		_check(_rig.get_follow_camera().get_impact_trauma() > 0.0, "Tower impact missed the camera")
	_check(impacts.size() == 2 and impacts[1] > impacts[0] and counts[1] > counts[0],
		"One hit per contact, scaled by approach speed")
	_check(_heard.count(&"steel_impact") == 2, "Repeated contact sounds")
	BonusTowerShield.ensure_on(tower)
	_board.teleport_to(Vector3(27, 0.75, 0), PlayerRig.SPAWN_YAW_WEST)
	_board.linear_velocity = Vector3.LEFT * 40.0
	for i in 22:
		await physics_frame
	_check(_board.global_position.x > 13.0 and impacts.size() == 2, "Shield counted as steel")
	_board.freeze = true
	# The tower menu moves the glider just before unpausing.
	paused = true
	_rig.teleport_in_front_of(tower.global_position)
	paused = false
	_check(_heard.count(&"departure") == 1, "Departure cue missing or triggered by an ordinary teleport")
	var dust := false
	for node in _world.get_children():
		if node is SandImpactDust and node.global_position.x > _board.global_position.x:
			dust = true
	_check(dust, "Departure should throw sand behind the new position")
	tower.free()


func _verify_collect() -> void:
	_wallet.add(3)
	var at := _board.global_position + Vector3.LEFT * 15.0
	VestigeDrop.try_from_corpse(self, at, _board.global_position, null, 1.0)
	_check(not _heard.has(&"vestige") and not _heard.has(&"vestige_drop"),
		"Tower payout or failed loot roll played Vestige audio")
	VestigeDrop.try_from_corpse(self, at, _board.global_position, null, 0.0)
	VestigeDrop.try_from_corpse(self, at, _board.global_position, null, 0.0)
	var drops := get_nodes_in_group(&"vestige_pickup")
	_check(drops.size() == 2 and _heard.count(&"vestige_drop") == 1,
		"Simultaneous Vestiges should share one drop chime")
	_check(_wallet.balance == 3 and not _heard.has(&"vestige") and not _effects._energy.visible,
		"A drop should not collect the Vestige")
	if drops.size() != 2:
		return
	var pickup := drops[0] as VestigePickup
	drops[1].discard()
	pickup._collect()
	pickup._collect()
	await process_frame
	await process_frame
	_check(_wallet.balance == 4 and _heard.count(&"vestige") == 1, "Vestige should collect once")
	_check(_counter.get_node("Cluster").scale.x > 1.0, "Pickup did not pulse the counter")
	_check(_effects._energy.visible, "Missing white absorption")
	await create_timer(0.4).timeout
	_check(not _effects._energy.visible and _counter.get_node("Cluster").scale == Vector2.ONE,
		"Pickup feedback should settle")


func _verify_defense() -> void:
	var bonus := _state.combat_bonus
	var hud := _rig.get_node("GliderHUD") as GliderHUD
	_state.keep_going_rewards.set_pool(0, PackedStringArray(["shield_bronze"]))
	_state.keep_going_rewards.keep_going(1, false)
	_state.pay_keep_going_arrival(2, false)
	_check(hud._upgrade_panel.visible and hud._temporary_rows.visible and not hud._permanent_rows.visible,
		"Shield alone should show only the temporary section")
	_health.take_damage(500)
	_check(not hud._upgrade_panel.visible, "The last shield charge should disappear on use")
	_check(_heard.count(&"shockwave") == 1 and _health.has_node("ShockwaveShieldWave"),
		"Shield discharge should start with the wave")
	bonus.powers[&"phantom"] = 100.0
	var before := _health.current
	_health.take_damage(2)
	_check(_health.current == before and _heard.count(&"phantom") == 1 and _effects._field.visible,
		"Dodge should phase without losing health")
	bonus.clear()
	bonus.activate(&"emergency_protocol", 0)
	_health.take_damage(1)
	await create_timer(0.35).timeout
	_health._process(0.35)
	bonus.powers[&"phantom"] = 100.0
	_health.take_damage(2)
	_check(_heard.count(&"phantom") == 1, "Blocked damage should not trigger a second dodge")
	_check(_health.current == before - 1 and _effects._field.visible and _heard.count(&"protocol_on") == 1,
		"Earlier dodge hid active immunity or a blocked hit retriggered it")
	_health._process(0.25)
	_check(not _effects._field.visible and _heard.count(&"protocol_off") == 1, "Immunity did not end")
	bonus.clear()


func _verify_healing() -> void:
	# Exercise the world-space bar even when the flight HUD hides the one on the glider.
	var bar := PlayerHealthBar.new()
	_world.add_child(bar)
	await process_frame
	await process_frame
	var fill := bar._fill.material_override as StandardMaterial3D
	var unit := SwarmPill.new()
	unit.position = _board.global_position + Vector3.LEFT * 8.0
	_world.add_child(unit)
	unit.set_physics_process(false)
	_state.permanent_bonuses[&"vampirism"] = 10
	var before := _health.current
	unit.take_damage(9, Vector3.ZERO, false, 0.0, &"rifle")
	_check(_effects._energy._ages.is_empty(), "Fractional healing created a trail")
	unit.take_damage(1, Vector3.ZERO, false, 0.0, &"rifle")
	var green := fill.albedo_color.g
	_check(_health.current == before + 1 and _effects._energy._sources == [unit.hit_center()],
		"Vampirism should travel from the wounded target")
	await create_timer(0.45).timeout
	_check(not _effects._energy.visible and fill.albedo_color.g < green, "Healing glow should fade")
	_state.health_regen_per_sec = 1.0
	_health._regen_lockout = 0.0
	_health._process(1.0)
	_check(_health.current == before + 2 and fill.albedo_color.g >= green and not _effects._energy.visible,
		"Health regeneration should pulse the bar without a Vampirism trail")
	_state.health_regen_per_sec = 0.0
	_health.reset_full()
	_state.apply_vampirism(20, unit)
	_check(_effects._energy._ages.is_empty(), "Full health should not drain energy")
	bar.free()
	unit.free()
	_state.permanent_bonuses.clear()


func _verify_chain() -> void:
	var bonus := _state.combat_bonus
	bonus.activate(&"chain_reaction", 2)
	for i in 15:
		bonus.on_kill(self, _board.global_position + Vector3.LEFT * (5 + i), &"rifle", 20)
	await process_frame
	await process_frame
	_check(_heard.count(&"chain_reaction") == 1, "Simultaneous blasts need one grouped sound")
	await create_timer(0.15).timeout
	bonus.on_kill(self, _board.global_position, &"rifle", 20)
	await process_frame
	await process_frame
	_check(_heard.count(&"chain_reaction") == 2, "A subsequent chain should play again")
	bonus.on_kill(self, _board.global_position + Vector3.LEFT * 200.0, &"rifle", 20)
	await create_timer(0.15).timeout
	_check(_heard.count(&"chain_reaction") == 2, "Distant explosions should stay silent")
	bonus.clear()


func _verify_tesla() -> void:
	var enemy := SwarmPill.new()
	enemy._max_health = 200
	_world.add_child(enemy)
	enemy.set_physics_process(false)
	var tesla := AutoTesla.new()
	_rig.add_child(tesla)
	tesla._hurt(enemy, 0.0, 0.0)
	tesla._hurt(enemy, 0.0, 0.0)
	_check(get_node_count_in_group(&"tesla_stun_arcs") == 1, "Refreshing a stun should reuse the arcs")
	TeslaStrike.spawn(self, enemy.hit_center())
	TeslaStrike.spawn_link(self, Vector3.RIGHT * 5.0, enemy.hit_center())
	var sparks: Array[CPUParticles3D] = []
	for node in _world.get_children():
		if node is CPUParticles3D:
			sparks.append(node)
	await create_timer(0.19).timeout
	_check(sparks.size() == 2 and is_instance_valid(sparks[0]) and is_instance_valid(sparks[1]),
		"Primary and link sparks should outlive their bolts")
	for node in _world.get_children():
		_check(not node is TeslaStrike, "A Tesla bolt lingered with its sparks")
	_check(enemy.has_node("TeslaStun"), "Stun arcs ended with the bolt")
	enemy._stun_left = 0.0
	await create_timer(0.22).timeout
	_check(not enemy.has_node("TeslaStun"), "Stun arcs remained after recovery")
	for emitter in sparks:
		_check(not is_instance_valid(emitter), "Tesla spark emitter leaked")
	GameSettings.preferences["reduced"] = true
	tesla._hurt(enemy, 0.0, 0.0)
	var arcs := enemy.get_node("TeslaStun") as MultiMeshInstance3D
	_check(arcs.multimesh.visible_instance_count == 10, "Reduced effects should use a single arc")
	enemy.free()
	_check(get_node_count_in_group(&"tesla_stun_arcs") == 0, "Arc outlived its enemy")
	GameSettings.preferences["reduced"] = false


func _verify_scarabs() -> void:
	for i in 30:
		var scarab := NightScarab.new()
		_world.add_child(scarab)
		scarab.take_damage(100)
	_check(_budget.scarab_bursts.active == _budget.scarab_bursts.limit, "Missing scarab dissolve cap")
	await create_timer(0.7).timeout
	_check(_budget.scarab_bursts.active == 0, "Scarab bursts did not return to the pool")
