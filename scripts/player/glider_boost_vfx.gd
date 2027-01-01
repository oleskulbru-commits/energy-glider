@tool
class_name GliderBoostVfx
extends Node3D

const GliderPlayerScript = preload("res://scripts/player/glider_player.gd")
const GliderThrusterVfxScript = preload("res://scripts/player/glider_thruster_vfx.gd")
const GliderVfxFlipbookScript = preload("res://scripts/player/glider_vfx_flipbook.gd")
const VfxIntensity := preload("res://scripts/vfx/vfx_intensity.gd")
const GliderVfxFadeEnvelopeScript = preload("res://scripts/player/glider_vfx_fade.gd")

const BASE_DIR := "res://assets/vfx/glider/fbx_boost_fbx/"
const START_CLIP_DIR := "%sboost_start/boost_start_clip/" % BASE_DIR
const LOOP_CLIP_DIR := "%sboost_loop/boost_loop_clip/" % BASE_DIR
const END_CLIP_DIR := "%sboost_end/boost_end_clip/" % BASE_DIR
const START_PREFIX := "glider_boost_start"
const LOOP_PREFIX := "glider_boost_loop"
const END_PREFIX := "glider_boost_end"
const LOOP_FRAME_OFFSET := 10
const END_FRAME_OFFSET := 80
const CYLINDER_FBX_PATH := "%sboost_loop/glider_boost_loop0.fbx" % BASE_DIR
const ORB_FBX_PATH := CYLINDER_FBX_PATH
const START_COUNT := 11
const LOOP_COUNT := 71
const END_COUNT := 11
const FLAME_SURFACE_M := Vector2(PI * 0.522, 3.994)
const ORB_NODE_NAME := "Shape3D1"
const CYLINDER_NODE_NAME := "Shape3D1_1"

enum Phase { OFF, START, LOOP, END }
enum EditorPreviewSequence { START, LOOP, END }

const THRUSTER_ORB_PATH := NodePath("../../ThrusterVfxPivot/ThrusterVfx/OrbMesh2")

@export_group("Meshes")
@export var orb_mesh_path: NodePath = THRUSTER_ORB_PATH:
	set(value):
		orb_mesh_path = value
		_orb_mesh = null
		if Engine.is_editor_hint():
			_update_editor_preview()
@export var flame_mesh_path: NodePath = ^"BoostFlame":
	set(value):
		flame_mesh_path = value
		_flame_mesh = null
		_flame_material = null
		if Engine.is_editor_hint():
			_update_editor_preview()

@export_group("Playback")
@export var fps: float = 30.0

@export_group("Fade")
@export var fade_in_duration := GliderVfxFadeEnvelopeScript.DEFAULT_FADE_IN
@export var fade_out_duration := GliderVfxFadeEnvelopeScript.DEFAULT_FADE_OUT

@export_group("Lighting")
@export var omni_light_path: NodePath = ^"OmniLight3D"
@export var light_color := Color(1.0, 0.38, 0.0)

@export_group("Editor Preview")
@export var editor_preview_sequence: EditorPreviewSequence = EditorPreviewSequence.LOOP:
	set(value):
		editor_preview_sequence = value
		_update_editor_preview()
@export_range(0, 70, 1) var editor_preview_frame: int = 0:
	set(value):
		editor_preview_frame = value
		_update_editor_preview()

var _start_textures: Array[Texture2D] = []
var _loop_textures: Array[Texture2D] = []
var _end_textures: Array[Texture2D] = []
var _active_textures: Array[Texture2D] = []
var _orb_mesh_resource: Mesh
var _assets_loaded := false
var _editor_texture_cache: Dictionary = {}

var _orb_mesh: MeshInstance3D
var _flame_mesh: MeshInstance3D
var _flame_material: ShaderMaterial
var _flow_time := 0.0
var _release_extension := 1.0
var _pulse_strength := 1.0
var _omni_light: OmniLight3D
var _base_omni_energy := -1.0
var _glider: GliderPlayerScript
var _phase := Phase.OFF
var _elapsed := 0.0
var _frame_index := -1
var _intensity := 1.0
var _fade := GliderVfxFadeEnvelopeScript.new()
var _was_boost_active := false
var _debug_boost_held := false
var _debug_forward_held := false


func _ready() -> void:
	_fade.fade_in_duration = fade_in_duration
	_fade.fade_out_duration = fade_out_duration
	_ensure_meshes()

	if Engine.is_editor_hint():
		_update_editor_preview()
		return

	if not _ensure_assets_loaded():
		set_process(false)
		return

	_glider = _find_glider()
	_begin_phase(Phase.OFF)
	set_process(true)


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		call_deferred("_update_editor_preview")


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	if _glider != null:
		_update_boost_edges(_glider.is_boost_active())

	_fade.step(delta)

	if _phase == Phase.END and _fade.is_dormant():
		_begin_phase(Phase.OFF)
	if _phase != Phase.OFF:
		_flow_time += delta
		_advance_playback(delta)

	if _phase == Phase.OFF and _fade.is_dormant():
		_hide_lights()
		_refresh_thruster_idle_orb()
		return

	_update_visibility_from_fade()
	_refresh_presentation()


