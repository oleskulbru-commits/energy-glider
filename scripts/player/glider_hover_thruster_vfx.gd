class_name GliderHoverThrusterVfx
extends Node3D

## Animates HoverThruster* board quads with the same thruster flipbook as GliderThrusterVfx.

const GliderPlayerScript = preload("res://scripts/player/glider_player.gd")
const GliderPhysicsScript = preload("res://scripts/player/glider_physics.gd")
const GliderVfxFlipbookScript = preload("res://scripts/player/glider_vfx_flipbook.gd")
const VfxIntensity := preload("res://scripts/vfx/vfx_intensity.gd")
const GliderVfxFadeEnvelopeScript = preload("res://scripts/player/glider_vfx_fade.gd")

const CLIP_DIR := "res://assets/vfx/glider/fbx_thruster/thruster_clip/"
const CLIP_PREFIX := "glider_thruster_flames"
const LOOP_COUNT := 91
const HOVER_THRUSTER_PREFIX := "HoverThruster"
const JUMP_HOLD := 0.08
const JUMP_DURATION := 0.30
const JUMP_UV_HEIGHT := 0.24

@export var shading_material: StandardMaterial3D
@export var fps: float = 30.0
@export var fade_in_duration := GliderVfxFadeEnvelopeScript.DEFAULT_FADE_IN
@export var fade_out_duration := GliderVfxFadeEnvelopeScript.DEFAULT_FADE_OUT

var _meshes: Array[MeshInstance3D] = []
var _rest_poses: Array[Transform3D] = []
var _jump_age := JUMP_DURATION
var _pulse := 0.0
var _pulse_gain := 1.0
var _materials: Array[StandardMaterial3D] = []
var _scene_material: StandardMaterial3D
var _base_emission_energy := -1.0
var _loop_textures: Array[Texture2D] = []
var _glider: GliderPlayerScript
var _active := false
var _elapsed := 0.0
var _frame_index := -1
var _intensity := 1.0
var _fade := GliderVfxFadeEnvelopeScript.new()


func _ready() -> void:
	_fade.fade_in_duration = fade_in_duration
	_fade.fade_out_duration = fade_out_duration
	_collect_meshes()
	if _meshes.is_empty():
		push_warning("GliderHoverThrusterVfx: no HoverThruster meshes found on %s" % get_parent())
		set_process(false)
		return
	if not _ensure_assets_loaded():
		set_process(false)
		return
	_glider = _find_glider()
	if _glider:
		_glider.jumped.connect(_on_jumped)
	_set_active(false)
	_update_visibility()
	set_process(true)


func _process(delta: float) -> void:
	if _meshes.is_empty() or _loop_textures.is_empty():
		return

	var was_running := _active or _pulse > 0.0
	if _jump_age < JUMP_DURATION:
		_step_jump(delta)
	var clearance := _glider.get_clearance() if _glider else 0.0
	_intensity = _hover_intensity(clearance)
	var should_active := _is_hover_active(clearance)
	if should_active != _active:
		_set_active(should_active)

	_fade.step(delta)
	_update_visibility()

	var running := _active or _pulse > 0.0
	if running:
		_elapsed += delta
	if running or was_running:
		_update_jet_poses() # Restore the mounts once when the jets cut out.

	if running:
		var frame := int(_elapsed * fps) % _loop_textures.size()
		if frame != _frame_index:
			_apply_frame(frame)
	if running or not _fade.is_dormant():
		_refresh_materials()


func _collect_meshes() -> void:
	var board := get_parent()
	if board == null:
		return
	for child in board.get_children():
		if child is MeshInstance3D and String(child.name).begins_with(HOVER_THRUSTER_PREFIX):
			_meshes.append(child as MeshInstance3D)
			_rest_poses.append(child.transform)


func _on_jumped() -> void:
	_jump_age = 0.0
	_pulse_gain = 0.5 if GameSettings.preferences.get("reduced", false) else 1.0


func _step_jump(delta: float) -> void:
	_jump_age = minf(_jump_age + delta, JUMP_DURATION)
	if _glider.is_grounded() or _glider.is_run_ended() or not _glider.is_piloted():
		_jump_age = JUMP_DURATION
	_pulse = (1.0 - smoothstep(JUMP_HOLD, JUMP_DURATION, _jump_age)) * _pulse_gain
	# Stretch just the luminous end of the clip, keeping its root fixed.
	var shift := (_scene_material.uv1_scale.y - JUMP_UV_HEIGHT) * _pulse
	for mat in _materials:
		mat.uv1_scale.y = _scene_material.uv1_scale.y - shift
		mat.uv1_offset.y = _scene_material.uv1_offset.y + shift


