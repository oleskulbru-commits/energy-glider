extends Node

## The loose core has a positional hum. Contact stays with the rider, while
## integrity loss plays with the countdown on the death screen.
const DIR := "res://assets/audio/eon/"
const FIELDS := [
	preload(DIR + "field_100.wav"),
	preload(DIR + "field_66.wav"),
	preload(DIR + "field_32.wav"),
]
const PICKUPS := [
	preload(DIR + "pickup_activation.wav"),
	preload(DIR + "recovery_66.wav"),
	preload(DIR + "recovery_32.wav"),
]
const DROP := preload(DIR + "drop.wav")
const LOSSES := [
	preload(DIR + "loss_66.wav"),
	preload(DIR + "loss_32.wav"),
	preload(DIR + "collapse.wav"),
]
const FAR_DISTANCE := 80.0
# Restore the audition level after the 3D player's equal-power centre pan.
const FIELD_GAIN := sqrt(2.0)

@onready var _director := $"../EonDirector" as EonDirector
@onready var _board := $"../PlayerRig/Glider" as GliderPlayer
@onready var _field := AudioStreamPlayer3D.new()
@onready var _contact := AudioStreamPlayer.new()
@onready var _result := AudioStreamPlayer.new()
var _carrying := false


func _ready() -> void:
	set_process(false)
	_field.name = "Field"
	_field.bus = &"SFX"
	_field.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	_field.attenuation_filter_db = 0.0
	_field.volume_linear = 0.0
	add_child(_field)
	_contact.name = "Contact"
	_contact.bus = &"SFX"
	add_child(_contact)
	_result.name = "Integrity"
	_result.bus = &"UI"
	_result.volume_db = -4.0
	add_child(_result)
	_director.eon_spawned.connect(_locate)
	_director.attempt_started.connect(_retry)
	_director.eon_collected.connect(_collect)
	_director.integrity_changed.connect(_damage)
	_director.player_died.connect(_death_screen)


func _stage() -> int:
	var lost := EonDirector.INTEGRITY_START - _director.integrity
	return ceili(float(lost) / EonDirector.INTEGRITY_LOSS_PER_DEATH)


func _locate(point: Vector3) -> void:
	_field.stop()
	_field.volume_linear = 0.0
	if _director.integrity <= 0:
		set_process(false)
		return
	_field.global_position = point
	_field.stream = FIELDS[_stage()]
	set_process(true)


func _retry() -> void:
	_contact.stop()
	_result.stop()
	_carrying = false
	# A death on the way back damages the existing core without respawning it.
	_locate(_director.get_eon_position())


func _process(delta: float) -> void:
	var seeking := not _carrying and not _board.is_run_ended()
	var gain := 0.0
	if seeking:
		var distance := MathUtil.horizontal_distance(_board.global_position, _field.global_position)
		if distance >= FAR_DISTANCE and not _field.playing:
			return
		gain = FIELD_GAIN * (1.0 - smoothstep(EonPickup.PICKUP_RADIUS_M, FAR_DISTANCE, distance))
		if gain > 0.0 and not _field.playing:
			_field.play()
	_field.volume_linear = lerpf(_field.volume_linear, gain, 1.0 - exp(-32.0 * delta))
	if gain <= 0.0 and _field.volume_linear < 0.001:
		if _field.playing:
			_field.stop()
		if not seeking:
			set_process(false)


func _collect() -> void:
	_carrying = true
	_contact.stream = PICKUPS[_stage()]
	_contact.play()


func _damage(remaining: int) -> void:
	_contact.stop()
	if _carrying and remaining > 0:
		_contact.stream = DROP
		_contact.play()
	_carrying = false


func _death_screen(_position: Vector3) -> void:
	if _director.integrity < _director.previous_integrity:
		_result.stream = LOSSES[_stage() - 1]
		_result.play()
