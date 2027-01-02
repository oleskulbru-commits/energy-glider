extends Node

## World-space contact layers. One reusable emitter per layer, even when
## the board hits multiple triangles or keeps sliding along a wall.
const Fragments := preload("res://scripts/vfx/contact_fragments.gd")
const FlashShader := preload("res://shaders/contact_flash.gdshader")
const Gain := preload("res://scripts/vfx/vfx_intensity.gd")
const FLASH_SEC := 0.06
const TRAIL_HOLD := 0.055

enum Surface { SANDSTONE, STEEL, SAND, SALT, BASALT }

# Spark budget, shard tint and proportions at full size. Salt uses the
# same mineral palette as the existing salt skimmer via salt_fraction.
const SPARKS: Array[int] = [8, 32, 0, 0, 5]
const TINT: Array[Color] = [Color("b46940"), Color("9ca6ac"), Color.TRANSPARENT, Color("fff3d9"), Color("39343a")]
const SIZE: Array[Vector3] = [Vector3(0.09, 0.07, 0.12), Vector3(0.055, 0.021, 0.15), Vector3.ZERO,
		Vector3(0.056, 0.055, 0.14), Vector3(0.10, 0.085, 0.115)]

var sparks: CPUParticles3D
var grind: CPUParticles3D
var chips: Fragments
var dust: CPUParticles3D
var powder: CPUParticles3D
var flash: MeshInstance3D
var _trail_left := 0.0
var _grind_phase := 0.0
var _flash_left := 0.0
var _flash_gain := 0.0
var _trail_surface := -1


func _ready() -> void:
	set_physics_process(false)
	sparks = _streaks("ImpactSparks", false)
	grind = _streaks("ScrapeSparks", true)
	chips = Fragments.new()
	add_child(chips)
	dust = _puffs("ImpactPowder", false)
	powder = _puffs("ScrapePowder", true)
	var quad := QuadMesh.new()
	var material := ShaderMaterial.new()
	material.shader = FlashShader
	quad.material = material
	flash = MeshInstance3D.new()
	flash.name = "ContactFlash"
	flash.mesh = quad
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.hide()
	add_child(flash)


func _streaks(label: String, continuous: bool) -> CPUParticles3D:
	var emitter := CPUParticles3D.new()
	emitter.name = label
	var streak := BoxMesh.new()
	streak.size = Vector3(0.018, 0.13, 0.018) if continuous else Vector3(0.028, 0.24, 0.028)
	SparkParticleVfx.configure_steel_sparks(emitter, streak)
	(streak.material as StandardMaterial3D).texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	emitter.local_coords = false
	emitter.one_shot = not continuous
	emitter.explosiveness = 0.0 if continuous else 0.96
	emitter.lifetime = 0.17 if continuous else 0.25
	emitter.spread = 26.0 if continuous else 51.0
	add_child(emitter)
	return emitter


func _puffs(label: String, continuous: bool) -> CPUParticles3D:
	var emitter := CPUParticles3D.new()
	emitter.name = label
	emitter.emitting = false
	emitter.local_coords = false
	emitter.one_shot = not continuous
	emitter.explosiveness = 0.0 if continuous else 0.97
	emitter.lifetime = 0.31 if continuous else 0.80
	emitter.spread = 19.0 if continuous else 39.0
	emitter.gravity = Vector3.DOWN * 1.7
	emitter.angle_min = -180.0
	emitter.angle_max = 180.0
	emitter.mesh = SandParticleVfx.emitter_quad_mesh()
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Let the flash and chips clear the contact before the larger cloud blooms.
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.35, 1.0] if continuous else [0.0, 0.0625, 0.23, 1.0])
	var clear := Color(1, 1, 1, 0)
	fade.colors = PackedColorArray([Color.WHITE, Color.WHITE, clear] if continuous else [clear, clear, Color.WHITE, clear])
	emitter.color_ramp = fade
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.52 if continuous else 0.24))
	grow.add_point(Vector2(1, 1))
	emitter.scale_amount_curve = grow
	add_child(emitter)
	emitter.set_instance_shader_parameter(&"camera_clearance", 0.55)
	return emitter


func _tint(emitter: CPUParticles3D, surface: Surface) -> void:
	var palette := SandParticleVfx.sandstone_contact
	if surface == Surface.BASALT:
		palette = SandParticleVfx.basalt_contact
	elif surface == Surface.SAND or surface == Surface.SALT:
		palette = SandParticleVfx.loose_contact
	palette.apply_to(emitter)
	emitter.set_instance_shader_parameter(&"salt_fraction", 1.0 if surface == Surface.SALT else 0.0)


static func strength(speed: float) -> float:
	# Keep the low-speed response, reserving the last third for fast crashes.
	return 0.65 * clampf(speed / 42.0, 0.0, 1.0) + 0.35 * clampf(speed / 95.0, 0.0, 1.0)


