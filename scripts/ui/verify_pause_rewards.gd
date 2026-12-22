extends SceneTree

## godot --headless --script res://scripts/ui/verify_pause_rewards.gd
const PAUSE := preload("res://scenes/ui/pause_menu.tscn")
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
	state.queue_free()
	await process_frame
	await process_frame
	if not _failed:
		print("Pause reward verification passed.")
	quit(int(_failed))


func _labels(menu: PauseMenu) -> Dictionary:
	var result := {}
	for label in menu._report.find_children("*", "Label", true, false):
		result[label.text] = label
	return result