func _update_jet_poses() -> void:
	# The jump owns the full plume. During hover, vary only the free ends
	# of the four jets so they can share the same nearest-filtered clip.
	var flutter := 0.0
	if _active and _pulse == 0.0:
		flutter = _fade.value * lerpf(0.45, 1.0, _intensity)
		if GameSettings.preferences.get("reduced", false):
			flutter *= 0.25
	# The inverted unit quads attach at local -Y. Extend the free edge
	# down and out, opening each pair slightly towards the chase camera.
	for i in _meshes.size():
		var pose := _rest_poses[i]
		var side := signf(pose.origin.x)
		var extension := Vector3(side * 0.33, -0.26, -0.12) * _pulse
		if flutter > 0.0:
			var phase := _elapsed * (18.0 + 0.9 * i) + 2.4 * i
			var ripple := sin(phase * 2.17 + i)
			var pressure := 0.68 * sin(phase) + 0.32 * ripple
			extension += (pose.basis.y * (0.07 * pressure)
					+ Vector3(side * 0.009 * ripple, 0.0, -0.014 * pressure)) * flutter
		pose.origin += extension * 0.5
		pose.basis.y += extension
		pose.basis.x.x -= side * 0.14 * _pulse
		pose.basis.x.z *= 1.0 - 0.25 * _pulse
		_meshes[i].transform = pose


func _capture_scene_material() -> void:
	if _scene_material != null:
		return
	if shading_material != null:
		_scene_material = VfxIntensity.exhaust_material(shading_material, VfxIntensity.RESIDUAL)
		_base_emission_energy = _scene_material.emission_energy_multiplier
		return
	for mesh in _meshes:
		var src: Material = mesh.material_override
		if src is StandardMaterial3D:
			_scene_material = VfxIntensity.exhaust_material(src, VfxIntensity.RESIDUAL)
			_base_emission_energy = _scene_material.emission_energy_multiplier
			return


func _is_hover_active(clearance: float) -> bool:
	if _glider == null or _glider.is_run_ended():
		return false
	if _glider.is_boost_active():
		return false
	var in_hover_band := clearance <= GliderPhysicsScript.HOVER_ZONE
	var low_glide := _glider.is_gliding() and clearance < GliderPhysicsScript.GLIDE_EXIT_HEIGHT
	if not (in_hover_band and (_glider.is_grounded() or low_glide)):
		return false
	return _intensity >= 0.05


func _hover_intensity(clearance: float) -> float:
	if _glider == null:
		return 1.0
	var height_strength := 1.0 - smoothstep(
		GliderPhysicsScript.GLIDE_ENTER_HEIGHT,
		GliderPhysicsScript.HOVER_ZONE,
		clearance
	)
	var compression := clampf(
		(GliderPhysicsScript.BASE_HEIGHT - clearance) / 0.15,
		0.0,
		1.0
	)
	var horizontal_speed := MathUtil.horizontal_speed(_glider.velocity)
	var speed_strength := clampf(horizontal_speed / 8.0, 0.35, 1.0)
	return clampf(height_strength * lerpf(0.55, 1.0, compression) * speed_strength, 0.0, 1.0)


func _set_active(active: bool) -> void:
	_active = active
	if active:
		_elapsed = 0.0
		_frame_index = -1
		_fade.target = 1.0
	else:
		_fade.target = 0.0


func _update_visibility() -> void:
	var show := _fade.should_show() or _pulse > 0.0
	for mesh in _meshes:
		mesh.visible = show


func _apply_frame(index: int) -> void:
	_frame_index = index
	# Offset the bright streaks without loading another copy of the clip.
	for i in _materials.size():
		var frame := (index + i * 17) % _loop_textures.size()
		GliderVfxFlipbookScript.apply_flipbook_presentation(_materials[i], _loop_textures[frame], 1.0)


func _refresh_materials() -> void:
	var color := _scene_material.albedo_color
	var energy := _base_emission_energy
	var hover := _intensity * _fade.value
	if _pulse > 0.0:
		# Blend the added light once. Additive rendering also multiplies
		# emission by alpha, so weight the two emissions by their share.
		var jump := lerpf(hover, 1.0, _pulse)
		var jump_alpha := jump * lerpf(1.0, VfxIntensity.PEAK / VfxIntensity.RESIDUAL, _pulse)
		var alpha := lerpf(hover, jump_alpha, VfxIntensity.GLIDER_JUMP_JETS)
		color.a *= alpha
		if alpha > 0.0:
			energy *= lerpf(hover, jump, jump_alpha * VfxIntensity.GLIDER_JUMP_JETS / alpha)
	else:
		color.a *= hover
		energy *= hover
	for mat in _materials:
		mat.albedo_color = color
		mat.emission_energy_multiplier = energy


func _find_glider() -> GliderPlayerScript:
	var node: Node = get_parent()
	while node != null:
		if node is GliderPlayerScript:
			return node as GliderPlayerScript
		if node.get_parent() is GliderPlayerScript:
			return node.get_parent() as GliderPlayerScript
		node = node.get_parent()
	return null


func _ensure_assets_loaded() -> bool:
	_capture_scene_material()
	if _scene_material == null:
		push_warning("GliderHoverThrusterVfx: missing shading material")
		return false
	# Only the last few rows of the clip are bright. Reuse the cached source
	# frames directly so the falling glow retains its gradient near the board.
	_loop_textures = VfxFlipbook.load_texture_sequence(CLIP_DIR, CLIP_PREFIX, LOOP_COUNT)
	if _loop_textures.size() != LOOP_COUNT:
		push_error(
			"GliderHoverThrusterVfx: expected %d loop textures, got %d"
			% [LOOP_COUNT, _loop_textures.size()]
		)
		return false
	for mesh in _meshes:
		var mat := _scene_material.duplicate() as StandardMaterial3D
		_materials.append(mat)
		mesh.material_override = mat
	return true