func set_boost_intensity(scale: float) -> void:
	_intensity = clampf(scale, 0.0, 1.0)
	_refresh_presentation()


func get_presentation() -> float:
	return _presentation()


func get_phase() -> int:
	return _phase as int


func get_frame_index() -> int:
	return _frame_index


func get_start_mesh_count() -> int:
	return _start_textures.size()


func get_loop_mesh_count() -> int:
	return _loop_textures.size()


func get_end_mesh_count() -> int:
	return _end_textures.size()


func get_active_mesh_count() -> int:
	return _active_textures.size()


func get_target_mesh() -> MeshInstance3D:
	return _flame_mesh


func get_orb_mesh() -> MeshInstance3D:
	return _orb_mesh


func wants_orb_visible() -> bool:
	return _fade.should_show()


func get_material_override() -> ShaderMaterial:
	return _flame_material


func get_omni_light() -> OmniLight3D:
	_ensure_lights()
	return _omni_light


func get_base_omni_energy() -> float:
	_ensure_lights()
	return _base_omni_energy


func debug_simulate_boost_only() -> void:
	_debug_boost_held = true
	_on_boost_pressed()


func debug_simulate_boost_press() -> void:
	_debug_forward_held = true
	_debug_boost_held = true
	_on_boost_pressed()


func debug_simulate_boost_release() -> void:
	_debug_boost_held = false
	_on_boost_released()


func debug_simulate_forward_press() -> void:
	_debug_forward_held = true


func debug_simulate_forward_release() -> void:
	_debug_forward_held = false


func _update_boost_edges(boosting: bool) -> void:
	if boosting and not _was_boost_active:
		_on_boost_pressed()
	elif not boosting and _was_boost_active:
		_on_boost_released()
	_was_boost_active = boosting


func _on_boost_pressed() -> void:
	if _phase == Phase.OFF or _phase == Phase.END:
		_pulse_strength = 0.25 if GameSettings.preferences.get("reduced", false) else 1.0
		_flame_material.set_shader_parameter(&"instability", _pulse_strength)
		_begin_phase(Phase.START)


func _on_boost_released() -> void:
	if _phase == Phase.START or _phase == Phase.LOOP:
		# A tap can end before the plume has reached full length.
		_release_extension = _start_extension(_elapsed) if _phase == Phase.START else 1.0
		_begin_phase(Phase.END)


func _begin_phase(phase: Phase) -> void:
	_phase = phase
	_elapsed = 0.0
	_frame_index = -1

	match phase:
		Phase.OFF:
			_fade.target = 0.0
			_flow_time = 0.0
			_active_textures = []
			_flame_mesh.visible = false
			_hide_lights()
			return
		Phase.START:
			_active_textures = _start_textures
		Phase.LOOP:
			_active_textures = _loop_textures
		Phase.END:
			_active_textures = _end_textures

	if _active_textures.is_empty():
		push_error("GliderBoostVfx: no flame textures for phase %s" % Phase.keys()[phase])
		_begin_phase(Phase.OFF)
		return

	# Retract the flame, shared orb and light together on release.
	_fade.target = 0.0 if phase == Phase.END else 1.0
	_set_flame_frame(0)
	_flame_mesh.visible = true
	_update_visibility_from_fade()
	_refresh_presentation()


func _refresh_thruster_idle_orb() -> void:
	var thruster := _find_thruster_vfx()
	if thruster != null:
		thruster.refresh_idle_orb()


func _presentation() -> float:
	return _intensity * _fade.value


func _prepare_orb() -> void:
	if _orb_mesh == null:
		return
	if _orb_mesh.mesh != null:
		return
	if _orb_mesh_resource != null:
		_orb_mesh.mesh = _orb_mesh_resource


func _update_visibility_from_fade() -> void:
	if _orb_mesh != null and _fade.should_show():
		_prepare_orb()
		_orb_mesh.visible = true


func _advance_playback(delta: float) -> void:
	_elapsed += delta
	var frame_count := _active_textures.size()
	var frame := int(_elapsed * fps)
	if _phase == Phase.LOOP:
		frame %= frame_count
	elif frame >= frame_count:
		_on_sequence_finished()
		return

	if frame != _frame_index:
		_set_flame_frame(frame)


