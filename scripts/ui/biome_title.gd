extends Control

## The compass label and the arrival share a clock so the new region cannot
## appear before its title. The small location line is for playtesting.
const Style := preload("res://scripts/ui/flight_hud_style.gd")
const ARRIVAL := preload("res://assets/audio/ui/biome_arrival.wav")
const PLACES := {
	"Dunes": ["Olympia Undae", "Abalos Undae"],
	"Badlands": ["Cydonia Mensae", "Aeolis Mensae"],
	"Canyons": ["Valles Marineris", "Candor Chasma"],
	"Salt Flats": ["Terra Sirenum", "Meridiani Planum"],
	"Fractures": ["Noctis Labyrinthus", "Cerberus Fossae"],
}
const SETTLE_SEC := 0.35
const LEAVE_DELAY := 0.055
const LEAVE_FADE := 0.23
const RETURN_DELAY := 0.10
const RETURN_FADE := 0.45
const FADE_IN := 0.48
const FADE_OUT := 2.55
const DURATION := 3.45
const COMPASS_TOP := 35.0
const LOCATION_PX := 16
const TITLE_PX := 80
const CAPTION_PX := 19

var side_inset := 0.0:
	set(value):
		side_inset = value
		queue_redraw()

var location := PackedStringArray()
var place := ""
var announcing := false
var _sample := PackedStringArray()
var _visit := 0
var _dwell := 0.0
var _elapsed := 0.0
var _label_level := 1.0
var _factor := 1.0
var _reduced := false
var _font := FontVariation.new()
var _caption := FontVariation.new()
var _shadow := GradientTexture2D.new()
@onready var _chime := AudioStreamPlayer.new()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_font.base_font = Style.FONT
	_font.set_spacing(TextServer.SPACING_GLYPH, 7)
	_font.set_spacing(TextServer.SPACING_SPACE, 4)
	_caption.base_font = Style.FONT
	_caption.set_spacing(TextServer.SPACING_GLYPH, 4)
	_shadow.fill = GradientTexture2D.FILL_RADIAL
	_shadow.fill_from = Vector2(0.5, 0.5)
	_shadow.fill_to = Vector2(1.0, 0.5)
	_shadow.gradient = Gradient.new()
	_shadow.gradient.offsets = PackedFloat32Array([0, 0.4, 1])
	_shadow.gradient.colors = PackedColorArray([Color("10172972"), Color("1117284f"), Color("11172800")])
	_chime.name = "BiomeArrival"
	_chime.stream = ARRIVAL
	_chime.bus = &"UI"
	_chime.volume_db = -9.0
	add_child(_chime)
	resized.connect(queue_redraw)
	reset()


func preferences(factor: float, reduced: bool) -> void:
	_factor = factor
	_reduced = reduced
	queue_redraw()


func reset() -> void:
	_chime.stop()
	location = PackedStringArray()
	_sample = PackedStringArray()
	_dwell = 0.0
	_elapsed = 0.0
	place = ""
	announcing = false
	_label_level = 1.0
	self_modulate.a = 1.0
	set_process(false)
	hide()


func observe(names: PackedStringArray, visit := 0) -> void:
	if names == _sample:
		return
	if names.size() != 2:
		reset()
		return
	if _sample.is_empty() or _sample[0] != names[0]:
		_dwell = 0.0
	_sample = names
	_visit = visit
	# Spawning, retrying and changing subregions never play an arrival.
	if location.is_empty() or names[0] == location[0]:
		location = names
		show()
		queue_redraw()
	set_process(announcing or names[0] != location[0] or (OS.is_debug_build() and _label_level < 1.0))


func _arrive() -> void:
	location = _sample
	var names: Array = PLACES.get(location[0], [location[0]])
	place = names[_visit % names.size()]
	announcing = true
	_label_level = 0.0
	_elapsed = 0.0
	_chime.play()
	queue_redraw()


func _process(delta: float) -> void:
	# Fade the old label while confirming a crossing. If the rider turns back,
	# reverse the fade from its current opacity without changing the name.
	if _sample[0] != location[0]:
		_dwell += delta
		if _dwell >= SETTLE_SEC:
			_arrive()
		elif not announcing:
			if _dwell > LEAVE_DELAY:
				_label_level = move_toward(_label_level, 0.0, delta / LEAVE_FADE)
				self_modulate.a = smoothstep(0.0, 1.0, _label_level)
			return

	if announcing:
		_elapsed += delta
		self_modulate.a = smoothstep(0.0, FADE_IN, _elapsed) * (1.0 - smoothstep(FADE_OUT, DURATION, _elapsed))
		if _elapsed >= DURATION:
			announcing = false
			queue_redraw()
			set_process(OS.is_debug_build() or _sample[0] != location[0])
		elif not _reduced and _elapsed <= 0.8:
			queue_redraw()
		return

	if _elapsed >= DURATION:
		_elapsed += delta
		if _elapsed < DURATION + RETURN_DELAY:
			return
		_elapsed = 0.0
	_label_level = move_toward(_label_level, 1.0, delta / RETURN_FADE)
	self_modulate.a = smoothstep(0.0, 1.0, _label_level)
	set_process(_label_level < 1.0)


