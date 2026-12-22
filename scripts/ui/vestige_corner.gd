extends CanvasLayer

## Run Vestige total. Stays visible while the upgrade menu pauses the game.

@onready var _count: Label = %Count
var _pulse: Tween


func _ready() -> void:
	add_to_group("preferences_listener")
	get_viewport().size_changed.connect(apply_preferences)
	apply_preferences()
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_bind_wallet")


func apply_preferences() -> void:
	var screen := get_viewport().get_visible_rect().size
	var unit := minf(screen.x / 1280.0, screen.y / 720.0)
	var factor := float(GameSettings.preferences.get("hud_size", 100)) / 100.0
	var cluster := $Cluster as HBoxContainer
	cluster.alignment = BoxContainer.ALIGNMENT_END
	cluster.offset_right = -38.0 * unit
	cluster.offset_left = cluster.offset_right - 240.0 * unit * factor
	cluster.offset_top = 50.0 * unit - 25.0 * unit * factor
	cluster.offset_bottom = cluster.offset_top + 50.0 * unit * factor
	$Cluster/Title.add_theme_font_size_override("font_size", roundi(19 * unit * factor))
	_count.add_theme_font_size_override("font_size", roundi(32 * unit * factor))
	$Cluster/Icon.custom_minimum_size = Vector2(44, 43) * unit * factor


func _bind_wallet() -> void:
	var wallet := get_tree().get_first_node_in_group("vestige_wallet")
	if wallet == null:
		_set_count(0)
		return
	if wallet.has_signal("balance_changed") and not wallet.balance_changed.is_connected(_set_count):
		wallet.balance_changed.connect(_set_count)
	wallet.pickup_collected.connect(_pulse_pickup)
	if wallet.has_method("get_balance"):
		_set_count(int(wallet.get_balance()))


func _set_count(balance: int) -> void:
	if _count != null:
		_count.text = str(balance)


func _pulse_pickup() -> void:
	if _pulse:
		_pulse.kill()
	var cluster := $Cluster as Control
	cluster.pivot_offset = cluster.size * 0.5
	cluster.scale = Vector2.ONE * (1.0 if GameSettings.preferences.get("reduced", false) else 1.09)
	cluster.modulate = Color(1.24, 1.32, 1.48)
	_pulse = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pulse.tween_property(cluster, "scale", Vector2.ONE, 0.26)
	_pulse.tween_property(cluster, "modulate", Color.WHITE, 0.32)