func _on_sequence_finished() -> void:
	match _phase:
		Phase.START:
			if _is_boost_held():
				_begin_phase(Phase.LOOP)
			else:
				_begin_phase(Phase.END)
		Phase.END:
			_begin_phase(Phase.OFF)
		_:
			pass


func _is_boost_held() -> bool:
	if _glider != null:
		return _glider.is_boost_active()
	return _debug_boost_held


func _show_orb() -> void:
	_prepare_orb()
	if _orb_mesh == null or _orb_mesh.mesh == null:
		return
	_orb_mesh.visible = true
	_refresh_orb_material()


func _set_flame_frame(frame: int) -> void:
	_frame_index = frame
	_flame_material.set_shader_parameter(&"boost_frame", _active_textures[frame])


func _start_extension(elapsed: float) -> float:
	return 0.14 + 0.86 * smoothstep(0.012, 0.115, elapsed)


func _update_flame(phase: Phase, elapsed: float, presentation: float) -> void:
	var extension := 1.0
	var pulse := 0.0
	match phase:
		Phase.START:
			extension = _start_extension(elapsed)
			pulse = _pulse_strength * smoothstep(0.0, 0.07, elapsed) * (1.0 - smoothstep(0.11, 0.275, elapsed))
		Phase.END:
			extension = lerpf(_release_extension, 0.07, smoothstep(0.0, 0.155, elapsed))
	# Keep the flow continuous across clip changes and frozen while the game is paused.
	_flame_material.set_shader_parameter(&"drive", Vector4(
		extension, pulse, presentation * VfxIntensity.BOOST_EXHAUST, _flow_time
	))


func _ensure_lights() -> void:
	if _omni_light == null or not is_instance_valid(_omni_light):
		_omni_light = get_node_or_null(omni_light_path) as OmniLight3D
	if _omni_light != null and _base_omni_energy < 0.0:
		_base_omni_energy = _omni_light.light_energy


func _hide_lights() -> void:
	_ensure_lights()
	if _omni_light != null:
		_omni_light.visible = false


func _apply_light_presentation() -> void:
	_ensure_lights()

	if _fade.is_dormant() and _phase == Phase.OFF:
		_hide_lights()
		return

	var presentation := _presentation()
	if not _fade.should_show():
		_hide_lights()
		return

	GliderVfxFlipbookScript.apply_omni_fill(
		_omni_light,
		presentation,
		_base_omni_energy
	)


func _refresh_presentation() -> void:
	if _phase != Phase.OFF:
		_update_flame(_phase, _elapsed, _presentation())
	_refresh_orb_material()
	_apply_light_presentation()


func _refresh_orb_material() -> void:
	if _orb_mesh == null:
		return
	if _fade.is_dormant() and _phase == Phase.OFF:
		return
	var presentation := _presentation()
	if presentation <= GliderVfxFadeEnvelopeScript.VISIBILITY_THRESHOLD:
		return
	var thruster := _find_thruster_vfx()
	if thruster != null:
		thruster.apply_orb_presentation(presentation)


func _ensure_meshes() -> void:
	if not is_instance_valid(_orb_mesh):
		_orb_mesh = _resolve_mesh_instance(orb_mesh_path, "OrbMesh2")
	if not is_instance_valid(_flame_mesh):
		_flame_mesh = _resolve_mesh_instance(flame_mesh_path, "BoostFlame")
	if _orb_mesh != null:
		_orb_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _flame_mesh != null:
		_flame_material = _flame_mesh.material_override as ShaderMaterial


func _resolve_mesh_instance(path: NodePath, fallback_name: String) -> MeshInstance3D:
	if path != NodePath():
		var from_path := get_node_or_null(path) as MeshInstance3D
		if from_path != null:
			return from_path
	var from_name := get_node_or_null(fallback_name) as MeshInstance3D
	if from_name != null:
		return from_name
	if fallback_name == "OrbMesh2":
		var borrowed := _borrow_thruster_orb()
		if borrowed != null:
			return borrowed
	push_warning("GliderBoostVfx: missing MeshInstance3D at %s" % path)
	return null


func _borrow_thruster_orb() -> MeshInstance3D:
	var thruster := _find_thruster_vfx()
	if thruster != null:
		return thruster.get_orb_mesh()
	var socket := get_parent()
	if socket != null:
		socket = socket.get_parent()
	if socket == null:
		return null
	return socket.get_node_or_null("ThrusterVfxPivot/ThrusterVfx/OrbMesh2") as MeshInstance3D


func _find_thruster_vfx() -> GliderThrusterVfxScript:
	var pivot := get_parent()
	if pivot == null:
		return null
	var socket := pivot.get_parent()
	if socket == null:
		return null
	return socket.get_node_or_null("ThrusterVfxPivot/ThrusterVfx") as GliderThrusterVfxScript


