class_name MenuAudioPlayer
extends Node

## Keep menu feedback alive through pauses, scene changes and the transfer of
## the weapon picker from the title screen into the game viewport.
signal cue_started(cue: StringName, bus: StringName)

const Pad := preload("res://scripts/input/controller_input.gd")
const DIR := "res://assets/audio/ui/"
const CLIPS := {
	&"focus": preload(DIR + "focus.wav"),
	&"select": preload(DIR + "select.wav"),
	&"confirm": preload(DIR + "confirm.wav"),
	&"back": preload(DIR + "back.wav"),
	&"invalid": preload(DIR + "invalid.wav"),
	&"toggle": preload(DIR + "toggle.wav"),
	&"open": preload(DIR + "open.wav"),
	&"close": preload(DIR + "close.wav"),
	&"pause": preload(DIR + "pause.wav"),
	&"resume": preload(DIR + "resume.wav"),
	&"retry": preload(DIR + "retry.wav"),
	&"volume": preload(DIR + "volume.wav"),
	&"equip": preload(DIR + "equip.wav"),
}
const NAVIGATION := [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev"]
const FOCUS_INTERVAL_MS := 90

@onready var _tick := _player("Focus")
@onready var _action := _player("Action")
@onready var _transition := _player("Transition")
@onready var _weapon := _player("Loadout")
@onready var _preview := _player("Volume")
var _next_focus_ms := 0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS


func _player(label: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = label
	player.bus = &"UI"
	player.volume_db = -6.0
	add_child(player)
	return player


func watch(button: BaseButton, pressed_cue: StringName = &"") -> void:
	button.mouse_entered.connect(_focus.bind(button))
	button.focus_entered.connect(navigation_focus.bind(button))
	if pressed_cue != &"":
		button.pressed.connect(play.bind(pressed_cue))


func navigation_focus(control: Control) -> void:
	# Opening a menu, clicking and restoring a previous selection also grab focus.
	for action in NAVIGATION:
		if Input.is_action_pressed(action):
			_focus(control, Pad.device >= 0)
			return


func _focus(control: Control, pad_step := false) -> void:
	if (control is BaseButton and control.disabled) or not control.is_visible_in_tree() or not control.can_process():
		return
	var now := Time.get_ticks_msec()
	# Each D-pad step should sound even when two taps fall inside the mouse hover cooldown.
	if not pad_step and now < _next_focus_ms:
		return
	_next_focus_ms = now + FOCUS_INTERVAL_MS
	_start(_tick, &"focus")


func play(cue: StringName) -> void:
	_next_focus_ms = Time.get_ticks_msec() + FOCUS_INTERVAL_MS
	match cue:
		&"equip":
			_start(_weapon, cue)
		&"open", &"close", &"pause", &"resume", &"retry":
			_start(_transition, cue)
		_:
			if cue == &"back":
				_weapon.stop()
			_start(_action, cue)


func preview_volume(bus: StringName) -> void:
	_preview.stop()
	_preview.bus = bus
	_start(_preview, &"volume")


func _start(player: AudioStreamPlayer, cue: StringName) -> void:
	player.stream = CLIPS[cue]
	player.play()
	cue_started.emit(cue, player.bus)
