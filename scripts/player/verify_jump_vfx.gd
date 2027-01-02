extends SceneTree

const GLIDER := preload("res://scenes/player/glider.tscn")
const STEP := 1.0 / 60.0
var _failed := false


class Dune extends TerrainManager:
	var deck := false
	var probes := 0

	func _ready() -> void:
		stream_chunks = false

	func sample_height(x: float, _z: float) -> float:
		probes += 1
		return 2.0 + 0.25 * x

	func sample_normal(_x: float, _z: float, _epsilon := 1.0) -> Vector3:
		return Vector3(-0.25, 1.0, 0.0).normalized()

	func on_home_deck(_point: Vector3) -> bool:
		return deck


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _check_hover(jets: GliderHoverThrusterVfx, rest: Array[Transform3D]) -> void:
	var spread := 0.0
	var first := jets._meshes[0].transform
	for frame in 30:
		jets._process(STEP)
		var length := jets._meshes[0].transform.basis.y.length()
		for i in rest.size():
			var pose := jets._meshes[i].transform
			var mount := Vector3.DOWN * 0.5
			_check((pose * mount).is_equal_approx(rest[i] * mount), "Hover nozzle slipped")
			_check((pose.basis.y - rest[i].basis.y).length() < 0.04, "Hover flutter exceeded 4 cm")
			spread = maxf(spread, absf(length - pose.basis.y.length()))
	_check(spread > 0.01 and not jets._meshes[0].transform.is_equal_approx(first), "Hover jets in lockstep")
	var full := jets._meshes[0].transform.basis.y - rest[0].basis.y
	GameSettings.preferences.reduced = true
	jets._process(0.0)
	_check((jets._meshes[0].transform.basis.y - rest[0].basis.y).is_equal_approx(full * 0.25),
			"Reduced effects should calm the hover jets")
	GameSettings.preferences.reduced = false


