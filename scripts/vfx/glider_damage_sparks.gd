extends CPUParticles3D

## One emitter on the animated deck. A heavy strike can interrupt a lighter one.
const RunRandom := preload("res://scripts/game/run_random.gd")
const REHIT_SEC := 0.12
enum Burst { FLICKER, LIGHT, HEAVY }
const COUNTS := [6, 10, 22]
const SPEEDS := [4.5, 5.4, 7.6]
const SCALES := [0.62, 0.65, 0.95]

var _glider: GliderPlayer
var _age := 0.0
var _kind := Burst.FLICKER
var _critical := false
var _next_flicker := 0.7


func _init(glider: GliderPlayer) -> void:
	_glider = glider
	name = "DamageSparks"
	var streak := CylinderMesh.new()
	streak.top_radius = 0.013
	streak.bottom_radius = 0.0
	streak.height = 0.21
	streak.radial_segments = 5
	streak.rings = 0
	SparkParticleVfx.configure_steel_sparks(self, streak)
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.4, 0.85))
	shrink.add_point(Vector2(1.0, 0.0))
	scale_amount_curve = shrink
	local_coords = true
	lifetime = 0.29
	spread = 44.0
	use_fixed_seed = true
	hide()
	set_physics_process(false)


func set_health_fraction(remaining: float) -> void:
	_critical = PlayerHealth.is_critical(remaining)
	if remaining >= 1.0:
		emitting = false
		hide()
	set_physics_process(visible or _critical)


func hit(heavy: bool) -> void:
	var kind := Burst.HEAVY if heavy else Burst.LIGHT
	if visible and _age < REHIT_SEC and _kind >= kind:
		return
	_burst(kind)


func _burst(kind: Burst) -> void:
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	var side := -1.0 if RunRandom.effects.randf() < 0.5 else 1.0
	# The health event has no contact normal. Use the two damaged engine rails.
	position = Vector3(side * 0.18, 0.10, -0.54)
	direction = Vector3(side, 0.75, -0.52).normalized()
	gravity = Vector3(0.0, -13.0, -minf(_glider.get_horizontal_speed(), 36.0))
	amount = roundi(COUNTS[kind] * 0.5) if reduced else COUNTS[kind]
	initial_velocity_min = 1.8
	initial_velocity_max = SPEEDS[kind]
	scale_amount_min = 0.18
	scale_amount_max = SCALES[kind]
	seed = RunRandom.effects.randi()
	_kind = kind
	_age = 0.0
	_next_flicker = RunRandom.effects.randf_range(0.55, 1.1)
	show()
	restart(true)
	emitting = true
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age < lifetime + 0.04:
		return
	hide()
	if not _critical or _glider.is_run_ended():
		set_physics_process(false)
	elif _age >= _next_flicker:
		if _glider.is_piloted() and not GameSettings.preferences.get("reduced", false):
			_burst(Burst.FLICKER)
		else:
			_next_flicker = _age + 1.0
