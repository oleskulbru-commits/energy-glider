extends AudioStreamPlayer

## Keep shot and impact tails on the rig after a tracer has been freed.
signal critical_hit

const DIR := "res://assets/audio/weapons/rifle/"
# These high-transient stems were rendered 5 dB lower to fit in PCM.
const STEM_TRIM_DB := 5.0
const REPORTS := {
	AutoRifle.ShotPhase.SINGLE: [
		preload(DIR + "report_1.wav"),
		preload(DIR + "report_2.wav"),
		preload(DIR + "report_3.wav"),
		preload(DIR + "report_4.wav"),
	],
	AutoRifle.ShotPhase.FIRST: [
		preload(DIR + "first_1.wav"),
		preload(DIR + "first_2.wav"),
		preload(DIR + "first_3.wav"),
		preload(DIR + "first_4.wav"),
	],
	AutoRifle.ShotPhase.MIDDLE: [
		preload(DIR + "middle_1.wav"),
		preload(DIR + "middle_2.wav"),
		preload(DIR + "middle_3.wav"),
		preload(DIR + "middle_4.wav"),
	],
	AutoRifle.ShotPhase.LAST: [
		preload(DIR + "last_1.wav"),
		preload(DIR + "last_2.wav"),
		preload(DIR + "last_3.wav"),
		preload(DIR + "last_4.wav"),
	],
}

# Levels 2–5 add the isolated coil at 0.115, 0.215, 0.265 and 0.315 gain.
# The 14 ms onset and level gains are baked in. Only the final round rings out.
const COILS := {
	AutoRifle.ShotPhase.SINGLE: [
		preload(DIR + "coil_2_single.wav"),
		preload(DIR + "coil_3_single.wav"),
		preload(DIR + "coil_4_single.wav"),
		preload(DIR + "coil_5_single.wav"),
	],
	AutoRifle.ShotPhase.FIRST: [
		preload(DIR + "coil_2_first.wav"),
		preload(DIR + "coil_3_first.wav"),
		preload(DIR + "coil_4_first.wav"),
		preload(DIR + "coil_5_first.wav"),
	],
	AutoRifle.ShotPhase.MIDDLE: [
		preload(DIR + "coil_2_middle.wav"),
		preload(DIR + "coil_3_middle.wav"),
		preload(DIR + "coil_4_middle.wav"),
		preload(DIR + "coil_5_middle.wav"),
	],
	AutoRifle.ShotPhase.LAST: [
		preload(DIR + "coil_2_last.wav"),
		preload(DIR + "coil_3_last.wav"),
		preload(DIR + "coil_4_last.wav"),
		preload(DIR + "coil_5_last.wav"),
	],
}
const LEVEL_TRIM_DB := [0.0, -0.1, -0.2, -0.3, -0.4]
const CHARGES := [
	preload(DIR + "charge_1.wav"),
	preload(DIR + "charge_2.wav"),
	preload(DIR + "charge_3.wav"),
]
const BURST_CHARGES := [
	preload(DIR + "burst_charge_1.wav"),
	preload(DIR + "burst_charge_2.wav"),
	preload(DIR + "burst_charge_3.wav"),
]
const IMPACTS := [
	preload(DIR + "impact_1.wav"),
	preload(DIR + "impact_2.wav"),
]
const RICOCHET := preload(DIR + "ricochet.wav")

@export_range(-24.0, 6.0, 0.5, "suffix:dB") var energy_db := -1.5

@onready var _rifle := get_parent() as AutoRifle
@onready var _glider := $"../../Glider" as GliderPlayer

var _shot := 0
var _hit := 0
var _report_frame := -1
var _impact_frame := -1
var _bounce_frame := -1


func _ready() -> void:
	_rifle.fired.connect(_on_fired)
	_glider.run_ended.connect(stop)


func _on_fired(bullet: RifleBullet, speed_mps: float) -> void:
	bullet.impacted.connect(_on_impact)
	# Simultaneous shots share a muzzle transient. Each bullet keeps its own hit signal.
	var frame := Engine.get_physics_frames()
	if _report_frame == frame:
		return
	_report_frame = frame
	if not playing:
		play()
	var voices := get_stream_playback() as AudioStreamPlaybackPolyphonic
	var phase := _rifle.current_shot_phase()
	var follow_up := phase == AutoRifle.ShotPhase.MIDDLE or phase == AutoRifle.ShotPhase.LAST
	var tier := clampi(_rifle.get_weapon_level(), 1, LEVEL_TRIM_DB.size())
	var level_db: float = LEVEL_TRIM_DB[tier - 1] - (2.5 if follow_up else 0.0)
	var reports: Array = REPORTS[phase]
	var charges := CHARGES if phase == AutoRifle.ShotPhase.SINGLE else BURST_CHARGES
	var speed_bonus := speed_mps / RifleBullet.SPEED_MPS - 1.0

	# Four reports against three charges give twelve pairs at each level.
	voices.play_stream(reports[_shot % reports.size()], 0.0, level_db + STEM_TRIM_DB)
	voices.play_stream(
		charges[_shot % charges.size()], 0.0,
		level_db + energy_db - (2.0 if follow_up else 0.0), 1.0 + 0.19 * speed_bonus
	)
	if tier > 1:
		voices.play_stream(COILS[phase][tier - 2], 0.0, level_db)
	_shot += 1


func _on_impact(point: Vector3, is_crit: bool, bounced: bool) -> void:
	if not playing:
		return
	var voices := get_stream_playback() as AudioStreamPlaybackPolyphonic
	var distance := _glider.global_position.distance_to(point)
	var level := -8.0 - 12.0 * smoothstep(8.0, AutoRifle.RANGE_M, distance)
	# Limit chain noise independently of the rig's shared critical hit cue.
	var frame := Engine.get_physics_frames()
	var hz := Engine.physics_ticks_per_second
	if _impact_frame < 0 or frame - _impact_frame >= ceili(0.04 * hz):
		_impact_frame = frame
		voices.play_stream(IMPACTS[_hit % IMPACTS.size()], 0.0, level)
		_hit += 1
	if is_crit:
		critical_hit.emit()
	if bounced and (_bounce_frame < 0 or frame - _bounce_frame >= ceili(0.1 * hz)):
		_bounce_frame = frame
		voices.play_stream(RICOCHET, 0.0, level + 1.0, 0.96 + 0.04 * (_hit % 3))
