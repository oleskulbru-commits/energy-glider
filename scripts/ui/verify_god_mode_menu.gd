extends SceneTree

const RunUpgradeStateScript = preload("res://scripts/game/run_upgrade_state.gd")
const UpgradeCatalogScript = preload("res://scripts/game/upgrade_catalog.gd")
const GodModeMenuScript = preload("res://scripts/ui/god_mode_menu.gd")
const GodModeMenuScene = preload("res://scenes/ui/god_mode_menu.tscn")

var _failed := false


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_verify_percent_clamps()
	_verify_apply_loadout()
	_verify_weapon_cap()
	await _verify_toggle_checkmark_from_signal()
	if _failed:
		quit(1)
		return
	print("God mode menu verification passed.")
	quit(0)


func _verify_percent_clamps() -> void:
	_fail_unless(
		UpgradeCatalogScript.clamp_god_mode_percent(UpgradeCatalogScript.FAMILY_GLIDE, 80) == 50,
		"Glide percent should clamp to 50"
	)
	_fail_unless(
		UpgradeCatalogScript.clamp_god_mode_percent(UpgradeCatalogScript.FAMILY_CRIT, 150) == 100,
		"Crit percent should clamp to 100"
	)
	_fail_unless(
		UpgradeCatalogScript.clamp_god_mode_percent(
			UpgradeCatalogScript.FAMILY_ATTACK_SPEED, 95
		) == 80,
		"Attack speed percent should clamp to 80"
	)
	_fail_unless(
		UpgradeCatalogScript.clamp_god_mode_percent(
			UpgradeCatalogScript.FAMILY_PROJECTILE_SPEED, 120
		) == 80,
		"Projectile speed percent should clamp to 80"
	)
	_fail_unless(
		is_equal_approx(
			UpgradeCatalogScript.god_mode_percent_to_fraction(
				UpgradeCatalogScript.FAMILY_ATTACK_SPEED, 15
			),
			0.15
		),
		"Attack speed percent should convert to 0.15 fraction"
	)


func _verify_apply_loadout() -> void:
	var state := RunUpgradeStateScript.new()
	root.add_child(state)
	var weapons := PackedStringArray(["rifle", "laser", "rocket"])
	var stats := {
		UpgradeCatalogScript.FAMILY_PROJECTILE: 4,
		UpgradeCatalogScript.FAMILY_ATTACK_SPEED: 15,
	}
	state.apply_god_mode_loadout(weapons, stats)
	_fail_unless(state.owned_weapon_count() == 3, "God mode should grant three weapons")
	_fail_unless(state.extra_projectiles == 4, "God mode should set four extra projectiles")
	_fail_unless(
		is_equal_approx(state.attack_speed_reduction, 0.15),
		"God mode should set attack speed reduction from percent input"
	)
	state.queue_free()


func _verify_toggle_checkmark_from_signal() -> void:
	var menu: GodModeMenuScript = GodModeMenuScene.instantiate() as GodModeMenuScript
	root.add_child(menu)
	await process_frame
	menu.open()
	var picker := menu._tower_picker
	_fail_unless(picker.get_selected_id() == 0, "Normal start should be the default")
	_fail_unless(picker.item_count == LevelRunGenerator.SEGMENT_COUNT + 41, "Include all towers and Causeway layouts")
	_fail_unless(picker.get_item_id(1) == GodModeMenu.CAUSEWAY_START, "Causeway shortcut")
	picker.select(picker.item_count - 1)
	_fail_unless(picker.get_selected_id() == LevelRunGenerator.SEGMENT_COUNT, "Last tower should be selectable")
	var weapon_rows: VBoxContainer = menu.get_node("%WeaponRows")
	var upgrade_rows: VBoxContainer = menu.get_node("%UpgradeRows")
	_fail_unless(weapon_rows.get_child_count() > 0, "God mode should build weapon rows")
	_fail_unless(upgrade_rows.get_child_count() > 0, "God mode should build upgrade rows")
	if _failed:
		menu.queue_free()
		return
	var weapon_check: Button = weapon_rows.get_child(0).get_child(0)
	weapon_check.button_pressed = true
	_fail_unless(weapon_check.text == "✓", "Toggling a weapon should draw a checkmark")
	weapon_check.button_pressed = false
	_fail_unless(weapon_check.text == "", "Untoggling a weapon should clear the checkmark")
	var upgrade_check: Button = upgrade_rows.get_child(0).get_child(0)
	upgrade_check.button_pressed = true
	_fail_unless(upgrade_check.text == "✓", "Toggling an upgrade should draw a checkmark")
	upgrade_check.button_pressed = false
	_fail_unless(upgrade_check.text == "", "Untoggling an upgrade should clear the checkmark")
	var spin := upgrade_rows.get_child(0).get_child(3) as SpinBox
	_fail_unless(spin.editable, "Unchecked upgrades must allow immediate adjustment")
	spin.value = 2
	_fail_unless(upgrade_check.button_pressed, "Changing the value should enable the upgrade")
	upgrade_check.button_pressed = false
	_fail_unless(menu._collect_enabled_stats().is_empty(), "Unchecked values should not apply")
	spin.value -= 1
	_fail_unless(upgrade_check.button_pressed, "Decreasing a value should re-enable the upgrade")
	menu.close()
	menu.open()
	_fail_unless(picker.get_selected_id() == 0, "Reopening should reset the tower")
	_fail_unless(not upgrade_check.button_pressed and spin.value == 0, "Reopening should clear upgrades")
	menu.queue_free()


func _verify_weapon_cap() -> void:
	var state := RunUpgradeStateScript.new()
	root.add_child(state)
	var weapons := PackedStringArray([
		"rifle", "laser", "tesla", "rocket", "shotgun"
	])
	state.apply_god_mode_loadout(weapons, {})
	_fail_unless(
		state.owned_weapon_count() == UpgradeCatalogScript.MAX_OWNED_WEAPONS,
		"God mode should cap granted weapons at four"
	)
	state.queue_free()


func _fail_unless(condition: bool, message: String) -> void:
	if condition:
		return
	_failed = true
	push_error(message)
