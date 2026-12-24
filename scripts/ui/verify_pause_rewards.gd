extends SceneTree

## godot --headless --script res://scripts/ui/verify_pause_rewards.gd
const PAUSE := preload("res://scenes/ui/pause_menu.tscn")
const HUD := preload("res://scenes/ui/glider_hud.tscn")
const HEADER := "PERMANENT RUN REWARDS"

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _run() -> void:
	var state := RunUpgradeState.new()
	var menu := PAUSE.instantiate() as PauseMenu
	root.add_child(state)
	root.add_child(menu)
	state.permanent_bonuses[&"critical_eye"] = 3
	menu._populate_report()
	_check(not _labels(menu).has(HEADER), "Crit alone must not produce an empty rewards section")

	var totals := {&"vampirism": 8, &"giant_slayer": 15, &"first_strike": 10,
		&"finisher": 5, &"field_medic": 20, &"eternal_summer": 30}
	for id in totals:
		state.permanent_bonuses[id] = totals[id]
	menu._populate_report()
	var labels := _labels(menu)
	_check(labels.has(HEADER) and not labels.has("Critical Eye"), "Show rewards without duplicating crit")
	for id in totals:
		var label := labels.get(String(id).capitalize()) as Label
		_check(label != null, "Missing reward " + String(id))
		if label != null:
			var row := label.get_parent()
			var icon := row.get_child(0) as TextureRect
			var value := row.get_child(-1) as Label
			_check(icon != null and icon.texture == state.keep_going_rewards.icon_for(id), "Wrong icon for " + String(id))
			_check(value != null and value.text == "+%d%%" % totals[id], "Wrong stacked total for " + String(id))
	state.reset_run()
	menu._populate_report()
	_check(not _labels(menu).has(HEADER), "Reset must clear rewards")
	menu.queue_free()
	await _verify_flight_rewards(state)
	state.queue_free()
	await process_frame
	await process_frame
	if not _failed:
		print("Pause and flight reward verification passed.")
	quit(int(_failed))


func _verify_flight_rewards(state: RunUpgradeState) -> void:
	var hud := HUD.instantiate() as GliderHUD
	root.add_child(hud)
	await process_frame
	var panel := hud._upgrade_panel
	_check(not panel.visible, "Empty upgrade panel should be hidden")
	state._offers[1] = PackedStringArray(["damage_common", "damage_common", "hp_regen_rare"])
	for slot in 3:
		state.pick_offer(1, slot)
	_check(panel.visible and hud.get_node("%PermanentTitle").visible
		and not hud.get_node("%TemporaryTitle").visible, "Permanent upgrades need no temporary effect")
	var labels := _row_text(hud._permanent_rows)
	_check(labels.size() == 2 and labels.has("Damage +8%") and labels.has("HP Regen +1.5/3s"),
		"Wrong stacked stat or regen period: %s" % str(labels))

	var rewards: KeepGoingRewards = state.keep_going_rewards
	var tower := 1
	for id in ["finisher", "finisher", "critical_eye", "double_trouble"]:
		rewards.set_pool(rewards.streak(), PackedStringArray([id]))
		rewards.keep_going(tower, false)
		tower += 1
		state.pay_keep_going_arrival(tower, false)
	labels = _row_text(hud._permanent_rows)
	_check(labels.size() == 4 and labels.has("Finisher +15%") and labels.has("Crit +3%"),
		"Run rewards should stack and count Critical Eye only once")
	_check(hud.get_node("%TemporaryTitle").visible and _row_text(hud._temporary_rows).size() == 1,
		"Show active temporary effects alongside permanent upgrades")
	state.pay_keep_going_arrival(tower + 1, false)
	_check(_row_text(hud._temporary_rows)[0].ends_with("2 levels"), "Temporary duration did not advance")
	state.pay_keep_going_arrival(tower + 2, false)
	state.pay_keep_going_arrival(tower + 3, false)
	_check(not hud._temporary_rows.visible and panel.visible, "Expiring effects hid permanent upgrades")

	var stats := {}
	for family in UpgradeCatalog.eligible_shop_families(true, true, true, true):
		if not UpgradeCatalog.is_weapon_family(family):
			stats[family] = 10
	state.apply_god_mode_loadout(PackedStringArray(["rifle", "laser", "tesla", "rocket"]), stats)
	hud._outpost_board_label.text = "NW  760 m\nNE  1.3 km\nE  2.9 km"
	hud._outpost_board.show()
	for percent in [90, 100, 140]:
		GameSettings.preferences["hud_size"] = percent
		hud.apply_preferences()
		for frame in 4:
			await process_frame
		var rect := panel.get_global_rect()
		var board := hud._outpost_board.get_global_rect()
		_check(hud._permanent_rows.columns == 2 and rect.position.y > board.end.y
			and rect.end.y < hud._sail_chip.position.y and absf(rect.end.x - board.end.x) < 1.0,
			"Upgrade panel must fit between outposts and landing at %d%%" % percent)
	state._on_player_died(Vector3.ZERO)
	_check(panel.visible and _row_text(hud._permanent_rows).has("Finisher +15%"), "Death lost permanent rewards")
	state.reset_run()
	_check(not panel.visible, "New game left stale upgrades")
	hud.queue_free()


func _row_text(rows: Container) -> PackedStringArray:
	var result := PackedStringArray()
	for row in rows.get_children():
		if row.visible:
			_check(row.get_child(0).texture != null, "Missing upgrade icon")
			result.append(row.get_child(1).text)
	return result


func _labels(menu: PauseMenu) -> Dictionary:
	var result := {}
	for label in menu._report.find_children("*", "Label", true, false):
		result[label.text] = label
	return result