func _draw() -> void:
	var unit := minf(size.x / 1280.0, size.y / 720.0)
	if announcing:
		_draw_arrival(unit)
	elif OS.is_debug_build() and not location.is_empty():
		_draw_location(unit)


func _draw_location(unit: float) -> void:
	draw_set_transform(Vector2(size.x * 0.5, COMPASS_TOP * unit), 0.0, Vector2.ONE * unit * _factor)
	var biome := location[0].to_upper()
	var region := location[1].to_upper()
	var left := _width(Style.FONT, biome, LOCATION_PX)
	var right := _width(Style.FONT, region, LOCATION_PX)
	var divider := Vector2((left - right) * 0.5, 42.5)
	var at := Vector2(divider.x - 12.0 - left, 48)
	Style.instrument(self, at + Vector2.DOWN, biome, LOCATION_PX, Color("091426a0"))
	Style.instrument(self, at, biome, LOCATION_PX, Color("ffdb91"))
	at.x = divider.x + 12.0
	Style.instrument(self, at + Vector2.DOWN, region, LOCATION_PX, Color("091426a0"))
	Style.instrument(self, at, region, LOCATION_PX, Color("fff9e9"))
	_diamond(divider, 3.3, Color("88ebff"), 1.1)


func _width(font: Font, text: String, px: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


func _diamond(at: Vector2, r: float, ink: Color, weight: float) -> void:
	draw_polyline(PackedVector2Array([at + Vector2.UP * r, at + Vector2.RIGHT * r,
			at + Vector2.DOWN * r, at + Vector2.LEFT * r, at + Vector2.UP * r]), ink, weight, true)


func _text(font: Font, text: String, px: int, at: Vector2, ink: Color, line: int, offset: float) -> void:
	draw_string_outline(font, at + Vector2.DOWN * offset, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			px, line, Color("091426", ink.a * 0.58), TextServer.JUSTIFICATION_NONE,
			TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink,
			TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)


func _draw_arrival(unit: float) -> void:
	var rows := PackedStringArray([place.to_upper()])
	var width := _width(_font, rows[0], TITLE_PX)
	var safe := maxf(size.x * 0.16, size.x - 2.0 * (side_inset + 33.0 * unit))
	var room := minf(safe, 439.0 * unit)
	# At large HUD sizes, wrap the place name between words before shrinking it.
	if room < width * 0.44 * unit:
		rows = rows[0].split(" ", false, 1)
		width = 0.0
		for row in rows:
			width = maxf(width, _width(_font, row, TITLE_PX))
	var fit := minf(unit * 0.60 * clampf(_factor, 0.90, 1.12), room / width)
	var reveal := 1.0 if _reduced else smoothstep(0.0, 0.76, _elapsed)
	var center := size * Vector2(0.5, 0.274) + Vector2.DOWN * ((1.0 - reveal) * 5.0 * unit)
	var extra := (rows.size() - 1) * 37.0
	draw_set_transform(center, 0, Vector2.ONE * fit)
	var half := width * 0.5 + 194.0
	draw_texture_rect(_shadow, Rect2(-half, -118.0 - extra, half * 2, 281 + extra * 2), false)
	for i in rows.size():
		var row_width := _width(_font, rows[i], TITLE_PX)
		var at := Vector2((7.0 - row_width) * 0.5, 22.0 - extra + i * 74.0)
		_text(_font, rows[i], TITLE_PX, at, Style.WHITE, 4, 2.0)

	var caption := location[0].to_upper()
	var span := _width(_caption, caption, CAPTION_PX)
	var scale_y := minf(unit * clampf(_factor, 0.9, 1.13), room / (span + 64.0))
	var below := center + Vector2.DOWN * ((22.0 + extra) * fit + 21.0 * scale_y)
	draw_set_transform(below, 0, Vector2.ONE * scale_y)
	var gold := Color(Style.GOLD, 1.0 if _reduced else smoothstep(0.10, 0.56, _elapsed))
	_text(_caption, caption, CAPTION_PX, Vector2((4.0 - span) * 0.5, 6.0), gold, 3, 1.0)
	for side in [-1, 1]:
		var along := Vector2(side, 0)
		var mark := along * (span * 0.5 + 16.0)
		var start := mark + along * 4.0
		var end := along * maxf(span * 0.5 + 31.0, width * fit * 0.49 / scale_y)
		draw_polyline_colors(PackedVector2Array([start, start.lerp(end, 0.15 + 0.85 * reveal)]),
				PackedColorArray([gold, Color(Style.GOLD, 0)]), 1.25, true)
		_diamond(mark, 3.5, gold, 1.30)
