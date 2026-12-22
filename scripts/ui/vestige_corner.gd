extends CanvasLayer

## Run Vestige total. Stays visible while the upgrade menu pauses the game.

@onready var _count: Label = %Count
var _pulse: Tween


func _ready() -> void:
	var skin := preload("res://scripts/ui/flight_hud_style.gd")
	var panel := skin.plate(skin.GOLD)
	panel.border_width_right = 3
	$Cluster.draw.connect(func(): $Cluster.draw_style_box(panel, Rect2(Vector2.ZERO, $Cluster.size)))
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_bind_wallet")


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
