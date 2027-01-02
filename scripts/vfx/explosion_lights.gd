extends RefCounted

signal ignited(point: Vector3, tint: Color, strength: float)

## One pool per combat world. The smoke animation can outlive the light by
## several seconds, so a light owns its fade independently of the billboard.
const LIMIT := 4
const FADE_BEGIN_M := 85.0
const CUTOFF_M := 125.0
const HOLD_SEC := 0.05
const FADE_SEC := 0.43


class Flash extends OmniLight3D:
	var age := 0.0
	var energy := 0.0
	var peak := 0.0
	var chain_frame := -1

	func _init() -> void:
		name = "FlashLight"
		shadow_enabled = false
		light_bake_mode = Light3D.BAKE_DISABLED
		light_indirect_energy = 0.0
		light_volumetric_fog_energy = 0.0

	func ignite(point: Vector3, tint: Color, strength: float, radius: float, chain: bool) -> void:
		global_position = point
		light_color = tint
		omni_range = radius
		energy = strength
		peak = strength
		light_energy = strength
		chain_frame = Engine.get_process_frames() if chain else -1
		age = 0.0
		show()
		set_process(true)

	func stop() -> void:
		set_process(false)
		hide()
		light_energy = 0.0

	func _process(delta: float) -> void:
		age += delta
		if age >= HOLD_SEC + FADE_SEC:
			stop()
		elif age > HOLD_SEC:
			var remaining := 1.0 - (age - HOLD_SEC) / FADE_SEC
			light_energy = peak * remaining * remaining


var _lights: Array[Flash] = []


func _make_light(parent: Node) -> Flash:
	var light := Flash.new()
	parent.add_child(light)
	_lights.append(light)
	return light


func prefill(parent: Node) -> void:
	while _lights.size() < LIMIT:
		_make_light(parent).stop()


func reset() -> void:
	for light in _lights:
		light.stop()


func flash(
	parent: Node, point: Vector3, preset: AerialExplosionPreset, scale_mult: float, chain: bool
) -> Flash:
	var camera := parent.get_viewport().get_camera_3d()
	var strength := preset.light_energy
	if camera:
		var distance := point.distance_to(camera.global_position)
		strength *= 1.0 - smoothstep(FADE_BEGIN_M, CUTOFF_M, distance)
	if strength <= 0.0 or preset.light_range_m <= 0.0:
		return null

	# Enlarged missiles already specify their range. Small secondary flashes
	# only need to illuminate the immediate area around their fireball.
	var radius := preset.light_range_m * minf(scale_mult, 1.0)
	var slot: Flash
	var faintest: Flash
	for light in _lights:
		if not light.visible:
			slot = light
			continue
		# A volley often lands on the same dune in consecutive frames.
		# Share the peak, then let a later hit relight the same patch.
		# Share more of the spill from large rocket hits. The billboard and
		# its timing still belong to the individual hit, even in a volley.
		var smaller := minf(radius, light.omni_range)
		var overlap := smaller * lerpf(0.4, 0.68, smoothstep(10.0, 17.0, smaller))
		if point.distance_squared_to(light.global_position) < overlap * overlap:
			if light.light_energy >= strength:
				return light
			slot = light
			break
		if faintest == null or light.light_energy < faintest.light_energy:
			faintest = light
	if slot == null:
		if _lights.size() < LIMIT:
			slot = _make_light(parent)
		elif faintest.light_energy < strength * 0.1:
			# A nearly spent tail should not block a fresh hit.
			slot = faintest
		else:
			return null
	slot.ignite(point, preset.light_color, strength, radius, chain)
	ignited.emit(point, preset.light_color, strength)
	return slot


## Only reinforce nearby chain lights from this frame. A missile or a
## previous chain may already have used the same slot.
func share_chain_light(center: Vector3) -> void:
	for light in _lights:
		if not light.visible or light.chain_frame != Engine.get_process_frames():
			continue
		var falloff := maxf(0.0, 1.0 - center.distance_squared_to(light.global_position) / 100.0)
		light.peak = minf(light.energy * 1.5, light.peak + light.energy * 0.25 * falloff)
		light.light_energy = light.peak