func _ensure_assets_loaded() -> bool:
	if _assets_loaded:
		return (
			not _start_textures.is_empty()
			and not _loop_textures.is_empty()
			and not _end_textures.is_empty()
		)

	_ensure_meshes()

	if _orb_mesh == null or _orb_mesh.mesh == null:
		_orb_mesh_resource = GliderVfxFlipbookScript.resolve_mesh_resource(
			_orb_mesh,
			ORB_FBX_PATH,
			ORB_NODE_NAME
		)
		if _orb_mesh_resource == null:
			push_warning("GliderBoostVfx: no orb mesh in scene or %s" % ORB_FBX_PATH)

	if _flame_material == null or _flame_mesh.mesh == null:
		push_error("GliderBoostVfx: BoostFlame needs a mesh and shader material")
		return false

	_start_textures = GliderVfxFlipbookScript.load_texture_sequence(
		START_CLIP_DIR,
		START_PREFIX,
		START_COUNT,
		FLAME_SURFACE_M
	)
	_loop_textures = GliderVfxFlipbookScript.load_texture_sequence(
		LOOP_CLIP_DIR,
		LOOP_PREFIX,
		LOOP_COUNT,
		FLAME_SURFACE_M,
		LOOP_FRAME_OFFSET
	)
	_end_textures = GliderVfxFlipbookScript.load_texture_sequence(
		END_CLIP_DIR,
		END_PREFIX,
		END_COUNT,
		FLAME_SURFACE_M,
		END_FRAME_OFFSET
	)
	_assets_loaded = (
		_start_textures.size() == START_COUNT
		and _loop_textures.size() == LOOP_COUNT
		and _end_textures.size() == END_COUNT
	)
	if not _assets_loaded:
		push_error("GliderBoostVfx: failed to load boost texture flipbooks")
	return _assets_loaded


func _editor_sequence_info() -> Array:
	match editor_preview_sequence:
		EditorPreviewSequence.START:
			return [START_CLIP_DIR, START_PREFIX, START_COUNT, 0]
		EditorPreviewSequence.END:
			return [END_CLIP_DIR, END_PREFIX, END_COUNT, END_FRAME_OFFSET]
		_:
			return [LOOP_CLIP_DIR, LOOP_PREFIX, LOOP_COUNT, LOOP_FRAME_OFFSET]


func _ensure_editor_preview_loaded() -> bool:
	if _orb_mesh != null and _orb_mesh.mesh == null and _orb_mesh_resource == null:
		_orb_mesh_resource = GliderVfxFlipbookScript.resolve_mesh_resource(
			_orb_mesh,
			ORB_FBX_PATH,
			ORB_NODE_NAME
		)
	return _flame_material != null and _flame_mesh.mesh != null


func _get_editor_preview_texture() -> Texture2D:
	var info := _editor_sequence_info()
	var dir: String = info[0]
	var prefix: String = info[1]
	var count: int = info[2]
	var frame_offset: int = info[3]
	var frame := clampi(editor_preview_frame, 0, count - 1)
	var key := "%s:%d" % [dir, frame]
	if _editor_texture_cache.has(key):
		return _editor_texture_cache[key] as Texture2D

	var path := "%s%s%04d.png" % [dir, prefix, frame + frame_offset]
	var texture := load(path) as Texture2D
	if texture != null:
		_editor_texture_cache[key] = texture
	return texture


func _update_editor_preview() -> void:
	if not Engine.is_editor_hint():
		return

	_ensure_meshes()
	if not _ensure_editor_preview_loaded():
		return

	_show_orb()

	var texture := _get_editor_preview_texture()
	if texture == null:
		return

	var phase := (editor_preview_sequence + 1) as Phase
	var frame := mini(editor_preview_frame, int(_editor_sequence_info()[2]) - 1)
	_flame_mesh.visible = true
	_flame_material.set_shader_parameter(&"boost_frame", texture)
	var elapsed := frame / maxf(fps, 1.0)
	var presentation := 1.0
	if phase == Phase.START:
		presentation = minf(elapsed / maxf(fade_in_duration, 0.001), 1.0)
	elif phase == Phase.END:
		presentation = maxf(1.0 - elapsed / maxf(fade_out_duration, 0.001), 0.0)
	_flow_time = elapsed
	_update_flame(phase, elapsed, presentation)
	_ensure_lights()
	GliderVfxFlipbookScript.apply_omni_fill(_omni_light, presentation, _base_omni_energy)


func _find_glider() -> GliderPlayerScript:
	var node: Node = get_parent()
	while node != null:
		if node is GliderPlayerScript:
			return node as GliderPlayerScript
		if node.get_parent() is GliderPlayerScript:
			return node.get_parent() as GliderPlayerScript
		node = node.get_parent()
	return null