func _run() -> void:
	var dune := Dune.new()
	root.add_child(dune)
	var player := GLIDER.instantiate() as GliderPlayer
	var controls := GliderInput.new()
	controls.name = "GliderInput"
	player.add_child(controls)
	player.terrain_manager_path = dune.get_path()
	root.add_child(player)
	var jets := player.find_child("HoverThrusterVfx", true, false) as GliderHoverThrusterVfx
	var dust := player.get_node("HoverDust") as HoverDust
	var wave := dust._jump_wave
	var start := player.global_position
	var rest: Array[Transform3D] = []
	for mesh in jets._meshes:
		rest.append(mesh.transform)
	GameSettings.preferences.reduced = false
	player.velocity = Vector3.BACK * 20.0
	jets._process(jets.fade_in_duration)
	var material := jets._materials[0]
	var cruise := material.albedo_color.a
	var cruise_light := cruise * material.emission_energy_multiplier
	_check(rest.size() == 4 and cruise > 0.0, "Expected four running hover jets")
	_check_hover(jets, rest)
	player._state = GliderPlayer.State.GLIDING
	dust._physics_process(STEP)
	jets._process(STEP)
	_check(not wave.visible and jets._pulse == 0.0, "Passive glide triggered takeoff")

	player._state = GliderPlayer.State.GROUNDED
	player.use_jump_hold_release = true
	# Seed a buffered press so this synchronous test needn't advance physics.
	player._jump_buffer_timer = GliderPlayer.JUMP_INPUT_BUFFER
	Input.action_press("jump")
	player._try_jump(STEP)
	dust._physics_process(STEP)
	jets._process(STEP)
	_check(player.is_jump_charging() and not wave.visible and jets._pulse == 0.0, "Fired during charge")
	Input.action_release("jump")
	player._try_jump(STEP)
	dune.probes = 0
	dust._physics_process(STEP)
	jets._process(STEP)
	_check(dune.probes <= 3, "Launch should reuse the spray contact and one jet clearance")
	_check(player.is_gliding() and material.albedo_color.a > cruise, "Jets did not intensify")
	var peak := jets.shading_material.albedo_color.a
	var peak_light := peak * jets.shading_material.emission_energy_multiplier
	var alpha := material.albedo_color.a
	_check(is_equal_approx(alpha, lerpf(cruise, peak, 0.25)) and is_equal_approx(
			alpha * material.emission_energy_multiplier, lerpf(cruise_light, peak_light, 0.25)),
			"Jump should add a quarter of the original brightness above cruise")
	for i in rest.size():
		var jet := jets._meshes[i]
		var mount := Vector3.DOWN * 0.5
		_check(absf(jet.transform.basis.y.length() - 0.84) < 0.01, "Unexpected peak jump jet length")
		_check(jet.visible and jet.transform.basis.y.length() > rest[i].basis.y.length()
				and (jet.transform * mount).is_equal_approx(rest[i] * mount), "Jet shifted off its mount")
	_check(wave.visible and wave.get_instance_shader_parameter(&"launch") and not player._landing_wave.visible,
			"Expected a separate launch ring")
	var strength: float = wave.get_instance_shader_parameter(&"strength") if wave.visible else 0.0
	_check(is_equal_approx(strength, 0.5), "Jump ring should have half its original opacity")
	var spoke := wave._spokes[0]
	_check(is_equal_approx(spoke.a, 0.25 * spoke.r) and is_equal_approx(spoke.b, 0.5 * spoke.a),
			"Ring should follow the local slope")
	var origin := wave.global_position
	_check(origin.is_equal_approx(Vector3(0, 2, 0)), "Ring should start at the launch point")
	# Turn away after taking off. The ring should keep its initial heading.
	player.position += Vector3(4, 2, 1)
	player.velocity = Vector3.RIGHT * 20.0
	dust._physics_process(0.20)
	var first := wave.global_position - origin
	_check(first.z > 1.5 and first.z < 3.0 and absf(first.x) < 0.1,
			"Jump dust should carry forward independently of the rider")
	dust._physics_process(0.20)
	var second := wave.global_position - origin - first
	_check(wave.visible and second.z > 0.0 and second.z < first.z,
			"Ring should slow down and still be visible after 0.4 seconds")
	_check(is_equal_approx(wave.global_position.y, dune.sample_height(wave.global_position.x,
			wave.global_position.z)), "Jump dust should stay on the launch plane")
	dust._physics_process(0.12)
	jets._process(1.0)
	_check(not wave.visible and material.uv1_scale == jets.shading_material.uv1_scale,
			"Launch did not expire cleanly")
	for i in rest.size():
		_check(jets._meshes[i].transform.is_equal_approx(rest[i]), "Jet transform drifted")

	player.position = start
	Input.action_press("boost")
	jets._process(1.0)
	_check(player.is_boost_active() and not jets._meshes[0].visible, "Expected dormant hover during boost")
	GameSettings.preferences.reduced = true
	player._execute_jump()
	dust._physics_process(STEP)
	jets._process(STEP)
	_check(jets._meshes[0].visible and jets._pulse > 0.0 and jets._pulse < 1.0, "Reduced boost jump")
	_check(wave.visible and is_equal_approx(wave.get_instance_shader_parameter(&"strength"), strength * 0.5),
			"Reduced effects should halve the same ring")
	dust._physics_process(0.15)
	_check(wave.global_position.x > 0.0 and is_equal_approx(wave.global_position.y,
			dune.sample_height(wave.global_position.x, wave.global_position.z)),
			"A new jump should carry dust up the dune along the new heading")
	player.set_piloted(false)
	dust._physics_process(STEP)
	jets._process(STEP)
	_check(not jets._meshes[0].visible and not wave.visible, "Dismount left takeoff effects running")
	Input.action_release("boost")
	player.set_piloted(true)
	dune.deck = true
	player._execute_jump()
	dust._physics_process(STEP)
	_check(not wave.visible, "No sand ring on the hangar deck")
	dune.deck = false
	player.position.y += 6.0
	player._execute_jump()
	dust._physics_process(STEP)
	_check(not wave.visible, "No sand ring over a drop")
	player.position = start
	player._landing_wave.play_landing(start, dune, 12.0, 0.0)
	player._execute_jump()
	dust._physics_process(STEP)
	_check(player._landing_wave.visible and not wave.visible, "Buffered jump doubled the landing ring")
	player.free()
	dune.free()
	if not _failed:
		print("Jump VFX verification passed.")
	quit(1 if _failed else 0)