func impact(point: Vector3, normal: Vector3, speed: float, slide: Vector3,
		surface: Surface, floor_y: float, reduced: bool) -> void:
	var force := strength(speed)
	var budget := 0.45 if reduced else 1.0
	var steel := surface == Surface.STEEL
	var at := point + normal * 0.08
	var tangent := slide.slide(normal)
	var graze := tangent.length() / maxf(1.0, sqrt(speed * speed + tangent.length_squared()))
	var lift := Vector3.UP.slide(normal) * 0.4
	var outward := (normal + lift - tangent.normalized() * graze * 1.17).normalized()
	if SPARKS[surface] > 0 and (steel or speed >= 10.0):
		sparks.global_position = at
		sparks.direction = outward
		sparks.amount = maxi(1, roundi(SPARKS[surface] * (0.16 + 0.84 * force) * budget))
		sparks.spread = lerpf(54.0, 23.0, graze)
		sparks.initial_velocity_min = 2.0 + force * 4.0
		sparks.initial_velocity_max = 5.0 + force * 14.0
		sparks.scale_amount_max = (0.55 + 0.65 * force) * (1.0 if steel else 0.72)
		sparks.scale_amount_min = sparks.scale_amount_max * 0.5
		sparks.color = (Color.WHITE if steel else Color(0.91, 0.69, 0.39)) * Gain.IMPACT
		sparks.restart()
		sparks.emitting = true
		if speed >= (9.0 if steel else 16.0):
			var diameter := lerpf(0.48, 1.25, force) * (1.0 if steel else 0.82)
			flash.global_position = at + normal * 0.05
			flash.scale = Vector3(diameter, diameter * 0.8, 1.0)
			_flash_gain = (0.45 + force * 0.55) * (1.0 if steel else 0.65) * budget
			_flash_left = FLASH_SEC
			flash.set_instance_shader_parameter(&"strength", _flash_gain)
			flash.show()
			set_physics_process(true)
	if surface != Surface.SAND and speed >= 12.0:
		var count := roundi((3.0 + 13.0 * force) * budget * (0.55 if steel else 1.0))
		chips.burst(at, outward, floor_y, count, force, TINT[surface], SIZE[surface])
	if not steel:
		_tint(dust, surface)
		dust.global_position = at
		dust.direction = outward
		dust.amount = roundi((5.0 + 9.0 * force) * budget)
		dust.initial_velocity_min = 0.7
		dust.initial_velocity_max = 2.0 + 3.2 * force
		dust.scale_amount_max = (0.48 + force * 0.72) * (1.24 if surface == Surface.SAND else 1.0)
		dust.scale_amount_min = dust.scale_amount_max * 0.57
		dust.color = Color(1, 1, 1, (0.45 + 0.55 * force) * Gain.RESIDUAL)
		dust.restart()
		dust.emitting = true


func scrape(point: Vector3, normal: Vector3, slide: Vector3, surface: Surface,
		reduced: bool, carving := false) -> void:
	var speed := slide.length()
	if speed <= 3.0:
		return
	var fast := smoothstep(3.0, 48.0, speed)
	var steel := surface == Surface.STEEL
	var start := _trail_left <= 0.0 or _trail_surface != surface
	if start:
		_grind_phase = 0.0
		_trail_surface = surface
		grind.amount = (5 if reduced else 14) if steel else (2 if reduced else 5)
		powder.amount = 6 if reduced else 14
		if not steel:
			_tint(powder, surface)
	_trail_left = TRAIL_HOLD
	set_physics_process(true)
	var backwards := -slide.normalized()
	# Tiny skips at low pressure. Faster slides close the gaps in the shower.
	var sparking := not carving and SPARKS[surface] > 0 and speed > (4.0 if steel else 9.0)
	grind.emitting = sparking and _grind_phase < lerpf(0.052, 0.16 if steel else 0.106, fast)
	if sparking:
		grind.global_position = point + normal * 0.06
		grind.direction = (backwards + normal * 0.55 + Vector3.UP.slide(normal) * 0.33).normalized()
		grind.initial_velocity_min = 1.5 + fast * 2.0
		grind.initial_velocity_max = 3.0 + fast * 7.0
		grind.scale_amount_max = (0.65 + fast * 0.55) * (1.0 if steel else 0.73)
		grind.scale_amount_min = grind.scale_amount_max * 0.55
		grind.color = (Color.WHITE if steel else Color(0.91, 0.69, 0.39)) * Gain.TRAIL
	powder.emitting = not steel
	if not steel:
		powder.global_position = point + normal * 0.09
		powder.direction = (backwards + normal * (0.27 if carving else 0.6)).normalized()
		powder.initial_velocity_min = 1.2
		powder.initial_velocity_max = 2.8 + 3.5 * fast
		powder.scale_amount_max = (0.26 + fast * 0.23) * (0.70 if carving else 1.0)
		powder.scale_amount_min = powder.scale_amount_max * 0.65
		powder.color = Color(1, 1, 1, (0.33 + fast * 0.40) * Gain.TRAIL * (0.66 if carving else 1.0))


func _physics_process(delta: float) -> void:
	if _trail_left > 0.0:
		_trail_left -= delta
		_grind_phase = fmod(_grind_phase + delta, 0.19)
		if _trail_left <= 0.0:
			grind.emitting = false
			powder.emitting = false
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left > 0.0:
			flash.set_instance_shader_parameter(&"strength", _flash_gain * _flash_left / FLASH_SEC)
		else:
			flash.hide()
	if _trail_left <= 0.0 and _flash_left <= 0.0:
		set_physics_process(false)


func clear() -> void:
	_trail_left = 0.0
	_flash_left = 0.0
	flash.hide()
	chips.clear()
	for emitter: CPUParticles3D in [sparks, grind, dust, powder]:
		emitter.emitting = false
		emitter.restart()
		emitter.emitting = false
	set_physics_process(false)
