extends RefCounted

## Each column of the HUD sheet pairs an ivory silhouette with its firing effect.
const Style := preload("res://scripts/ui/flight_hud_style.gd")
const SYMBOLS := preload("res://assets/ui/weapon_symbols.svg")
const COLUMNS := {
	UpgradeCatalog.FAMILY_RIFLE: 0,
	UpgradeCatalog.FAMILY_SHOTGUN: 1,
	UpgradeCatalog.FAMILY_ROCKET: 2,
	UpgradeCatalog.FAMILY_LASER: 3,
	UpgradeCatalog.FAMILY_TESLA: 4,
}
const ICON_RECT := Rect2(0, -15, 60, 30)
const SLOT := Vector2(128, 42)

var label: String
var symbol := Rect2()
var accent := Color.WHITE


func _init(family: StringName, level: int) -> void:
	label = "LVL %d" % level
	if not COLUMNS.has(family):
		label = "%s  %s" % [String(family).left(4).to_upper(), label]
		return
	var cell := SYMBOLS.get_size() / Vector2(COLUMNS.size(), 2)
	symbol = Rect2(Vector2(COLUMNS[family] * cell.x, 0), cell)
	var tier := UpgradeCatalog.rarity_for_weapon_level(level)
	accent = UpgradeCatalog.rarity_color(UpgradeCatalog.make_id(family, tier)).lightened(0.18)


func draw(canvas: CanvasItem) -> void:
	var text_x := 0.0
	if symbol.has_area():
		canvas.draw_texture_rect_region(SYMBOLS, ICON_RECT, symbol)
		var effect := Rect2(symbol.position.x, symbol.size.y, symbol.size.x, symbol.size.y)
		canvas.draw_texture_rect_region(SYMBOLS, ICON_RECT, effect, accent)
		text_x = ICON_RECT.end.x + 5.0
	Style.instrument(canvas, Vector2(text_x, 7), label, 20, Style.GOLD)
